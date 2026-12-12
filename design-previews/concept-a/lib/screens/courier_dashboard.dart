import '../square_image.dart';
import 'dart:async';
import 'dart:convert';
import 'package:image_picker/image_picker.dart';
import '../ui.dart';
import '../idempotency.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter/services.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../i18n.dart';
import '../live.dart';
import '../page.dart';
import 'courier_request_widgets.dart';
import '../theme.dart';
import 'cart_panels.dart';
import 'join.dart' show CourierApplyPage;
import 'tracking.dart';

/// لوحة الدليفري — شاشة المندوب (تجريبي بالكامل).
/// تصميم على خريطة الـ endpoints الحقيقية (للتصميم بس — مفيش أي نداء شبكة):
/// GET /api/courier/status | POST heartbeat | POST online (سويتش التوفر
/// مركزي هنا) | GET available | GET orders |
/// POST orders/<id>/accept|reject|fare|handover|status|release |
/// GET wallet + POST topups | GET stats + ratings | POST avatar.
/// التقييم بالنجوم مسموح للمندوب بس (تقييمه هو — حقيقي من
/// GET /api/courier/.../ratings، ومعروض هنا كديمو). مفيش خريطة حية.
/// كود التسليم الديمو هو كود طلب a3 (DemoOrder.pickupCode = 483920) —
/// مش كود الدايرة (4821، 4 أرقام).
class CourierDashboardScreen extends StatefulWidget {
  /// التاب اللي اللوحة بتتفتح عليه: 0 = متاح، 1 = طلبي الحالي، 2 = المحفظة.
  final int initialTab;

  /// طلب نبرزه في تاب «متاح» (إشعار طلب جديد للمندوب).
  final int? focusOrderId;

  /// نفس الحاجة لطلب السلة: أرقام طلبات السلة في مساحة تانية عن طلبات
  /// التوصيل، فليها حقلها الخاص — الإشعار يفتح على كارت الطلب نفسه.
  final int? focusCartOrderId;
  const CourierDashboardScreen(
      {super.key, this.initialTab = 0, this.focusOrderId, this.focusCartOrderId});

  @override
  State<CourierDashboardScreen> createState() =>
      _CourierDashboardScreenState();
}

typedef _AvailOrder = ({
  String id,
  String shop,
  String items,
  int value,
  String address,
});

class _CourierDashboardScreenState extends State<CourierDashboardScreen> with WidgetsBindingObserver {
  bool _sharing = false; // بنشارك الموقع دلوقتي (طلب نشط + التطبيق مفتوح)
  bool _foreground = true;
  bool _loading = true;
  Timer? _hbTimer;
  // إشعار طلب جديد: بنجيب الطلب المستهدف فورًا بعد الفتح، ولو مش في أول رد
  // بنعيد المحاولة شوية قبل ما نقول للمندوب إنه مش ظاهر.
  bool _focusBusy = false;
  String? _focusNote;
  // فتح الشاشة على الطلب نفسه: مفتاح للكارت المستهدف (scroll له) وإبراز
  // مؤقت بيطفي بعد ثانيتين ونص.
  final GlobalKey _focusKey = GlobalKey();
  bool _focusLit = false;

  /// مكان تحديد السعر (كارت الأجرة). بعد القبول بنمرّر عليه هو نفسه مش أول
  /// البلوك — المندوب مش لازم يدوّر على حقل الأجرة. نفس المفتاح مستخدم في
  /// الوضع الحي والديمو (تاب «طلبي الحالي» واحد في كل وضع).
  final GlobalKey _fareKey = GlobalKey();
  final FocusNode _fareFocus = FocusNode();

  /// قسم طلبات السلة جوه «طلبي الحالي» (السلة ليها حقل أجرة جوه كارت الطلب).
  final GlobalKey _cartKey = GlobalKey();

  /// مؤقت إطفاء إبراز كارت السلة — بيُلغى في dispose، فمايفضلش مؤقت شغّال
  /// بعد ما الشاشة تتقفل.
  Timer? _cartHighlightTimer;
  // الطلب اللي لسه اتحوّل لـ«طلبي الحالي» (قبول/تعيين): بننقّل التاب له
  // ونبرزه، عشان المندوب مايحسّش إن الطلب اختفى من «متاح».
  /// إبراز كارت التوصيل في «طلبي الحالي» (مساحة أرقام التوصيل).
  int? _highlightId;

  /// إبراز كارت السلة في «طلبي الحالي» (مساحة أرقام السلة — منفصلة تمامًا:
  /// طلب توصيل #7 وطلب سلة #7 ممكن يكونوا موجودين مع بعض).
  int? _highlightCartId;
  bool _highlightLit = false;
  bool _liveLoaded = false;
  Timer? _pollTimer; // تحديث دوري خفيف للوحة (يقف في الخلفية)
  bool _refreshing = false; // في تحديث شغّال — مانبدأش واحد تاني فوقه
  bool _refreshAgain = false; // جه حدث أثناء التحديث: نعيد بعد ما يخلص
  static const _pollActive = Duration(seconds: 15);
  static const _pollIdle = Duration(seconds: 45);
  /// أجزاء البيانات اللي نداؤها فشل — بتظهر للمندوب بدل ما تفضل صامتة.
  final List<String> _dataWarnings = [];
  bool _loadError = false;
  bool _online = true;
  int _tab = 0; // 0 = متاح، 1 = طلبي الحالي، 2 = المحفظة

  List<_AvailOrder> _available = [];
  _AvailOrder? _current;
  OrderStatus _currentStatus = OrderStatus.accepted;
  String? _lastDeliveredId;

  // مسار الأجرة: none → waiting → approved.
  final _fareController = TextEditingController();
  String _fareState = 'none';
  // علامة على تبويب «طلبي الحالي» إن فيه طلب انتقل له، من غير ما ننقله غصب عنه.
  bool _badgeCurrent = false;
  int _fareValue = 0;

  // كود التسليم (إجباري قبل «تم التسليم»).
  final _codeController = TextEditingController();
  String? _codeError;

  // a8 phase 2 — live mode: when the signed-in account is an approved
  // courier, the panel runs on the real /api/courier/* endpoints.
  // Otherwise (guest, customer account, pending/rejected courier, or a
  // ?demo= preview link) Mohamed's demo data stays, with an honest note
  // saying why. No server code changed; the demo path is untouched.
  bool _liveMode = false;
  /// السيرفر قال إن الحساب مش مندوب معتمد (404/403 أو حالة غير approved): اللوحة كلها تتبدّل بشاشة «سجّل كمندوب».
  bool _notCourier = false;
  bool _approvedByServer = false;
  Map? _status; // /courier/status
  List _liveAvailable = const [];
  List _liveOrders = const [];
  Map? _wallet;
  Map? _stats;
  List _ratings = const [];
  int _avatarV = 0; // يكسر كاش الصورة بعد التغيير
  String? _liveNote;
  bool _actionBusy = false;
  int? _liveCurrentId; // active order id in live mode

  // المحفظة.
  // الوضع المتصل بيملاها من /courier/wallet؛ الديمو يبدأ من صفر بدل رقم مخترع.
  int _balance = 0;
  final _topupController = TextEditingController();
  final _topupRefController = TextEditingController();
  /// مفتاح طلب الشحن: واحد لكل طلب، بيتجدد بعد النجاح بس.
  String? _topupKey;
  // مفيش معاملات وهمية: الوضع المتصل بيقراها من السيرفر، والديمو يبدأ فاضي
  // ويورّي «مفيش معاملات لسه».
  final List<(String, int, bool)> _txns = [];

  static const _demoAvailable = <_AvailOrder>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tab = widget.initialTab.clamp(0, 2);
    // إشعار طلب سلة وهو معايا أصلًا: نبرز كارت السلة ونركّز حقل الأجرة زي
    // مسار القبول بالظبط (نفس اللي بيحصل لطلب التوصيل في _revealFocusOrder).
    if (widget.focusCartOrderId != null && _tab == 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_jumpToCurrentCart(widget.focusCartOrderId!));
      });
    }
    // إشعار/حدث جديد = تحديث فوري للقايمة المتاحة، مش استنّى الـpoll.
    ordersTick.addListener(_onOrdersTick);
    _load();
    _locTimer = Timer.periodic(const Duration(seconds: 15), (_) => _postLocation());
  }

  /// نبضة، وبعد نجاحها نشيل سبب «لا توجد إشارة اتصال حديثة من التطبيق» من
  /// آخر /courier/status: النبضة نجحت = السيرفر شايفنا دلوقتي، فالتحذير بقى
  /// قديم. قبل كده كان بيفضل معروض بعد رجوع الشبكة لحد التحديث الدوري.
  void _beat() {
    live.client.courierHeartbeat().then<void>((_) {
      if (mounted) _clearStaleConnectionReason();
    }, onError: (_) {});
  }

  /// شيل سبب «إشارة الاتصال الحديثة» من الحالة المعروضة لو الاستقبال شغّال.
  /// الأسباب التانية (رصيد/منطقة/استقبال متوقف) ما تتلمسش.
  void _clearStaleConnectionReason() {
    final st = _status;
    final reasons = st?['reasons'];
    if (!_online || st == null || reasons is! List || reasons.isEmpty) return;
    final kept = reasons.where((r) => '$r' != staleConnectionReason).toList();
    if (kept.length == reasons.length) return;
    setState(() => _status = {...st, 'reasons': kept});
  }

  /// Live loader: real endpoints when the account is an approved courier;
  /// honest fallback to the demo preview otherwise.
  Future<void> _load() async {
    if (live.active) {
      setState(() {
        _loading = true;
        _loadError = false;
      });
      try {
        final st = await live.client.courierStatus();
        final role = '${st['status'] ?? ''}';
        if (role != 'approved') {
          _notCourier = true;
          _status = st;
          _liveMode = false;
          _liveNote = role == 'pending'
              ? 'حساب المندوب قيد المراجعة — اللوحة بتتفتح بعد الاعتماد.'
              : trArgs('حساب المندوب {0} — مفيش بيانات للعرض.', [role]);
        } else {
          _notCourier = false;
          _approvedByServer = true;
          live.canCourier = true;
          // كل نداء لوحده: فشل المحفظة أو الإحصائيات ما يشيلش لوحة الطلبات
          // (كان Future.wait بيرجّع اللوحة كلها لديمو لو أي نداء واحد فشل).
          Future<Object?> safe(Future<Object?> Function() f, Object? fallback, String label) async {
            try {
              return await f();
            } catch (_) {
              // مش بنسكت: المندوب لازم يشوف إن جزء من بياناته مش واصل
              _dataWarnings.add(label);
              return fallback;
            }
          }

          _dataWarnings.clear();
          // النبضة الأول: السيرفر بيرفض القبول بـ403 «الاتصال انقطع» لو آخر
          // نبضة قديمة، فبنضمن إنه شايفنا قبل ما نقرا الطلبات.
          await safe(() => live.client.courierHeartbeat(), const {}, 'الاتصال');
          final av = await safe(() => live.client.courierAvailable(), const [], 'الطلبات المتاحة');
          final ords = await safe(() => live.client.courierOrders(), const [], 'طلباتك');
          final wal = await safe(() => live.client.courierWallet(), const {}, 'المحفظة');
          final stt = await safe(() => live.client.courierStats(), const {}, 'الإحصائيات');
          final rts = await safe(() => live.client.courierRatings(), const [], 'التقييمات');
          _ratings = (rts as List?) ?? const [];
          _status = st;
          _liveAvailable = (av as List?) ?? const [];
          _liveOrders = (ords as List?) ?? const [];
          _wallet = (wal as Map?)?.cast<String, dynamic>();
          _stats = (stt as Map?)?.cast<String, dynamic>();
          _liveMode = true;
          _liveNote = null;
          _online = st['receiving'] == true;
          _balance = ((_wallet?['balance'] ?? 0) as num).round();
          _liveCurrentId = _pickActiveOrderId();
          _beat();
          // main بيبعت heartbeat متجدد طول ما الصفحة مفتوحة (courier.js: resume +
          // refresh دوري). من غيره السيرفر بيشوف المندوب offline بعد شوية.
          _hbTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
            if (mounted) _beat();
          });
        }
        if (!mounted) return;
        setState(() {
          _loading = false;
        });
        if (!_liveMode) _fillDemoLists();
        if (_liveMode) _syncPolling(); // يبدأ التحديث الدوري مع أول تحميل ناجح
        if (_liveMode) _ensureFocusOrder(); // الطلب اللي جيت من إشعاره: نجليه فورًا
        if (_liveMode) _revealFocusOrder(); // ولو موجود أصلًا: نظهره ونبرزه
        return;
      } on api.ApiError catch (e) {
        if (!mounted) return;
        if (e.status == 404 || e.status == 403) {
          _notCourier = true;
          _liveMode = false;
          _liveNote = 'الحساب ده مش مسجل كمندوب — مفيش بيانات للعرض.';
          setState(() {
            _loading = false;
          });
          _fillDemoLists();
          return;
        }
        setState(() {
          _loading = false;
          _loadError = true;
        });
        return;
      } catch (e, st2) {
        debugPrint('courier _load failed: $e\n$st2');
        if (!mounted) return;
        if (e is api.ApiError && e.status == 403) {
          live.canCourier = false;
          setState(() {
            _loading = false;
            _loadError = true;
            _liveNote = 'الحساب ده مش مندوب معتمد على السيرفر — مفيش بيانات للعرض.';
          });
          return;
        }
        setState(() {
          _loading = false;
          _loadError = true;
        });
        return;
      }
    }
    _loadDemo();
  }

  void _fillDemoLists() {
    // مفيش داتا تجريبية: من غير سيرفر القايمة فاضية وحالة فاضية واضحة.
    _available = <_AvailOrder>[];
  }

  int? _pickActiveOrderId() {
    const active = {
      'assigned',
      'heading_pickup',
      'picked_up',
      'heading_customer',
      'arrived',
      'awaiting_confirmation',
    };
    for (final o in _liveOrders) {
      if (o is Map && active.contains(o['status'])) return (o['id'] as num?)?.toInt();
    }
    return null;
  }

  Map? get _liveCurrent {
    final id = _liveCurrentId;
    if (id == null) return null;
    for (final o in _liveOrders) {
      if (o is Map && (o['id'] as num?)?.toInt() == id) return o;
    }
    return null;
  }

  Future<void> _runLive(Future<void> Function() action) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await action();
    } on api.ApiError catch (e) {
      // 409 = العملية دي بتتنفذ على السيرفر بالفعل: استنى، ومفتاح جديد ممنوع.
      if (mounted) {
        // 409 فيه نوعين: «بيتنفذ على السيرفر» (استنى ومتعيدش)، أو الطلب خلاص مش متاح
        // (مندوب تاني سبقك): الرسالة الحقيقية + تحديث القوايم فورًا.
        // مفيش مطابقة نص عربي: التمييز بكود السيرفر لو بعته (IDEMPOTENCY_BUSY)،
        // وأي 409 تاني (مفيش كود مميّز في السيرفر) = الطلب خلاص مش متاح،
        // فبنعرض رسالته الحقيقية ونحدّث القوايم.
        final busy = e.status == 409 && e.code == 'IDEMPOTENCY_BUSY';
        showAppSnack(context, busy ? idempotencyBusyMessage() : e.message);
        if (!busy && e.status == 409) _refreshLive();
      }
    } catch (_) {
      if (mounted) showAppSnack(context, 'تعذّر الاتصال بالسيرفر');
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  /// نبضة الطلبات (بوش/حدث): القايمة المتاحة تتحدّث على طول.
  /// لو فيه تحديث شغّال، بنعلّم إن فيه واحد مستني وبيتنفّذ بعد ما يخلص —
  /// مش بنسيب الطلب الجديد يستنى الـpoll.
  void _onOrdersTick() {
    if (!mounted) return;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshLive();
  }

  bool _hasOrder(int id) =>
      _liveAvailable.any((o) => o is Map && (o['id'] as num?)?.toInt() == id) ||
      _liveOrders.any((o) => o is Map && (o['id'] as num?)?.toInt() == id);

  /// الطلب اللي الشاشة اتفتحت عليه (من إشعار) لازم يظهر من غير ما نستنى
  /// الـpoll: بنقرا القوايم فورًا، ولو مش موجود بنعيد 4 مرات بفاصل ثانية
  /// بحالة تحميل واضحة، وبعدها بنقول للمندوب.
  Future<void> _ensureFocusOrder() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0 || _hasOrder(id)) return;
    if (!mounted) return;
    setState(() {
      _focusBusy = true;
      _focusNote = null;
    });
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await _refreshLive();
      if (!mounted) return;
      if (_hasOrder(id)) {
        setState(() => _focusBusy = false);
        _revealFocusOrder();
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _focusBusy = false;
      _focusNote = 'الطلب مش ظاهر في القايمة لسه — اسحب لتحديث';
    });
  }

  /// بنوصل لكارت الطلب المستهدف: نفتح التاب الصح، نعمل scroll له، ونبرزه
  /// شوية وبعدين الإبراز يطفي.
  Future<void> _revealFocusOrder() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0) return;
    final inAvail = _liveAvailable.any((o) => o is Map && (o['id'] as num?)?.toInt() == id);
    final inMine = _liveOrders.any((o) => o is Map && (o['id'] as num?)?.toInt() == id);
    if (!inAvail && !inMine) return;
    if (mounted) {
      setState(() {
        _tab = inAvail ? 0 : 1;
        _focusLit = true;
      });
    }
    // الطلب اللي بقى معايا أصلًا (إشعار وصل متأخر): نوصّل لمكان تحديد السعر
    // زي مسار القبول بالظبط، مش لأول البلوك.
    if (inMine) {
      await _revealAfterSwitch([_fareKey, _focusKey], focus: _fareFocus);
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      if (mounted) setState(() => _focusLit = false);
      return;
    }
    // سيب فرصة للفريم اللي فيه الكارت إنه يترسم قبل ما نسأل عن مكانه.
    BuildContext? ctx = _focusKey.currentContext;
    for (var i = 0; i < 6 && ctx == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      ctx = _focusKey.currentContext;
    }
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 300), alignment: 0.2);
    }
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    if (mounted) setState(() => _focusLit = false);
  }

  /// الطلب اتحوّل من «متاح» لـ«طلبي الحالي» (قبول/تعيين/إلغاء): ننقل التاب،
  /// نبرز الطلب، وبنمرّر على مكان تحديد السعر نفسه (كارت الأجرة) بدل أول
  /// البلوك — المندوب مش لازم يدوّر على حقل الأجرة بعد ما يقبل.
  Future<void> _jumpToCurrentOrder(int id) async {
    if (!mounted) return;
    setState(() {
      _tab = 1;
      _highlightId = id;
      _highlightLit = true;
      _badgeCurrent = false;
    });
    await _revealAfterSwitch([_fareKey, _focusKey], focus: _fareFocus);
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    if (mounted) setState(() => _highlightLit = false);
  }

  /// بنمرّر الشاشة لأول هدف ظاهر من `targets` (كارت الأجرة، وإلا كارت الطلب
  /// لو الطلب بلا أجرة زي طلبات الاستلام)، وبعدين بنركّز على الحقل لو اترسم.
  /// المسار واحد للتوصيل والسلة.
  Future<void> _revealAfterSwitch(List<GlobalKey> targets,
      {FocusNode? focus}) async {
    BuildContext? ctx;
    for (var i = 0; i < 20 && ctx == null; i++) {
      for (final k in targets) {
        final c = k.currentContext;
        if (c != null && c.mounted) {
          ctx = c;
          break;
        }
      }
      if (ctx != null) break;
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
    }
    if (ctx == null || !ctx.mounted) return;
    await Scrollable.ensureVisible(ctx,
        duration: const Duration(milliseconds: 300), alignment: 0.1);
    if (focus == null || !mounted) return;
    // فريم واحد بعد التمرير عشان الحقل يستقر قبل ما الكيبورد يفتح.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (mounted) focus.requestFocus();
  }

  /// نفس الانتقال لكن لطلب سلة: بنبرز كارت السلة لوحده (_highlightCartId)
  /// من غير ما نلمس _highlightId بتاع التوصيل، وبعد ما الإبراز يخلص بنفضّيه
  /// عشان الكارت ما يفضلش ملوّن على طول.
  Future<void> _jumpToCurrentCart(int id) async {
    if (!mounted) return;
    setState(() {
      _tab = 1;
      _highlightCartId = id;
      _badgeCurrent = false;
    });
    // نفس مسار التوصيل: نمرّر على قسم السلة في «طلبي الحالي». اللوحة نفسها
    // بتكمّل التمرير لكارت الطلب وتفوّكس حقل الأجرة (focusOrderId).
    await _revealAfterSwitch([_cartKey]);
    _cartHighlightTimer?.cancel();
    _cartHighlightTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted && _highlightCartId == id) {
        setState(() => _highlightCartId = null);
      }
    });
  }

  Future<void> _refreshLive() async {
    if (_refreshing) return;
    _refreshing = true;
    // كل نداء بيتعامل لوحده: لو المحفظة أو الإحصائيات فشلت، قائمة الطلبات
    // بتفضل زي ما هي ومفيش تحديث بيتلغى كله (كان Future.wait بيخلّي
    // الليست تفضل فاضية لما أي نداء واحد يفشل). null = فشل → نحتفظ بالقديم.
    Future<Object?> safe(Future<Object?> Function() f, String label) async {
      try {
        return await f();
      } catch (_) {
        if (!_dataWarnings.contains(label)) _dataWarnings.add(label);
        return null;
      }
    }

    try {
      final res = await Future.wait<Object?>([
        safe(() => live.client.courierAvailable(), 'الطلبات المتاحة'),
        safe(() => live.client.courierOrders(), 'طلباتك'),
        safe(() => live.client.courierWallet(), 'المحفظة'),
        safe(() => live.client.courierStats(), 'الإحصائيات'),
        safe(() => live.client.courierRatings(), 'التقييمات'),
        safe(() => live.client.courierStatus(), 'الحالة'),
      ]);
      if (!mounted) return;
      final prevCurrent = _liveCurrentId;
      final firstLoad = !_liveLoaded;
      setState(() {
        if (res[0] is List) _liveAvailable = res[0] as List;
        if (res[1] is List) _liveOrders = res[1] as List;
        if (res[2] is Map) _wallet = (res[2] as Map).cast<String, dynamic>();
        if (res[3] is Map) _stats = (res[3] as Map).cast<String, dynamic>();
        if (res[4] is List) _ratings = res[4] as List;
        if (res[5] is Map && (res[5] as Map).isNotEmpty) {
          _status = (res[5] as Map).cast<String, dynamic>();
          _online = _status?['receiving'] == true;
        }
        _balance = ((_wallet?['balance'] ?? 0) as num).round();
        _liveCurrentId = _pickActiveOrderId();
      });
      _liveLoaded = true;
      // تغيّر الحالة من السيرفر (قبول/تعيين/إلغاء) والطلب دخل «طلبي الحالي»:
      // ننقل التاب ونبرزه بدل ما الشاشة تفضل على «متاح». مش على أول تحميل.
      if (!firstLoad &&
          prevCurrent == null &&
          _liveCurrentId != null &&
          _tab == 0) {
        await _jumpToCurrentOrder(_liveCurrentId!);
      }
    } finally {
      _refreshing = false;
      if (_refreshAgain && mounted) {
        _refreshAgain = false;
        _refreshLive();
      }
      _syncPolling();
    }
  }

  /// polling خفيف: كل 15 ثانية وهو عنده طلب نشط (عشان حالة الطلب تتحدّث
  /// من غير ما يعمل pull)، وكل 45 ثانية وهو فاضي (عشان الطلبات الجديدة
  /// توصله). بيقف خالص في الخلفية، وبيتوقف عند الحالة النهائية للطلب
  /// (_liveCurrentId بيبقى null فيرجع للإيقاع البطيء).
  void _syncPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!mounted || !_liveMode || !_foreground) return;
    _pollTimer = Timer(_liveCurrentId != null ? _pollActive : _pollIdle, () {
      if (!mounted || !_foreground || !_liveMode) return;
      _refreshLive();
    });
  }

  Timer? _locTimer;

  // مشاركة الموقع بس والتطبيق مفتوح (مفيش خدمة خلفية)؛ نوضّح ده للمندوب في البانر.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground && _sharing && mounted) setState(() => _sharing = false);
    if (_foreground) {
      // رجع للتطبيق: تحديث فوري، والـpolling يرجع يشتغل بعده.
      if (_liveMode) {
        _refreshLive();
      } else {
        _syncPolling();
      }
    } else {
      // في الخلفية: مفيش polling (مفيش شبكة ولا بنستهلك بطارية).
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  /// بعت موقع المندوب كل 15 ثانية طول ما عنده طلب نشط (POST /api/courier/location).
  Future<void> _postLocation() async {
    if (!_liveMode || _liveCurrentId == null || !_foreground) {
      if (_sharing && mounted) setState(() => _sharing = false);
      return;
    }
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 10)));
      await live.client.courierPostLocation(pos.latitude, pos.longitude);
      if (mounted && !_sharing) setState(() => _sharing = true);
    } catch (_) {
      if (mounted && _sharing) setState(() => _sharing = false);
    }
  }

  @override
  void dispose() {
    ordersTick.removeListener(_onOrdersTick);
    WidgetsBinding.instance.removeObserver(this);
    _locTimer?.cancel();
    _pollTimer?.cancel();
    _fareController.dispose();
    _fareFocus.dispose();
    _cartHighlightTimer?.cancel();
    _codeController.dispose();
    _topupController.dispose();
    _topupRefController.dispose();
    _hbTimer?.cancel();
    super.dispose();
  }

  /// مفيش سيرفر: الحالة الفاضية بتظهر على طول — مفيش تحميل وهمي ولا داتا مخترعة.
  void _loadDemo() {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _loadError = false;
      _available = <_AvailOrder>[];
    });
  }

  void _restoreDemoLists() {
    if (_liveMode) {
      _refreshLive();
      cartPanelRefresh.value++;
      return;
    }
    setState(() => _available = List.of(_demoAvailable));
    showAppSnack(context, 'تم تحديث البيانات');
  }

  Future<void> _changeAvatar() async {
    if (!_liveMode) {
      showAppSnack(context, 'تغيير الصورة');
      return;
    }
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return; // الشاشة اتقفلت خلال قراءة الصورة
    if (bytes.length > 4000000) {
      showAppSnack(context, 'الصورة كبيرة (الحد 4 ميجابايت)');
      return;
    }
    await _runLive(() async {
      final fid = await live.client.uploadFileBase64(base64Encode(bytes));
      await live.client.courierSetAvatar(fid);
      _avatarV++;
      await _refreshLive();
      if (mounted) showAppSnack(context, 'تم تغيير صورتك');
    });
  }

  Future<void> _releaseOrder(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AppDirectionality(child: AlertDialog(
          title: Text('التخلي عن الطلب؟'),
          content: Text('الطلب هيرجع للبحث عن مندوب تاني، وده بيأثر على نسبة التخلي عندك.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text('لأ')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('اتخلى')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    await _runLive(() async {
      await live.client.courierReleaseOrder(id);
      await _refreshLive();
      if (mounted) showAppSnack(context, trArgs('اتخليت عن الطلب #{0}', [id]));
    });
  }

  String _ratingLine() {
    // وضع الديمو مالوش تقييمات حقيقية: مانعرضش رقم مخترع.
    if (!_liveMode) return 'مفيش تقييمات لسه';
    final avg = _stats?['rating_avg'];
    final count = _stats?['rating_count'] ?? 0;
    if (avg == null || count == 0) return 'مفيش تقييمات لسه';
    return trArgs('{0} • {1} تقييم', [avg, count]);
  }

  void _acceptOrder(_AvailOrder order) {
    setState(() {
      _available.remove(order);
      _current = order;
      _currentStatus = OrderStatus.accepted;
      _fareState = 'none';
      _fareValue = 0;
      _fareController.clear();
      _codeController.clear();
      _codeError = null;
      _badgeCurrent = true;
    });
    showAppSnack(context, trArgs('قبلت الطلب {0} — انتقل لـ«طلبي الحالي»', [order.id]),
        icon: Icons.check_circle_outline);
    // الديمو بيمشي على نفس مسار الوضع الحي: انتقال لـ«طلبي الحالي» وتمرير
    // على مكان تحديد السعر، مش مجرد نقطة على التاب.
    final demoId = int.tryParse(order.id) ?? 0;
    if (demoId > 0) unawaited(_jumpToCurrentOrder(demoId));
  }

  void _rejectOrder(_AvailOrder order) {
    setState(() => _available.remove(order));
    showAppSnack(context, trArgs('رفضت الطلب {0}', [order.id]));
  }

  void _advanceStatus() {
    setState(() {
      _currentStatus = _currentStatus == OrderStatus.accepted
          ? OrderStatus.ready
          : OrderStatus.picked;
    });
  }

  void _suggestFare() {
    final v = parseNumInput(_fareController.text)?.toInt() ?? 0;
    if (v <= 0) {
      showAppSnack(context, 'اكتب أجرة صحيحة أكبر من صفر');
      return;
    }
    setState(() {
      _fareValue = v;
      _fareState = 'waiting';
    });
  }

  void _confirmHandover() {
    // الديمو مفيش فيه سيرفر يتأكد من الكود، وكان بيقارن بكود ثابت (483920)
    // محدش يعرفه. أي كود من 6 أرقام بيمشي هنا؛ التحقق الحقيقي في الوضع الحي
    // عبر courierHandover.
    setState(() {
      _lastDeliveredId = _current?.id;
      _current = null;
      _codeController.clear();
      _codeError = null;
    });
    showAppSnack(context, 'تم التسليم — شكرًا');
  }

  void _topUp() {
    final v = parseNumInput(_topupController.text)?.toInt() ?? 0;
    if (v <= 0) {
      showAppSnack(context, 'اكتب مبلغ صحيح أكبر من صفر');
      return;
    }
    setState(() {
      _balance += v;
      _txns.insert(0, ('شحن رصيد', v, true));
      _topupController.clear();
    });
    showAppSnack(context, 'تم الشحن');
  }

  List<(String, String, bool, bool)> _stepsFor(int idx) {
    const titles = [
      ('تم قبول الطلب', 'قبلت الطلب من المحل'),
      ('جاهز للاستلام', 'المحل جهّز الطلب'),
      ('استلمت من المحل', 'استلمت الطلب ومتحرك للعميل'),
      ('تم التوصيل', 'سلّم الكود واستلم العميل الطلب'),
    ];
    return titles.asMap().entries.map((e) {
      return (e.value.$1, e.value.$2, e.key <= idx, e.key == idx);
    }).toList();
  }

  /// حساب مش مندوب: شاشة واحدة نظيفة، من غير سويتش توفر ولا محفظة ولا إحصائيات.
  /// البوابة بس لما السيرفر رد فعلًا: 404/403/حالة مش معتمدة (_notCourier)، أو الدور معروف من /me ومش courier
  /// (الاعتماد بيحوّل الدور لـ courier على السيرفر). فشل الشبكة أو 5xx مع دور مجهول أو courier ينزل على شاشة
  /// الخطأ وزر «إعادة المحاولة» (_loadError)، مش على «سجّل كمندوب».
  bool get _showGate =>
      live.active &&
      !_approvedByServer &&
      (_notCourier || (live.userRole != null && live.userRole != 'courier' && !live.canCourier && !_loading));

  Widget _notCourierView() {
    final pending = live.courierPending || '${_status?['status'] ?? ''}' == 'pending';
    return AppDirectionality(
        child: PageScaffold(
            child: ListView(padding: EdgeInsets.zero, children: [
      PageHeader(title: 'لوحة الدليفري', subtitle: '', action: null),
      Padding(
        padding: const EdgeInsets.all(16),
        child: AppCard(
          child: Column(children: [
            Icon(Icons.delivery_dining_outlined, color: AppColors.muted, size: 44),
            const SizedBox(height: 10),
            Text('الحساب ده مش مسجل كمندوب', key: const Key('not_courier_title'), style: titleSm),
            const SizedBox(height: 14),
            if (pending)
              Text('طلبك تحت المراجعة', key: const Key('not_courier_pending'), style: bodyBold)
            else
              SizedBox(
                height: 48,
                width: double.infinity,
                child: FilledButton(
                  key: const Key('not_courier_apply'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CourierApplyPage())),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: Text('سجّل كمندوب', style: t(14, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
          ]),
        ),
      ),
    ])));
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    if (_showGate) return _notCourierView();
    return AppDirectionality(child: PageScaffold(
        child: RefreshIndicator(
          onRefresh: _refreshLive,
          child: ListView(
          // السحب للتحديث لازم يشتغل حتى لو القايمة قصيرة أو فاضية.
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: [
            PageHeader(
              title: 'لوحة الدليفري',
              subtitle:
                  trArgs('{0} • مندوب', [live.userName ?? 'مندوب']),
              action: null,
            ),
            if (_sharing)
              Container(
                key: const Key('sharing_banner'),
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.green.withValues(alpha: .12), borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  const Icon(Icons.my_location, size: 18, color: AppColors.green),
                  const SizedBox(width: 8),
                  Expanded(child: Text('بنشارك موقعك مع العميل طول ما التطبيق مفتوح والطلب شغال', style: t(12, color: AppColors.green))),
                ]),
              ),
            if (_loading) ...[
              const SizedBox(height: 120),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              Center(child: Text('بيحمّل بيانات اللوحة...', style: caption)),
            ] else if (_loadError) ...[
              Padding(
                padding: const EdgeInsets.all(16),
                child: AppCard(
                  child: Column(
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppColors.red, size: 40),
                      const SizedBox(height: 12),
                      Text('حصل خطأ في تحميل البيانات', style: titleSm),
                      const SizedBox(height: 4),
                      Text('اتأكد من الاتصال وحاول تاني.',
                          style: caption),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 48,
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _load,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text('إعادة المحاولة',
                              style: t(14,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_liveNote != null) ...[
                      AppCard(
                        child: Row(
                          children: [
                            const Icon(Icons.info_outline,
                                color: AppColors.orange, size: 22),
                            const SizedBox(width: 10),
                            Expanded(child: Text(_liveNote!, style: caption)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _identityCard(),
                    const SizedBox(height: 12),
                    if (_dataWarnings.isNotEmpty) ...[
                      AppCard(
                        child: Row(children: [
                          const Icon(Icons.warning_amber_rounded, color: AppColors.orange, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(trArgs('مش واصل دلوقتي: {0} — اسحب لتحديث البيانات.', [joinList(_dataWarnings)]),
                                  style: caption)),
                        ]),
                      ),
                      const SizedBox(height: 12),
                    ],
                    _onlineCard(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _statBox(
                            _liveMode
                                ? '${_stats?['completed'] ?? 0}'
                                : '0',
                            _liveMode ? 'طلب مكتمل' : 'طلب اليوم'),
                        const SizedBox(width: 10),
                        _statBox(
                            _liveMode ? trArgs('{0} ج', [_balance]) : '0 ج',
                            _liveMode ? 'الرصيد' : 'أرباح اليوم'),
                      ],
                    ),
                    if (_liveMode && _ratings.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      AppCard(
                        key: const Key('courier_ratings_card'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('آخر التقييمات', style: titleSm),
                            const SizedBox(height: 6),
                            for (final r in _ratings.take(5))
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                    // kind: delivery | cart — عشان المندوب يعرف التقييم من أنهي نوع طلب.
                                    '${'★' * (((r as Map)['stars'] as num?)?.toInt() ?? 0)} ${r['comment'] ?? ''}${(r as Map)['kind'] == 'cart' ? tr(' · سلة') : ''}'.trim(),
                                    style: caption),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                            child: _tabButton(
                                0, 'متاح', Icons.list_alt_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(1, 'طلبي الحالي',
                                Icons.local_shipping_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(2, 'المحفظة',
                                Icons.account_balance_wallet_outlined)),
                      ],
                    ),
                    if (_focusBusy || _focusNote != null) ...[
                      AppCard(
                        key: const Key('courier_focus_status'),
                        child: Row(children: [
                          if (_focusBusy)
                            const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2)),
                          if (_focusBusy) const SizedBox(width: 10),
                          Expanded(
                              child: Text(
                                  _focusBusy
                                      ? 'بنجيب الطلب من السيرفر...'
                                      : _focusNote!,
                                  style: caption)),
                        ]),
                      ),
                      const SizedBox(height: 10),
                    ],
                    const SizedBox(height: 16),
                    if (_tab == 0)
                      KeyedSubtree(
                          key: const Key('courier_tab_available'),
                          child: _availableTab()),
                    if (_tab == 1)
                      KeyedSubtree(
                          key: const Key('courier_tab_current'),
                          child: _currentTab()),
                    if (_tab == 2)
                      KeyedSubtree(
                          key: const Key('courier_tab_wallet'),
                          child: _walletTab()),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ],
          ),
        ),
      ),
    );
  }

  Widget _identityCard() {
    return AppCard(
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.orange,
              borderRadius: BorderRadius.circular(28),
            ),
            clipBehavior: Clip.antiAlias,
            child: (_liveMode && _status?['has_avatar'] == true && _status?['user_id'] != null)
                ? SquareImage.network(
                    '${live.client.courierPhotoUrl((_status!['user_id'] as num).toInt())}?v=$_avatarV',
                    key: ValueKey('courier_avatar_$_avatarV'),
                    headers: {'Authorization': 'Bearer ${live.client.token}'},
                    errorBuilder: (_, __, ___) => const Icon(Icons.person, color: Colors.white),
                  )
                : Center(
                    child: AvatarInitial(live.userName ?? 'م',
                        style: t(26,
                            weight: FontWeight.w900, color: Colors.white),
                        fallbackSize: 30,
                        fallbackColor: Colors.white),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(live.userName ?? 'مندوب', style: titleSm),
                const SizedBox(height: 2),
                // التقييم بالنجوم مسموح للمندوب بس (تقييمه هو).
                Row(
                  children: [
                    const Icon(Icons.star, color: AppColors.amber, size: 16),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(_ratingLine(),
                          style: t(12,
                              weight: FontWeight.w700, color: AppColors.ink)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: OutlinedButton(
              key: const Key('courier_change_avatar'),
              onPressed: _changeAvatar,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.orange),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('غيّر الصورة',
                  style: t(12,
                      weight: FontWeight.w800, color: AppColors.orange)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _onlineCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_online ? 'متاح للتوصيل' : 'مش متاح دلوقتي',
                        style: titleSm),
                    const SizedBox(height: 2),
                    Text(
                      'السويتش ده مركزي — بيحدد ظهورك للطلبات المتاحة.',
                      style: caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: _online,
                activeThumbColor: AppColors.green,
                onChanged: (v) {
                  if (!_liveMode) {
                    setState(() => _online = v);
                    showAppSnack(
                        context,
                        v
                            ? 'أنت متاح دلوقتي'
                            : 'أنت مش متاح');
                    return;
                  }
                  setState(() => _online = v); // optimistic
                  _runLive(() async {
                    try {
                      final r = await live.client.courierSetOnline(v);
                      if (mounted) {
                        setState(() => _online = r['receiving'] == true);
                      }
                    } catch (_) {
                      if (mounted) setState(() => _online = !v);
                      rethrow;
                    }
                  });
                },
              ),
            ],
          ),
          if (!_online) ...[
            const SizedBox(height: 8),
            Text('وأنت مش متاح مش هتظهر لك طلبات جديدة.',
                style: t(12,
                    weight: FontWeight.w700, color: AppColors.muted)),
          ],
          if (_liveMode && (_status?['reasons'] as List?)?.isNotEmpty ==
              true) ...[
            const SizedBox(height: 8),
            for (final r in (_status!['reasons'] as List))
              Text('• $r',
                  style: t(12,
                      weight: FontWeight.w700, color: AppColors.red)),
          ],
        ],
      ),
    );
  }

  Widget _statBox(String value, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: [
            Text(value,
                style:
                    t(20, weight: FontWeight.w900, color: AppColors.heading)),
            Text(label, style: caption),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(int index, String label, IconData icon) {
    final selected = _tab == index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() {
            _tab = index;
            if (index == 1) _badgeCurrent = false;
          });
          // في الوضع الحي: تبديل التبويب بيعمل تحديث من السيرفر (مفيش polling).
          if (_liveMode) _refreshLive();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.orange : AppColors.line),
          ),
          child: Column(
            children: [
              Icon(icon,
                  color: selected ? Colors.white : AppColors.muted, size: 20),
              const SizedBox(height: 4),
              Text(label,
                  style: t(12,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink)),
              if (index == 1 && _badgeCurrent)
                Container(
                  key: const Key('courier_current_dot'),
                  margin: const EdgeInsets.only(top: 3),
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                      color: AppColors.orange, shape: BoxShape.circle),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _availableTab() {
    if (_liveMode) return _liveAvailableTab();
    if (!_online) {
      return AppCard(
        child: Column(
          children: [
            Icon(Icons.pause_circle_outlined,
                color: AppColors.muted, size: 40),
            const SizedBox(height: 8),
            Text('أنت مش متاح دلوقتي', style: titleSm),
            const SizedBox(height: 4),
            Text('شغّل سويتش «متاح للتوصيل» عشان تظهر لك الطلبات.',
                style: caption, textAlign: TextAlign.center),
          ],
        ),
      );
    }
    if (_available.isEmpty) {
      return _emptyCard(
        'مفيش طلبات متاحة دلوقتي',
        'لما ييجي طلب جديد هيظهر هنا.',
        _restoreDemoLists,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'طلبات متاحة'),
        const SizedBox(height: 12),
        ..._available.map((o) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(o.shop, style: titleSm)),
                        Text(trArgs('طلب {0}', [o.id]),
                            style: t(12,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(o.items, style: body),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined,
                            size: 14, color: AppColors.muted),
                        const SizedBox(width: 4),
                        Expanded(child: Text(o.address, style: caption)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text('قيمة الطلب: ', style: caption),
                        priceText(o.value, size: 13),
                        const Spacer(),
                        Text('الأجرة بتتقترح بعد القبول', style: caption),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: FilledButton(
                              onPressed: () => _acceptOrder(o),
                              style: FilledButton.styleFrom(
                                backgroundColor: AppColors.orange,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              child: Text('قبول',
                                  style: t(14,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 44,
                            child: OutlinedButton(
                              onPressed: () => _rejectOrder(o),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: AppColors.red),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                              ),
                              child: Text('رفض',
                                  style: t(14,
                                      weight: FontWeight.w800,
                                      color: AppColors.red)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  /// حوار «قبول بأجرة مختلفة»: المندوب يكتب أجرته قبل القبول، وبعد القبول
  /// نبعتها فورًا كاقتراح للعميل (counter=true لو العميل كان عارض أجرة).
  Future<void> _acceptWithFareDialog(int id, double? offerFee) async {
    final ctl = TextEditingController(text: offerFee != null ? offerFee.round().toString() : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(
        title: const Text('اقبل بأجرة مختلفة'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (offerFee != null)
            Text(trArgs('العميل عارض {0} ج — اكتب الأجرة اللي تناسبك وهتوصله للموافقة.', [offerFee.round()]),
                style: caption),
          if (offerFee == null)
            Text('اكتب الأجرة المقترحة — هتوصل للعميل فور القبول.', style: caption),
          SizedBox(height: 12),
          TextField(
            key: Key('counter_fare'),
            controller: ctl,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: InputDecoration(labelText: tr('الأجرة (ج)')),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('رجوع')),
          TextButton(key: Key('counter_fare_ok'), onPressed: () => Navigator.pop(c, true), child: const Text('اقبل وابعت الأجرة')),
        ],
      );
      },
    );
    if (ok != true || !mounted) return;
    final fee = parseNumInput(ctl.text) ?? 0;
    if (fee <= 0 || fee > 5000) {
      showAppSnack(context, 'اكتب أجرة صحيحة أكبر من صفر');
      return;
    }
    await _runLive(() async {
      await live.client.courierAcceptOrder(id, counter: offerFee != null);
      await live.client.courierProposeFare(id, fee);
      if (mounted) showAppSnack(context, trArgs('قبلت الطلب #{0} وبعتّ الأجرة للعميل', [id]));
      await _refreshLive();
      // الطلب بقى «طلبي الحالي»: ننقل التاب معاه ونبرزه.
      await _jumpToCurrentOrder(id);
    });
  }

  /// تبويب «متاح» في الوضع الحي: عروض /courier/available الحقيقية.

  /// آخر الطلبات المنتهية (id + الحالة + الأجرة) زي main (courier.js: c_old).
  Widget _finishedSection() {
    final done = [
      for (final o in _liveOrders)
        if (o is Map && (o['status'] == 'completed' || o['status'] == 'cancelled' || o['status'] == 'canceled')) o
    ].take(5).toList();
    if (done.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      const SectionHeader(title: 'آخر طلباتي المنتهية'),
      const SizedBox(height: 8),
      ...done.map((o) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AppCard(
              child: Row(children: [
                Expanded(child: Text(trArgs('طلب #{0}', [o['id']]), style: bodyBold)),
                Text('${cartOrderLabel('${o['status']}')}', style: caption),
                const SizedBox(width: 10),
                Text(trArgs('{0} ج', [o['fee'] ?? '—']), style: bodyBold),
              ]),
            ),
          )),
    ]);
  }

  Widget _liveAvailableTab() {
    // main (static/js/courier.js) بيعرض التابات والطلبات حتى لو استقبال الطلبات
    // متوقف، وبيحطّ ملاحظة بس. نفس السلوك هنا بدل ما نحجب كل حاجة.
    final offlineNote = !_online
        ? AppCard(
            child: Row(children: [
              const Icon(Icons.pause_circle_outlined, color: AppColors.orange, size: 22),
              const SizedBox(width: 10),
              Expanded(
                  child: Text('استقبال الطلبات متوقف — شغّل سويتش «متاح للتوصيل» عشان تظهر لك الطلبات.',
                      style: caption)),
            ]),
          )
        : null;
    final offers = [
      for (final o in _liveAvailable)
        if (o is Map && (o['taken'] ?? 0) != 1) o
    ];
    if (offers.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (offlineNote != null) ...[offlineNote, const SizedBox(height: 10)],
          // طلبات السلة (قرار المالك 10:45): توصيلة واحدة بمحطات متعددة.
          CourierCartPanel(
            onAccepted: _jumpToCurrentCart,
            focusOrderId: widget.focusCartOrderId),
          _emptyCard(
            'مفيش طلبات متاحة دلوقتي',
            'لما ييجي طلب جديد هيظهر هنا.',
            _refreshLive,
          ),
          _finishedSection(),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (offlineNote != null) ...[offlineNote, const SizedBox(height: 10)],
        CourierCartPanel(
            onAccepted: _jumpToCurrentCart,
            focusOrderId: widget.focusCartOrderId),
        _finishedSection(),
        const SectionHeader(title: 'طلبات متاحة'),
        const SizedBox(height: 12),
        ...offers.map((o) {
          final id = (o['id'] as num?)?.toInt() ?? 0;
          final region = '${o['region_name'] ?? ''}';
          final offerFee = (o['offer_fee'] as num?)?.toDouble();
          final expires = (o['expires_in'] as num?)?.toInt() ?? 0;
          // إشعار طلب جديد بيفتح اللوحة على الطلب ده: بنبرزه بإطار برتقالي.
          final focus = widget.focusOrderId == id;
          return Padding(
            key: focus ? _focusKey : null,
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              key: focus ? const Key('courier_focus_order') : null,
              borderColor: focus && _focusLit ? AppColors.orange : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(trArgs('طلب توصيل #{0}', [id]), style: titleSm)),
                      if (expires > 0)
                        Text(trArgs('ينتهي خلال {0} ث', [expires]),
                            style: t(12,
                                weight: FontWeight.w800,
                                color: AppColors.red)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_on_outlined,
                          size: 14, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(child: Text(region, style: caption)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    offerFee != null
                        ? trArgs('أجرة معروضة من العميل: {0} ج', [offerFee.round()])
                        : 'الأجرة بتتقترح بعد القبول',
                    style: caption,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: FilledButton(
                            onPressed: _actionBusy
                                ? null
                                : () => _runLive(() async {
                                      await live.client
                                          .courierAcceptOrder(id);
                                      if (mounted) {
                                        showAppSnack(context,
                                            trArgs('قبلت الطلب #{0}', [id]));
                                      }
                                      await _refreshLive();
                                      await _jumpToCurrentOrder(id);
                                    }),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.orange,
                              shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(10)),
                            ),
                            child: Text('قبول',
                                style: t(14,
                                    weight: FontWeight.w800,
                                    color: Colors.white)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: OutlinedButton(
                            onPressed: _actionBusy
                                ? null
                                : () => _runLive(() async {
                                      await live.client
                                          .courierRejectOrder(id);
                                      if (mounted) {
                                        showAppSnack(context,
                                            trArgs('رفضت الطلب #{0}', [id]));
                                      }
                                      await _refreshLive();
                                    }),
                            style: OutlinedButton.styleFrom(
                              side:
                                  const BorderSide(color: AppColors.red),
                              shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(10)),
                            ),
                            child: Text('رفض',
                                style: t(14,
                                    weight: FontWeight.w800,
                                    color: AppColors.red)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  // قبول بأجرة مختلفة: المندوب يقبل الطلب ويقترح أجرته
                  // في نفس اللحظة — العميل يوافق أو يرفض قبل بدء التوصيل.
                  SizedBox(
                    height: 40,
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: _actionBusy ? null : () => _acceptWithFareDialog(id, offerFee),
                      icon: const Icon(Icons.price_change_outlined, size: 18, color: AppColors.orange),
                      label: Text('قبول بأجرة مختلفة', style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _currentTab() {
    if (_liveMode) {
      final w = _liveCurrentTab();
      // الطلب المستهدف في تاب «طلبي الحالي»: نفس مفتاح الـscroll.
      final target = _liveCurrentId;
      final hit = target != null &&
          (target == widget.focusOrderId || target == _highlightId);
      if (!hit) return w;
      return KeyedSubtree(
        key: _focusKey,
        child: Container(
          key: const Key('courier_current_focus'),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: (_focusLit || _highlightLit)
                    ? AppColors.orange
                    : Colors.transparent,
                width: 2),
          ),
          child: w,
        ),
      );
    }
    final order = _current;
    if (order == null) {
      return _emptyCard(
        'مفيش طلب حالي',
        _lastDeliveredId == null
            ? 'اقبل طلب من تبويب «متاح» عشان يظهر هنا.'
            : trArgs('تم تسليم الطلب {0} — شكرًا.', [_lastDeliveredId]),
        () => setState(() => _tab = 0),
        actionLabel: 'روح لتبويب متاح',
      );
    }
    final idx = switch (_currentStatus) {
      OrderStatus.accepted => 0,
      OrderStatus.ready => 1,
      OrderStatus.picked => 2,
      _ => 0,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(order.shop, style: titleSm)),
                  Text(trArgs('طلب {0}', [order.id]),
                      style: t(12,
                          weight: FontWeight.w800,
                          color: AppColors.orange)),
                ],
              ),
              const SizedBox(height: 4),
              Text(order.items, style: body),
              const SizedBox(height: 2),
              Row(
                children: [
                  Icon(Icons.location_on_outlined,
                      size: 14, color: AppColors.muted),
                  const SizedBox(width: 4),
                  Expanded(child: Text(order.address, style: caption)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('قيمة الطلب: ', style: caption),
                  priceText(order.value, size: 13),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OrderTimelineCard(
          statusLabel: _currentStatus.label,
          badgeBg: AppColors.cream,
          badgeColor: AppColors.orange,
          progress: (idx + 1) / 4,
          steps: _stepsFor(idx),
        ),
        const SizedBox(height: 12),
        _fareCard(),
        const SizedBox(height: 12),
        if (_currentStatus == OrderStatus.accepted)
          OrangeButton(
            label: 'المحل جهّز الطلب',
            icon: Icons.restaurant_outlined,
            onTap: _advanceStatus,
          ),
        if (_currentStatus == OrderStatus.ready)
          OrangeButton(
            label: 'استلمت من المحل',
            icon: Icons.shopping_bag_outlined,
            onTap: _advanceStatus,
          ),
        if (_currentStatus == OrderStatus.picked) _handoverCard(),
      ],
    );
  }

  /// تبويب «طلبي الحالي» في الوضع الحي: من /courier/orders.
  Widget _liveCurrentTab() {
    final o = _liveCurrent;
    if (o == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CourierCartPanel(
              key: _cartKey,
              mine: true,
              onChanged: _refreshLive,
              focusOrderId: _highlightCartId),
          _emptyCard(
            'مفيش طلب حالي',
            _lastDeliveredId == null
                ? 'اقبل طلب من تبويب «متاح» عشان يظهر هنا.'
                : trArgs('تم تسليم الطلب {0} — شكرًا.', [_lastDeliveredId]),
            () => setState(() => _tab = 0),
            actionLabel: 'روح لتبويب متاح',
          ),
        ],
      );
    }
    final id = (o['id'] as num?)?.toInt() ?? 0;
    final status = '${o['status'] ?? ''}';
    final fareStatus = '${o['fare_status'] ?? ''}';
    final fee = (o['fee'] as num?)?.toDouble();
    const stepIdx = {
      'assigned': 0,
      'heading_pickup': 1,
      'picked_up': 2,
      'heading_customer': 2,
      'arrived': 2,
      'awaiting_confirmation': 2,
    };
    final idx = stepIdx[status] ?? 0;
    // طلب «استلام من صيدلية/محل»: بلا أجرة، وينتهي عند التسليم للعميل (heading_customer -> completed) بلا «وصلت» ولا كود — زي main (provider_delivery.NEXT)
    final origin = '${o['origin_type'] ?? ''}';
    final pickup = origin == 'provider_pickup' || origin == 'shop_pickup';
    final nextTo = <String, String>{
      'assigned': 'heading_pickup',
      'heading_pickup': 'picked_up',
      'picked_up': 'heading_customer',
      'heading_customer': pickup ? 'completed' : 'arrived',
      if (!pickup) 'arrived': 'awaiting_confirmation',
    };
    final isShop = origin == 'shop_pickup';
    // نصوص طلب الاستلام مطابقة لـ static/pdelivery-courier.js (NXP / NXS)
    final nextLabel = <String, String>{
      'assigned': pickup ? (isShop ? 'أنا في الطريق للمحل' : 'أنا في الطريق للصيدلية') : 'تحركت للمحل',
      'heading_pickup': pickup ? (isShop ? 'استلمت الأوردر من المحل' : 'استلمت الأوردر من الصيدلية') : 'استلمت من المحل',
      'picked_up': pickup ? 'أنا في الطريق للعميل' : 'في الطريق للعميل',
      'heading_customer': pickup ? 'سلّمت الأوردر للعميل ✓' : 'وصلت للعميل',
      if (!pickup) 'arrived': 'ابدأ تأكيد التسليم',
    };
    const nextIcon = {
      'assigned': Icons.directions_bike_outlined,
      'heading_pickup': Icons.shopping_bag_outlined,
      'picked_up': Icons.local_shipping_outlined,
      'heading_customer': Icons.pin_drop_outlined,
      'arrived': Icons.verified_outlined,
    };
    final custName = o['customer_name'];
    final custPhone = o['customer_phone'];
    final pdPhone = o['pd_cust_phone'];
    final pdPrice = o['pd_price'];
    final pdNote = o['pd_note'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // طلبات السلة (قرار المالك 10:45): رحلة بمحطات متعددة وأجرة واحدة.
        CourierCartPanel(
            key: _cartKey,
            mine: true,
            onChanged: _refreshLive,
            focusOrderId: _highlightCartId),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text(trArgs('طلب توصيل #{0}', [id]), style: titleSm)),
                  Text(_statusLabel(status),
                      style: t(12,
                          weight: FontWeight.w800,
                          color: AppColors.orange)),
                ],
              ),
              const SizedBox(height: 4),
              if (pickup)
                Text(isShop ? '🏪 استلام من محل' : '🏪 استلام من صيدلية', key: const Key('courier_pickup_kind'), style: caption),
              if ('${o['pickup_text'] ?? ''}'.isNotEmpty)
                Text(pickup ? trArgs('الاستلام من: {0}', [o['pickup_text']]) : trArgs('من: {0}', [o['pickup_text']]), style: body),
              if ('${o['dropoff_text'] ?? ''}'.isNotEmpty)
                Text(pickup ? trArgs('عنوان العميل: {0}', [o['dropoff_text']]) : trArgs('إلى: {0}', [o['dropoff_text']]), style: body),
              if (!pickup && '${o['details'] ?? ''}'.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text('${o['details']}', style: caption),
              ],
              if (pickup) ...[
                // في طلب الاستلام customer_phone هو رقم المؤسسة (صيدلية/محل) والعميل الحقيقي في pd_cust_phone
                if (pdPhone != null && '$pdPhone'.isNotEmpty)
                  Text(trArgs('رقم العميل — {0}', [pdPhone]), key: const Key('courier_pd_phone'), style: bodyBold),
                if (pdPrice != null)
                  Text(trArgs('سعر الأوردر: {0} ج', [(pdPrice as num).round()]), key: const Key('courier_pd_price'), style: body),
                if (pdNote != null && '$pdNote'.trim().isNotEmpty)
                  Text(trArgs('التفاصيل: {0}', [pdNote]), key: const Key('courier_pd_note'), style: caption),
                // قرار المالك (7 ديسمبر 2026): رقم الصيدلية/المحل للمندوب عشان يرن عليه —
                // الرقم ده أصلاً هو customer_phone في طلب الاستلام (المؤسسة هي صاحب الطلب)،
                // فبقى لينك اتصال بدل نص جاف.
                if (custPhone != null)
                  Row(children: [
                    Text(tr(isShop ? 'المحل —' : 'الصيدلية —'), style: caption),
                    courierPhoneLink('$custPhone',
                        key: Key('courier_pickup_place_phone_$id')),
                  ]),
                const SizedBox(height: 8),
                Text('لا أجرة داخل التطبيق لهذا الطلب', key: const Key('courier_no_fare'), style: caption),
              ] else ...[
                if (custName != null || custPhone != null) ...[
                  const SizedBox(height: 4),
                  Text(
                      trArgs('العميل: {0}{1}', [custName ?? '', custPhone != null ? ' — $custPhone' : '']),
                      style: caption),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('الأجرة: ', style: caption),
                    if (fareStatus == 'approved' && fee != null)
                      priceText(fee.round(), size: 13)
                    else
                      Text('لسه بتتفاوض', style: caption),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        OrderTimelineCard(
          statusLabel: _statusLabel(status),
          badgeBg: AppColors.cream,
          badgeColor: AppColors.orange,
          progress: (idx + 1) / 4,
          steps: _stepsFor(idx),
        ),
        const SizedBox(height: 12),
        if (!pickup) ...[
          _liveFareCard(id, fareStatus, fee),
          const SizedBox(height: 12),
        ],
        if (status == 'awaiting_confirmation')
          _liveHandoverCard(id)
        else if (nextTo.containsKey(status) && fareStatus == 'approved')
          OrangeButton(
            label: nextLabel[status]!,
            icon: nextIcon[status]!,
            onTap: () async {
              // التسليم النهائي لطلب الاستلام بتأكيد لمنع الضغط بالخطأ (زي main)
              if (pickup && status == 'heading_customer' && !await _confirmDelivered()) return;
              await _runLive(() async {
                await live.client.courierAdvanceOrder(id, nextTo[status]!);
                if (nextTo[status] == 'completed') _lastDeliveredId = '#$id';
                await _refreshLive();
              });
            },
          )
        else if (nextTo.containsKey(status))
          Text('هتقدر تحرك الطلب بعد ما العميل يوافق على الأجرة.',
              style: caption),
        if (status == 'assigned' || status == 'heading_pickup') ...[
          const SizedBox(height: 10),
          TextButton.icon(
            key: const Key('courier_release_btn'),
            onPressed: () => _releaseOrder(id),
            icon: Icon(Icons.undo, size: 18, color: AppColors.muted),
            label: Text('التخلي عن الطلب', style: t(13, weight: FontWeight.w700, color: AppColors.muted)),
          ),
        ],
      ],
    );
  }

  Future<bool> _confirmDelivered() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          AppLangScope.of(ctx);
          return AppDirectionality(
            child: AlertDialog(content: Text('تأكيد: سلّمت الأوردر للعميل؟'), actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('إلغاء')),
              FilledButton(key: const Key('courier_confirm_delivered'), onPressed: () => Navigator.pop(ctx, true), child: Text('تأكيد')),
            ]));
        });
    return ok == true;
  }

  String _statusLabel(String s) => switch (s) {
        'assigned' => 'تم القبول',
        'heading_pickup' => 'في الطريق للمحل',
        'picked_up' => 'تم الاستلام',
        'heading_customer' => 'في الطريق للعميل',
        'arrived' => 'وصلت للعميل',
        'awaiting_confirmation' => 'بانتظار كود التسليم',
        'completed' => 'تم التوصيل',
        _ => s,
      };

  Widget _liveFareCard(int id, String fareStatus, double? fee) {
    return AppCard(
      key: _fareKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('أجرة التوصيل', style: titleSm),
          const SizedBox(height: 4),
          Text(
            'أنت بتقترح الأجرة، والمستخدم بيوافق عليها قبل ما تبدأ التوصيل.',
            style: caption,
          ),
          const SizedBox(height: 12),
          if (fareStatus == 'draft' || fareStatus == 'none') ...[
            TextField(
              key: const Key('courier_fare_input'),
              focusNode: _fareFocus,
              controller: _fareController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                hintText: tr('اكتب الأجرة المقترحة (ج)'),
                hintStyle: caption,
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.line),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton(
                onPressed: _actionBusy
                    ? null
                    : () {
                        final v =
                            parseNumInput(_fareController.text)?.toInt() ?? 0;
                        if (v <= 0) {
                          showAppSnack(
                              context, 'اكتب أجرة صحيحة أكبر من صفر');
                          return;
                        }
                        _runLive(() async {
                          await live.client
                              .courierProposeFare(id, v.toDouble());
                          if (mounted) {
                            showAppSnack(context,
                                trArgs('اتبعتت الأجرة {0} ج — بانتظار موافقة المستخدم', [v]));
                          }
                          await _refreshLive();
                        });
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('اقترح الأجرة',
                    style: t(14,
                        weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ],
          if (fareStatus == 'proposed')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                trArgs('اقترحت أجرة {0} ج — بانتظار موافقة المستخدم.', [fee?.round() ?? '']),
                style: bodyBold,
              ),
            ),
          if (fareStatus == 'approved')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outlined,
                      color: AppColors.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trArgs('وافق المستخدم على الأجرة {0} ج.', [fee?.round() ?? '']),
                      style: bodyBold,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط.',
            style: caption,
          ),
        ],
      ),
    );
  }

  Widget _liveHandoverCard(int id) {
    final codeReady = _codeController.text.trim().length == 6;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('كود التسليم', style: titleSm),
          const SizedBox(height: 4),
          Text(
            'اطلب كود التسليم من العميل قبل ما تسلّم الطلب — من غيره مش هينفع تأكد التسليم.',
            style: caption,
          ),
          const SizedBox(height: 12),
          TextField(
            key: Key('courier_code_$id'),
            controller: _codeController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              const DigitsOnlyFormatter(),
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (_) => setState(() => _codeError = null),
            decoration: InputDecoration(
              hintText: tr('اكتب كود التسليم (6 أرقام)'),
              hintStyle: caption,
              filled: true,
              fillColor: AppColors.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.line),
              ),
            ),
          ),
          if (_codeError != null) ...[
            const SizedBox(height: 6),
            Text(_codeError!,
                style:
                    t(12, weight: FontWeight.w700, color: AppColors.red)),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton(
              onPressed: codeReady && !_actionBusy
                  ? () => _runLive(() async {
                        try {
                          await live.client.courierHandover(
                              id, normalizeDigits(_codeController.text.trim()));
                        } on api.ApiError catch (e) {
                          if (mounted) {
                            setState(() => _codeError = e.message);
                          }
                          return;
                        }
                        if (mounted) {
                          setState(() {
                            _lastDeliveredId = '#$id';
                            _liveCurrentId = null;
                            _codeController.clear();
                            _codeError = null;
                          });
                          showAppSnack(context, 'تم التسليم — شكرًا');
                        }
                        await _refreshLive();
                      })
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green,
                disabledBackgroundColor: AppColors.line,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('تأكيد التسليم',
                  style:
                      t(15, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _fareCard() {
    return AppCard(
      key: _fareKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('أجرة التوصيل', style: titleSm),
          const SizedBox(height: 4),
          Text(
            'أنت بتقترح الأجرة، والمستخدم بيوافق عليها قبل ما تبدأ التوصيل.',
            style: caption,
          ),
          const SizedBox(height: 12),
          if (_fareState == 'none') ...[
            TextField(
              key: const Key('courier_fare_input'),
              focusNode: _fareFocus,
              controller: _fareController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                hintText: tr('اكتب الأجرة المقترحة (ج)'),
                hintStyle: caption,
                filled: true,
                fillColor: AppColors.bg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: AppColors.line),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton(
                onPressed: _suggestFare,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.navy,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                child: Text('اقترح الأجرة',
                    style: t(14,
                        weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ],
          if (_fareState == 'waiting') ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                trArgs('اقترحت أجرة {0} ج — بانتظار موافقة المستخدم.', [_fareValue]),
                style: bodyBold,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => setState(() => _fareState = 'approved'),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.green),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text('محاكاة موافقة المستخدم',
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.green)),
              ),
            ),
          ],
          if (_fareState == 'approved') ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outlined,
                      color: AppColors.green),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      trArgs('وافق المستخدم على الأجرة {0} ج.', [_fareValue]),
                      style: bodyBold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() {
                _fareState = 'none';
                _fareController.clear();
              }),
              child: Text('غيّر الأجرة',
                  style: t(13,
                      weight: FontWeight.w800, color: AppColors.orange)),
            ),
          ],
          const SizedBox(height: 8),
          Text(
            'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط.',
            style: caption,
          ),
        ],
      ),
    );
  }

  Widget _handoverCard() {
    final codeReady = _codeController.text.trim().length >= 6;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('كود التسليم', style: titleSm),
          const SizedBox(height: 4),
          Text(
            'اطلب كود التسليم من العميل قبل ما تسلّم الطلب — من غيره مش هينفع تأكد التسليم.',
            style: caption,
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('courier_code_demo'),
            controller: _codeController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              const DigitsOnlyFormatter(),
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (_) => setState(() => _codeError = null),
            decoration: InputDecoration(
              hintText: tr('اكتب كود التسليم (6 أرقام)'),
              hintStyle: caption,
              filled: true,
              fillColor: AppColors.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: AppColors.line),
              ),
            ),
          ),
          if (_codeError != null) ...[
            const SizedBox(height: 6),
            Text(_codeError!,
                style: t(12, weight: FontWeight.w700, color: AppColors.red)),
          ],
          const SizedBox(height: 10),
          SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton(
              onPressed: codeReady ? _confirmHandover : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.green,
                disabledBackgroundColor: AppColors.line,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('تأكيد التسليم',
                  style: t(15, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _walletTab() {
    if (_liveMode) return _liveWalletTab();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('رصيدك', style: titleSm),
              const SizedBox(height: 4),
              priceText(_balance, size: 24, color: AppColors.heading),
              const SizedBox(height: 2),
              Text('الرصيد مفيش شحن حقيقي.', style: caption),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('اشحن رصيدك', style: titleSm),
              const SizedBox(height: 8),
              TextField(
                controller: _topupController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: tr('اكتب المبلغ (ج)'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _topUp,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('اشحن الرصيد',
                      style: t(14,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: 'المعاملات'),
        const SizedBox(height: 12),
        if (_txns.isEmpty)
          _emptyCard(
            'مفيش معاملات لسه',
            'معاملاتك هتظهر هنا.',
            () {},
            actionLabel: '',
          )
        else
          ..._txns.map((txn) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: (txn.$3
                                  ? AppColors.green
                                  : AppColors.red)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          txn.$3
                              ? Icons.arrow_downward_outlined
                              : Icons.arrow_upward_outlined,
                          color: txn.$3 ? AppColors.green : AppColors.red,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: Text(txn.$1, style: bodyBold)),
                      Text(
                        trArgs('{0}{1} ج', [txn.$3 ? '+' : '-', txn.$2]),
                        style: t(14,
                            weight: FontWeight.w800,
                            color: txn.$3
                                ? AppColors.green
                                : AppColors.red),
                      ),
                    ],
                  ),
                ),
              )),
      ],
    );
  }

  /// تبويب المحفظة في الوضع الحي: /courier/wallet + طلبات الشحن الحقيقية.
  Widget _liveWalletTab() {
    final w = _wallet ?? const {};
    final bal = ((w['balance'] ?? 0) as num).round();
    final avail = ((w['available'] ?? 0) as num).round();
    final held = ((w['held'] ?? 0) as num).round();
    final entries = (w['entries'] as List?) ?? const [];
    final topups = (w['topups'] as List?) ?? const [];
    final instructions = '${w['topup_instructions'] ?? ''}'.trim();
    String kindLabel(Map e) {
      final kind = '${e['kind'] ?? ''}';
      final ref = e['ref_id'];
      return switch (kind) {
        'commission' => trArgs('عمولة طلب #{0}', [ref]),
        'topup' => 'شحن رصيد',
        'adjustment' => ('${e['reason'] ?? ''}'.isNotEmpty
            ? '${e['reason']}'
            : 'تعديل إداري'),
        _ => kind.isNotEmpty ? kind : 'حركة',
      };
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('رصيدك', style: titleSm),
              const SizedBox(height: 4),
              priceText(bal, size: 24, color: AppColors.heading),
              const SizedBox(height: 2),
              Text(trArgs('متاح: {0} ج{1}', [avail, held > 0 ? trArgs(' • محجوز لطلبات جارية: {0} ج', [held]) : '']),
                  style: caption),
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('اشحن رصيدك', style: titleSm),
              if (instructions.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(instructions, style: caption),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: _topupController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: tr('اكتب المبلغ (ج)'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _topupRefController,
                decoration: InputDecoration(
                  hintText: tr('مرجع التحويل (رقم العملية)'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _actionBusy
                      ? null
                      : () {
                          final v =
                              parseNumInput(_topupController.text)?.toInt() ??
                                  0;
                          final ref = _topupRefController.text.trim();
                          if (v <= 0) {
                            showAppSnack(
                                context, 'اكتب مبلغ صحيح أكبر من صفر');
                            return;
                          }
                          if (ref.length < 4) {
                            showAppSnack(context,
                                'اكتب مرجع التحويل (٤ حروف أو أرقام على الأقل)');
                            return;
                          }
                          _runLive(() async {
                            // مفتاح واحد لطلب الشحن: بيفضل نفسه لو المستخدم
                            // داس تاني، وبيتجدد بعد النجاح.
                            _topupKey ??= newIdempotencyKey();
                            await live.client.courierTopup(
                                amount: v.toDouble(),
                                transferRef: ref,
                                idempotencyKey: _topupKey);
                            _topupKey = null;
                            if (mounted) {
                              showAppSnack(context,
                                  'طلب الشحن اتقدم — هيتراجع من الإدارة');
                              _topupController.clear();
                              _topupRefController.clear();
                            }
                            await _refreshLive();
                          });
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('قدّم طلب الشحن',
                      style: t(14,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
              if (topups.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final tp in topups.take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                              trArgs('طلب شحن {0} ج — {1}', [((tp['amount'] ?? 0) as num).round(), tp['transfer_ref'] ?? '']),
                              style: caption),
                        ),
                        Text(_topupStatusLabel('${tp['status'] ?? ''}'),
                            style: t(12,
                                weight: FontWeight.w800,
                                color: '${tp['status']}' == 'approved'
                                    ? AppColors.green
                                    : '${tp['status']}' == 'rejected'
                                        ? AppColors.red
                                        : AppColors.orange)),
                      ],
                    ),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        const SectionHeader(title: 'المعاملات'),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          _emptyCard(
            'مفيش معاملات لسه',
            'معاملاتك هتظهر هنا.',
            _refreshLive,
          )
        else
          ...entries.map((raw) {
            final e = raw as Map;
            final amount = ((e['amount'] ?? 0) as num).round();
            final incoming = amount >= 0;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: (incoming ? AppColors.green : AppColors.red)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        incoming
                            ? Icons.arrow_downward_outlined
                            : Icons.arrow_upward_outlined,
                        color: incoming ? AppColors.green : AppColors.red,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(kindLabel(e), style: bodyBold)),
                    Text(
                      trArgs('{0}{1} ج', [incoming ? '+' : '', amount]),
                      style: t(14,
                          weight: FontWeight.w800,
                          color:
                              incoming ? AppColors.green : AppColors.red),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  String _topupStatusLabel(String s) => switch (s) {
        'pending' => 'قيد المراجعة',
        'approved' => 'اتقبل',
        'rejected' => 'اترفض',
        _ => s,
      };

  Widget _emptyCard(String title, String sub, VoidCallback onAction,
      {String actionLabel = 'تحديث البيانات'}) {
    return AppCard(
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, color: AppColors.muted, size: 40),
          const SizedBox(height: 8),
          Text(title, style: titleSm),
          const SizedBox(height: 4),
          Text(sub, style: caption, textAlign: TextAlign.center),
          if (actionLabel.isNotEmpty) ...[
            const SizedBox(height: 16),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppColors.orange),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(actionLabel,
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// المسار العام لفتح طلب مندوب بعينه — توصيل أو سلة.
/// الإشعارات والـpush بيمرّوا من هنا، فسلوك «افتح الطلب نفسه» واحد في كل
/// المداخل، وأي نوع طلب جديد (زي رحلات السلة) بياخد نفس المسار بنفس الرقم.
void openCourierOrder(BuildContext context,
    {int? deliveryOrderId, int? cartOrderId, int initialTab = 0}) {
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CourierDashboardScreen(
          initialTab: initialTab,
          focusOrderId: deliveryOrderId,
          focusCartOrderId: cartOrderId)));
}
