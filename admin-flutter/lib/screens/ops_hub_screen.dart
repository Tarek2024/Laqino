import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api.dart';
import '../labels.dart';
import '../theme.dart';
import '../models.dart';
import '../widgets/auth_image.dart';
import 'rx_image_screen.dart';

/// مركز العمليات (طلب المالك 8 ديسمبر 2026): ليستة واحدة للروشتات وطلبات الدليفري وطلبات المندوب
/// من صيدلية/محل وطلبات المنتجات، بفلاتر فوقها وصفوف بتتوسّع في مكانها. كل البيانات من
/// `GET /api/admin/notifications` وكل إجراء من الـendpoints الموجودة.
/// كل النصوص العربية للحالات في `labels.dart` — مفيش خرايط ترجمة جوه الشاشة.
class OpsHubScreen extends StatefulWidget {
  const OpsHubScreen({
    super.key,
    required this.api,
    required this.onSessionExpired,
    this.canAct = true,
    this.active = true,
    this.onOpenRx,
    this.onOpenOrder,
  });
  final AdminApi api;
  final VoidCallback onSessionExpired;

  /// الأدوار: الموظف (staff) بيشوف قراءة بس — السيرفر بيرفض أزرار التدخل عليه 403.
  final bool canAct;

  /// الشاشة هي التاب المختار دلوقتي — التحديث التلقائي بيقف لما تكون في الخلفية.
  final bool active;

  /// فتح تاب الروشتات من صف روشتة (الإجراءات الكاملة هناك).
  final VoidCallback? onOpenRx;

  /// فتح تاب الطلبات (سبب الاعتراض وتفاصيله الكاملة هناك).
  final VoidCallback? onOpenOrder;

  @override
  State<OpsHubScreen> createState() => OpsHubScreenState();
}

class OpsHubScreenState extends State<OpsHubScreen> {
  Feed? _feed;
  String? _error;
  bool _busy = false;
  int _working = 0;
  String _kind = 'all';
  String _status = 'all';
  final Set<String> _open = <String>{};

  /// الصفحة المطلوبة. «حمّل المزيد» بيوسّع الـlimit والسيرفر بيرجّع من الأول:
  /// الطلب الأقدم من أول صفحة كان بيضيع خالص (معروض 100 من 138 ومفيش وصول للباقي).
  static const int _pageSize = 100;
  static const int _step = 100;
  /// سقف السيرفر للصفحة الواحدة (FEED_MAX = 600). فوقه بيقصّ، فبنقف إحنا عند السقف
  /// ونقول للأدمن إن الأقدم مش بيتحمّل، بدل ما الصفوف تختفي من تحت إيده بعد تحديث.
  /// (الفلترة كلها في الكلاينت، فتضييق الفلتر مش بيوصّل لأحداث أقدم من السقف.)
  static const int _feedMax = 600;

  /// مفاتيح العدّادات — نفس مفاتيح السيرفر بالظبط (Feed.counts).
  static const List<String> _countKeys = ['all', 'rx', 'delivery', 'cart', 'courier', 'product', 'partial', 'needs'];

  /// آخر تحديث فشل واللي على الشاشة من تحديث قديم — لازم يبان قبل ما الأدمن يتصرف على بيانات بايتة.
  bool _stale = false;

  /// وقت آخر تحديث ناجح — البانر بيقوله عشان الأدمن يعرف البيانات قديمة بأد إيه.
  DateTime? _lastOk;

  /// مناديب كل طلب: بنجيبهم عند فتح الصف عشان زرار التعيين ما يفتحش شيت فاضي
  /// وما يسمحش بضغط على مندوب محجوب والسيرفر يرفضه 409.
  final Map<int, List<OrderCourier>> _couriers = <int, List<OrderCourier>>{};

  /// صفوف بيتم جلب مناديبهوم دلوقتي — عشان الفتح وإعادة البناء ما يبعتوش طلبين لنفس الصف.
  /// المفتاح نفس مفتاح _open ('kind+id') مش i.id الخام: طلب توصيل #5 وطلب سلة #5
  /// ليهم نفس الرقم، ولو المفتاح خام واحد فيهم بيتخطى بسبب التاني.
  final Set<String> _courierFetching = <String>{};
  final Map<int, List<Courier>> _cartCouriers = <int, List<Courier>>{};

  Timer? _ticker;

  static const List<List<String>> _kindFilters = [
    ['all', 'الكل'],
    ['rx', 'روشتات'],
    ['delivery', 'طلبات دليفري'],
    ['cart', 'طلبات سلة'],
    ['courier', 'طلبات مندوب'],
    ['product', 'طلبات منتجات'],
    ['partial', 'ردود جزئية'],
    ['needs', 'محتاج تدخل'],
  ];

  List<String> get _statusValues {
    if (_kind == 'delivery' || _kind == 'courier') {
      // 'collecting' مش حالة دليفري (بتاعة طلب السلة) — شريحة ميتة اتشالت
      return const ['all', 'searching', 'assigned', 'heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation', 'disputed', 'completed', 'cancelled'];
    }
    if (_kind == 'cart') {
      // 'new' مستحيلة على cart_orders (CHECK بتاعها مفيهاش new) — شريحة ميتة اتشالت
      return const ['all', 'searching', 'assigned', 'collecting', 'heading_customer', 'arrived', 'completed', 'cancelled'];
    }
    if (_kind == 'rx') {
      // حالات الروشتة + «بحث نواقص» (prescriptions.kind='item')
      return const ['all', 'pending', 'forwarded', 'closed', 'items'];
    }
    if (_kind == 'product') {
      return const ['all', 'new'];
    }
    return const ['all'];
  }

  /// الحالات اللي بنعرضها كفلاتر: اللي موجودة فعلًا في الصفحة (+ المختارة حاليًا)
  /// عشان الصف يفضل قصير ومفيش فلتر بيوعد بحاجة مش موجودة.
  List<String> get _shownStatuses {
    final all = _statusValues;
    if (all.length <= 1) return all;
    final present = <String>{};
    for (final i in (_feed?.items ?? const <FeedItem>[])) {
      if (_matchesKind(i)) present.add(_statusKey(i));
    }
    if (_status != 'all') present.add(_status);
    return all.where((s) => s == 'all' || present.contains(s)).toList();
  }

  /// مفتاح الحالة اللي بيتفلتر بيه — «بحث نواقص» مش حالة في السيرفر لكنه نوع روشتة.
  static String _statusKey(FeedItem i) => (i.isRx && i.rxKind == 'item') ? 'items' : i.status;

  @override
  void initState() {
    super.initState();
    _load();
    // تحديث تلقائي كل 30 ثانية طول ما الشاشة قدام: الأدمن اللي سايبها مفتوحة لازم يشوف
    // طلب جديد أو حجز انتهى من غير ما يدوس تحديث.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) => _autoRefresh());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  /// الشاشة ظاهرة فعلًا: التاب المختار، ومفيش شيت/ديالوج فوقنا، والتطبيق في المقدمة.
  bool get _onScreen {
    if (!mounted || !widget.active) return false;
    if (ModalRoute.of(context)?.isCurrent != true) return false;
    final lc = WidgetsBinding.instance.lifecycleState;
    return lc == null || lc == AppLifecycleState.resumed;
  }

  void _autoRefresh() {
    if (_busy || !_onScreen) return;
    _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    setState(() {
      _busy = true;
      if (!silent) _error = null;
    });
    try {
      // التحديث (يدوي أو تلقائي) بيفضل بنفس عدد الصفوف المحمّلة: قبل كده كان بيرجّع الليستة
      // لأول ١٠٠ صف، فالحدث اللي الأدمن واقف عليه كان بيختفي من الشاشة لوحده بعد ٣٠ ثانية.
      final want = math.max(_pageSize, _feed?.items.length ?? 0);
      final f = await widget.api.notifications(limit: want, offset: 0);
      if (!mounted) return;
      setState(() {
        _feed = f;
        _error = null;
        _stale = false;
        _lastOk = DateTime.now();
      });
      // كشوفات المناديب بتتحدث للصفوف المفتوحة بس (مش مسح كامل): المسح كان بيخلي
      // زرار التعيين يرجع شغال بلحظة قبل ما الكشف الجديد يوصل.
      _refreshOpenCouriers();
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      // فشل تحديث مش معناه إن اللي على الشاشة صح — بنقول إنه قديم بدل ما يفضل شكله محدّث
      if (mounted) setState(() { _error = e.message; _stale = _feed != null; });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _stale = _feed != null; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// «حمّل المزيد»: بنطلب الصفحة اللي بعد اللي عندنا بالـoffset وبنضيفها تحت.
  /// العدّادات بتتحسب على اللي محمّل فعلًا بنفس شرط الفلتر، فمفيش رقمين لنفس الحبة.
  Future<void> _more() async {
    final feed = _feed;
    if (_busy || feed == null || feed.items.length >= feed.total || feed.items.length >= _feedMax) return;
    setState(() => _busy = true);
    try {
      final f = await widget.api.notifications(limit: _step, offset: feed.items.length);
      if (!mounted) return;
      final merged = <FeedItem>[...feed.items, ...f.items];
      setState(() {
        _feed = Feed(
          unread: f.unread,
          needs: merged.where((i) => i.needs != null).length,
          items: merged,
          counts: {for (final k in _countKeys) k: merged.where((i) => _matchesCount(i, k)).length},
          total: f.total,
          truncated: f.truncated,
        );
        _stale = false;
        _error = null;
        _lastOk = DateTime.now();
      });
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      if (mounted) setState(() { _error = e.message; _stale = true; });
    } catch (e) {
      if (mounted) setState(() { _error = '$e'; _stale = true; });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// بعد أي تحديث: نجدد كشف المناديب للصفوف المفتوحة بنفس عدد الصفوف المحمّلة.
  void _refreshOpenCouriers() {
    final open = (_feed?.items ?? const <FeedItem>[]).where((i) => _open.contains('${i.kind}${i.id}')).toList();
    if (open.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final i in open) {
        _prefetchCouriers(i, force: true);
      }
    });
  }

  /// مناديب الطلب: بنجيبهم مرة واحدة عند فتح الصف.
  void _prefetchCouriers(FeedItem i, {bool force = false}) {
    final fkey = '${i.kind}${i.id}';
    if (_courierFetching.contains(fkey)) return;
    if (i.canAssignCourier || i.canTransferCourier) {
      if (!force && _couriers.containsKey(i.id)) return;
      _courierFetching.add(fkey);
      widget.api.orderCouriers(i.id).then((list) {
        _courierFetching.remove(fkey);
        if (mounted) setState(() => _couriers[i.id] = list);
      }, onError: (_) {
        _courierFetching.remove(fkey);
      });
    } else if (i.canCartAssign) {
      if (!force && _cartCouriers.containsKey(i.id)) return;
      _courierFetching.add(fkey);
      widget.api.cartCouriers(orderId: i.id).then((list) {
        _courierFetching.remove(fkey);
        if (mounted) setState(() => _cartCouriers[i.id] = list);
      }, onError: (_) {
        _courierFetching.remove(fkey);
      });
    }
  }

  /// سبب قفل «تعيين مندوب» لما كل المناديب محجوبين.
  /// null = لسه بنجيبهم، '' = فيه حد متاح، غير كده = السبب اللي يتكتب في الصف.
  String? _noCourierReason(FeedItem i) {
    if (i.canCartAssign) {
      final list = _cartCouriers[i.id];
      if (list == null) return null;
      if (list.isEmpty) return 'مفيش مندوب متاح: مفيش مناديب معتمدين';
      final usable = list.where((c) {
        if (c.coversKnown && !c.coversOrder) return false;
        if (c.available != null && i.commission > 0 && c.available! < i.commission) return false;
        return true;
      });
      return usable.isEmpty ? 'مفيش مندوب متاح: كلهم محجوبين' : '';
    }
    final list = _couriers[i.id];
    if (list == null) return null;
    if (list.isEmpty) return 'مفيش مندوب متاح: مفيش مناديب معتمدين';
    final usable = list.where((c) => c.blocked == null && (!i.canTransferCourier || c.id != i.courierId));
    return usable.isEmpty ? 'مفيش مندوب متاح: كلهم محجوبين' : '';
  }

  bool _matchesKind(FeedItem i) {
    switch (_kind) {
      case 'rx':
        return i.kind == 'rx';
      case 'delivery':
        // shop_order = توصيل لعميل وطلب مندوب في نفس الوقت: بيدخل الفلترين
        return i.isDelivery || i.shopOrder;
      case 'cart':
        return i.isCart;
      case 'courier':
        return i.isCourierRequest;
      case 'product':
        return i.isProduct;
      case 'partial':
        return i.partial;
      case 'needs':
        return i.needs != null;
      default:
        return true;
    }
  }

  bool _matchesStatus(FeedItem i, String s) {
    if (s == 'all') return true;
    if (s == 'items') return i.isRx && i.rxKind == 'item';
    return i.status == s;
  }

  List<FeedItem> get _visible => (_feed?.items ?? const <FeedItem>[])
      .where(_matchesKind)
      .where((i) => _matchesStatus(i, _status))
      .toList();

  /// عدّاد الفلتر: من `counts` بتاع السيرفر (نفس شرط الفلتر)، ولو المفتاح مش موجود
  /// في الرد بيتحسب من الصفوف بدل ما يبان صفر غلط.
  int _count(String key) {
    final c = _feed?.counts;
    if (c != null && c.containsKey(key)) return c[key]!;
    return (_feed?.items ?? const <FeedItem>[]).where((i) => _matchesCount(i, key)).length;
  }

  static bool _matchesCount(FeedItem i, String key) {
    switch (key) {
      case 'all':
        return true;
      case 'partial':
        return i.partial;
      case 'needs':
        return i.needs != null;
      case 'delivery':
        return i.kind == 'delivery' || (i.kind == 'courier' && i.shopOrder);
      default:
        return i.kind == key;
    }
  }

  /// تاريخ/وقت بالعربي من غير أي اعتماد على بيانات لغة intl (اللي مش محمّلة في التطبيق).
  String _time(int at) {
    if (at == 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year}، $h:$m ${d.hour < 12 ? 'ص' : 'م'}';
  }

  /// صور الروشتة كـthumbnails في الكارت: الأدمن مش المفروض يفتح شاشة تانية عشان يشوف الروشتة.
  Widget _thumbs(FeedItem i) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: SizedBox(
          height: 66,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: i.imageIds.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, k) => GestureDetector(
              onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RxImageScreen(
                  api: widget.api,
                  images: i.imageIds,
                  title: i.title.isEmpty ? 'روشتة #${i.id}' : i.title,
                  initialIndex: k,
                ),
              )),
              child: AuthImage(api: widget.api, fileId: i.imageIds[k], width: 66, height: 66, radius: 8),
            ),
          ),
        ),
      );

  /// ساعة مقروءة (من غير intl — التطبيق مش محمّل بيانات لغة).
  static String _clock(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m ${d.hour < 12 ? 'ص' : 'م'}';
  }

  /// «مرة / مرتين / ٣ مرات» — من غير بيانات لغة.
  static String _times(int n) => n == 1 ? 'مرة واحدة' : (n == 2 ? 'مرتين' : '$n مرات');

  /// فيه أحداث أقدم من اللي محمّل — «محتاج تدخل» بيبقى أقل من الحقيقة.
  static bool _older(Feed feed) => feed.items.length < feed.total || feed.truncated;

  void _toast(String m) {
    if (!mounted) return;
    // عايم فوق شريط التنقل السفلي — قبل كده كان بيتغطى بيه والأدمن ما كانش بيشوف الرسالة
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(m),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 86),
    ));
  }

  Future<String?> _askText({required String title, required String hint}) async {
    final ctl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('تنفيذ')),
        ],
      ),
    );
    return v;
  }

  Future<void> _run(Future<void> Function() job, String okText) async {
    try {
      setState(() => _busy = true);
      await job();
      _toast(okText);
      await _load();
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      // 409 = الطلب اتغيّر تحت إيدينا (أدمن تاني أو مندوب): بنجدد فورًا،
      // والصف بيفضل مقفول (_working) لحد ما التحديث يرجع.
      if (e.status == 409) {
        _toast(e.message);
        await _load();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// رقم نسخة الطلب: من الفيد نفسه، ولو مش موجود (سيرفر قديم) بنجيبه من ليستة الطلبات.
  Future<int> _versionOf(FeedItem item) async {
    if (item.version > 0) return item.version;
    try {
      for (final x in await widget.api.orders()) {
        if (x.id == item.id) return x.version;
      }
    } catch (_) {}
    return 0;
  }

  /// تعيين مندوب لطلب دليفري (searching) أو تبديل المندوب (assigned/heading_pickup).
  /// التبديل بياخد رقم نسخة الطلب عشان يمنع تعارض أدمنين — نفس اللي بيبعته تطبيق الطلبات.
  Future<void> _assignCourier(FeedItem item, {required bool transfer}) async {
    setState(() => _working = item.id);
    try {
      final version = await _versionOf(item);
      if (version == 0) {
        _toast('حدّث الصفحة — مفيش رقم نسخة للطلب');
        return;
      }
      var couriers = _couriers[item.id] ?? await widget.api.orderCouriers(item.id);
      if (transfer) {
        // مندوب الطلب الحالي مش اختيار صالح — السيرفر بيرفضه 409
        couriers = couriers
            .where((c) => !(item.courierId > 0 ? c.id == item.courierId : c.name == item.courier))
            .toList();
      }
      if (!mounted) return;
      if (couriers.isEmpty) {
        _toast('مفيش مندوب تاني متاح للطلب #${item.id}');
        return;
      }
      final picked = await showModalBottomSheet<OrderCourier>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(12),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(transfer ? 'اختار المندوب الجديد للطلب #${item.id}' : 'اختار مندوب للطلب #${item.id}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              // سبب الحجب في عنوان السطر نفسه مش في سطر تحته: «رصيده صفر» و«مش بيغطي المنطقة»
              // كانوا بيتقروا كأنهم تفاصيل عادية والزرار شغال.
              ...couriers.map((c) => ListTile(
                    dense: true,
                    leading: Icon(c.blocked == null ? Icons.delivery_dining_outlined : Icons.block,
                        color: c.blocked == null ? null : const Color(0xFFB3261E)),
                    title: Text(
                      c.blockedText.isEmpty ? c.name : '${c.name} — ${c.blockedText}',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: c.blocked == null ? null : const Color(0xFFB3261E),
                      ),
                    ),
                    subtitle: Text([
                      if (c.region.isNotEmpty) c.region,
                      'الرصيد المتاح ${(c.availableBalance ?? 0).toStringAsFixed(0)} ج',
                    ].join(' · ')),
                    enabled: c.blocked == null,
                    onTap: c.blocked == null ? () => Navigator.pop(ctx, c) : null,
                  )),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      String? reason;
      if (transfer) {
        reason = await _askText(title: 'سبب تغيير المندوب للطلب #${item.id}', hint: 'السبب (هيوصل للمندوب القديم)');
        if (reason == null || reason.length < 3) {
          _toast('التبديل محتاج سبب مكتوب');
          return;
        }
      }
      await _run(
        () => widget.api.assignOrder(item.id, picked.id, expectedVersion: version, reason: reason),
        transfer ? 'الطلب #${item.id} اتحوّل لـ${picked.name}' : 'تم تعيين ${picked.name} على الطلب #${item.id}',
      );
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _working = 0);
    }
  }

  Future<void> _reassign(FeedItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إرجاع الطلب #${item.id} للبحث؟'),
        content: const Text('المندوب هيتشال والطلب يرجع لحلقة البحث من أول وجديد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرجاع للبحث')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.api.reassignOrder(item.id), 'الطلب #${item.id} رجع للبحث');
  }

  /// إلغاء: طلب السلة له جدول وأرقام مستقلة عن طلبات التوصيل، فكل نوع بياخد الـendpoint بتاعه.
  /// (خلط الاتنين كان بيلغي طلب توصيل تاني بنفس الرقم.)
  Future<void> _cancel(FeedItem item) async {
    final why = await _askText(
      title: 'إلغاء ${item.isCart ? 'طلب السلة' : 'الطلب'} #${item.id}',
      hint: 'سبب الإلغاء (هيوصل للعميل والمندوب)',
    );
    if (why == null || why.length < 3) {
      _toast('الإلغاء محتاج سبب مكتوب');
      return;
    }
    await _run(
      () => item.isCart ? widget.api.cartCancel(item.id, why) : widget.api.cancelOrder(item.id, why),
      'تم إلغاء الطلب #${item.id}',
    );
  }

  /// إكمال يدوي لطلب توصيل بانتظار تأكيد العميل.
  /// مش متاح على الطلب اللي عليه اعتراض: ده بيتحسم بـ«حسم الاعتراض» عشان يتسجل القرار والعمولة.
  Future<void> _completeManual(FeedItem item) async {
    final why = await _askText(title: 'إكمال يدوي للطلب #${item.id}', hint: 'سبب الإكمال اليدوي (هيتسجل في الأوديت)');
    if (why == null || why.length < 3) {
      _toast('الإكمال اليدوي محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.completeOrder(item.id, why), 'تم إكمال الطلب #${item.id}');
  }

  /// حسم اعتراض العميل: لصالح العميل (العمولة ترجع للمندوب) أو لصالح المندوب (العمولة تفضل).
  Future<void> _resolveDispute(FeedItem item) async {
    final outcome = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حسم اعتراض الطلب #${item.id}'),
        content: const Text('لصالح العميل = العمولة ترجع للمندوب. لصالح المندوب = العمولة تفضل مخصومة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'customer'), child: const Text('لصالح العميل')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'courier'), child: const Text('لصالح المندوب')),
        ],
      ),
    );
    if (outcome == null || !mounted) return;
    final why = await _askText(title: 'سبب القرار للطلب #${item.id}', hint: 'السبب (هيتسجل في الأوديت)');
    if (why == null || why.length < 3) {
      _toast('حسم الاعتراض محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.resolveDispute(item.id, outcome, why),
        'اتحسم اعتراض الطلب #${item.id} — ${outcome == 'customer' ? 'لصالح العميل' : 'لصالح المندوب'}');
  }

  /// تسليم من المحل: طلب سلة لسه بيتحث عن مندوب والمحل سلّمه بنفسه — إغلاق بدون عمولة.
  Future<void> _shopDelivery(FeedItem item) async {
    final why = await _askText(title: 'تسليم من المحل للطلب #${item.id}', hint: 'ملاحظة التسليم (المحل سلّم الطلب بنفسه)');
    if (why == null || why.length < 3) {
      _toast('تسليم المحل محتاج ملاحظة مكتوبة');
      return;
    }
    await _run(() => widget.api.cartShopDelivery(item.id, reason: why), 'تم تسجيل تسليم الطلب #${item.id} من المحل');
  }

  Future<void> _cartAssign(FeedItem item) async {
    setState(() => _working = item.id);
    try {
      final couriers = _cartCouriers[item.id] ?? await widget.api.cartCouriers(orderId: item.id);
      if (!mounted) return;
      final picked = await showModalBottomSheet<Courier>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(12),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('اختار مندوب لطلب السلة #${item.id}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              ...couriers.map((c) {
                // نفس منطق شيت طلب التوصيل: الممنوع بيبان وسببه ومش بيتداس عليه.
                // (١) منطقة مش مغطاة (٢) رصيده المتاح أقل من عمولة الطلب
                var blocked = '';
                if (c.coversKnown && !c.coversOrder) {
                  blocked = 'مش بيغطي منطقة الطلب';
                } else if (c.available != null && item.commission > 0 && c.available! < item.commission) {
                  blocked = 'رصيده ${money(c.available)} أقل من عمولة الطلب ${money(item.commission)}';
                }
                return ListTile(
                  dense: true,
                  leading: Icon(blocked.isEmpty ? Icons.shopping_basket_outlined : Icons.block,
                      color: blocked.isEmpty ? null : const Color(0xFFB3261E)),
                  title: Text(
                    blocked.isEmpty ? c.name : '${c.name} — $blocked',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: blocked.isEmpty ? null : const Color(0xFFB3261E),
                    ),
                  ),
                  subtitle: Text([
                    if (c.region.isNotEmpty) c.region,
                    if (c.available != null) 'الرصيد المتاح ${money(c.available)}',
                  ].join(' · ')),
                  enabled: blocked.isEmpty,
                  onTap: blocked.isEmpty ? () => Navigator.pop(ctx, c) : null,
                );
              }),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      await _run(() => widget.api.cartAssign(item.id, picked.id), 'تم تعيين ${picked.name} على طلب السلة #${item.id}');
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _working = 0);
    }
  }

  Future<void> _cartComplete(FeedItem item) async {
    final why = await _askText(title: 'إكمال يدوي للطلب #${item.id}', hint: 'سبب الإغلاق كـ«تم التسليم يدوي»');
    if (why == null || why.length < 3) {
      _toast('الإكمال اليدوي محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.cartComplete(item.id, why), 'تم إكمال الطلب #${item.id}');
  }

  @override
  Widget build(BuildContext context) {
    final items = _visible;
    final feed = _feed;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مركز العمليات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    // «محتاج تدخل» هنا نفس رقم حبته بالظبط (نفس الليستة ونفس الشرط).
                    // وقت التحميل بنكتب «—» مش أصفار: «إجمالي 0» كذب وبيوهم إن مفيش حاجة.
                    Text(
                      feed == null
                          ? '—'
                          : 'معروض ${feed.items.length} من أصل ${feed.total} · محتاج تدخل ${_count('needs')}${_older(feed) ? '+' : ''}',
                      style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                    ),
                    if (feed != null && feed.items.length < feed.total)
                      Text(
                        feed.items.length >= _feedMax
                            ? 'العدّادات للـ${feed.items.length} المحمّلين بس — فيه ${feed.total - feed.items.length} أحداث أقدم، والحد الأقصى $_feedMax صف'
                            : 'العدّادات للـ${feed.items.length} المحمّلين بس — فيه ${feed.total - feed.items.length} أحداث أقدم لسه ما اتلحقتش («حمّل المزيد»)',
                        style: const TextStyle(fontSize: 11, color: Color(0xFFB26A00)),
                      ),
                    if (feed?.truncated == true)
                      const Text(
                        'فيه أحداث أقدم من آخر 200 لكل نوع — الأرقام على اللي في الصفحة بس',
                        style: TextStyle(fontSize: 11, color: Color(0xFFB26A00)),
                      ),
                  ],
                ),
              ),
              IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
            ],
          ),
        ),
        // الفلاتر كلها في Wrap: بتلفّ على سطرين بدل التمرير الأفقي اللي بيقطع الكلام.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _kindFilters.map((f) {
              final sel = _kind == f[0];
              return _Pill(
                label: feed == null ? '${f[1]} (—)' : '${f[1]} (${_count(f[0])})',
                selected: sel,
                onTap: () => setState(() {
                  _kind = f[0];
                  _status = 'all';
                }),
              );
            }).toList(),
          ),
        ),
        if (_shownStatuses.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _shownStatuses.map((s) {
                final sel = _status == s;
                // نفس تسمية الكارت بالظبط: «جديد» في فلتر المنتجات كان اسم تاني لنفس الحالة
                final label = s == 'all'
                    ? 'كل الحالات'
                    : s == 'items'
                        ? kRxKindAr['item']!
                        : (_kind == 'product' && s == 'new') ? 'مستني قبول الصيدلية' : statusLabel(s);
                final n = (_feed?.items ?? const <FeedItem>[]).where(_matchesKind).where((i) => _matchesStatus(i, s)).length;
                return _Pill(
                  label: '$label ($n)',
                  selected: sel,
                  onTap: () => setState(() => _status = s),
                );
              }).toList(),
            ),
          ),
        // بانر «البيانات قديمة» ثابت تحت الهيدر مش آخر عنصر في الليستة: قبل كده الأدمن
        // كان لازم ينزل لآخر الصفحة عشان يشوفه، والشاشة كانت بتتقري كأنها محدّثة.
        if (feed != null && _stale) Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
          child: _staleBanner(),
        ),
        Expanded(child: _body(items)),
      ],
    );
  }

  Widget _body(List<FeedItem> items) {
    if (_busy && _feed == null) return const Center(child: CircularProgressIndicator());
    if (_error != null && _feed == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ]),
      );
    }
    final feed = _feed;
    // السيرفر بيقصّ أي صفحة عند ٦٠٠ صف، فالسقف ده ثابت من الأول: «حمّل المزيد» بيقف عنده
    // بدل ما التحديث التلقائي يرجع صفوف أقل من اللي الأدمن حمّلها من غير ما يدري.
    final atMax = feed != null && feed.items.length >= _feedMax && feed.items.length < feed.total;
    final canMore = feed != null && feed.items.length < feed.total && !atMax;
    final extra = (canMore ? 1 : 0) + (atMax ? 1 : 0);
    if (items.isEmpty && extra == 0) return const Center(child: Text('مفيش أحداث في الفلتر ده'));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
        itemCount: items.length + extra,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          if (idx < items.length) return _card(items[idx]);
          if (!canMore) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text(
                  'الحد الأقصى $_feedMax صف — الأقدم من كده مش بيتحمّل في الشاشة',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFB26A00), fontWeight: FontWeight.w600),
                ),
              ),
            );
          }
          return Center(
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _more,
              icon: const Icon(Icons.expand_more, size: 18),
              label: Text('حمّل المزيد (${feed.items.length} من ${feed.total})'),
            ),
          );
        },
      ),
    );
  }

  /// التحديث فشل واللي على الشاشة من تحديث قديم — لازم يبان، مش توست بيطير.
  Widget _staleBanner() => Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4E5),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFE0A458)),
        ),
        child: Row(children: [
          const Icon(Icons.cloud_off, size: 16, color: Color(0xFF8A5A00)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('بيانات قديمة — التحديث فشل',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF8A5A00), fontWeight: FontWeight.w800)),
                if ((_error ?? '').isNotEmpty)
                  Text(_error!, style: const TextStyle(fontSize: 11, color: Color(0xFF8A5A00))),
                Text(
                  _lastOk == null ? 'مفيش تحديث ناجح لسه' : 'آخر تحديث ناجح الساعة ${_clock(_lastOk!)}',
                  style: const TextStyle(fontSize: 11, color: Color(0xFF8A5A00)),
                ),
              ],
            ),
          ),
          TextButton(onPressed: _busy ? null : _load, child: const Text('جرّب تاني')),
        ]),
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: RichText(
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          text: TextSpan(
            style: DefaultTextStyle.of(context).style.copyWith(fontSize: 13),
            children: [
              TextSpan(text: '$label: ', style: const TextStyle(color: Colors.black54)),
              TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );

  /// سطر بيختفي لو قيمته فاضية: «المحل: —» مش معلومة، وبتوهم إن فيه محل.
  Widget _rowIf(String label, String value) =>
      value.trim().isEmpty || value.trim() == '—' ? const SizedBox.shrink() : _row(label, value);

  /// اسم الجهة في الكارت: طلب السلة محطات (مش محل واحد)، وطلب المنتجات صيدلية.
  static String _partyLabel(FeedItem i) {
    if (i.isCart) return 'المحطات';
    if (i.isProduct) return 'الصيدلية';
    if (i.isCourierRequest) return 'الطلب من';
    return 'المحل';
  }

  /// الأجرة: «لسه ما اتحددتش» غير «بلا أجرة داخل التطبيق» (طلب مندوب من مؤسسة بأجرة صفر معتمدة).
  static String _fareLabel(FeedItem i) {
    if (i.fare != null) return money(i.fare);
    if (i.noFeeInApp) return 'بلا أجرة داخل التطبيق';
    return 'لسه ما اتحددتش';
  }

  Widget _card(FeedItem i) {
    final key = '${i.kind}${i.id}';
    final open = _open.contains(key);
    final busy = _working == i.id;
    final noCourier = _noCourierReason(i);
    if (open && noCourier == null) {
      // الصف مفتوح ومحتاج مناديب: بنجيبهم بعد ما يترسم عشان ما نعملش setState وقت البناء
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _prefetchCouriers(i);
      });
    }
    final kindColor = i.isRx
        ? const Color(0xFF1B7F3B)
        : i.isCourierRequest
            ? const Color(0xFF8A5A00)
            : i.isCart
                ? const Color(0xFF0B5FA5)
                : i.isProduct
                    ? const Color(0xFF6A1B9A)
                    : const Color(0xFF1B3A6B);
    final kindText = i.isRx && i.rxKind == 'item'
        ? kRxKindAr['item']!
        : (i.isCourierRequest && i.originLabel.isNotEmpty) ? i.originLabel : (kKindAr[i.kind] ?? i.kind);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: open ? const Color(0xFF9DB8E0) : Colors.transparent, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              setState(() => open ? _open.remove(key) : _open.add(key));
              // إعادة فتح الصف بتيجي بالكشف من جديد: المندوب ممكن يكون اتحجز في الوقت
              // اللي الصف كان مقفول فيه، والكاش القديم كان بيوري شيت تعيين بمندوب محجوب.
              if (!open) _prefetchCouriers(i, force: true);
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              // صف مرن: النوع ممكن يطول (اسم نوع طلب مندوب) والوقت ثابت — من غير Flexible
              // أي نوع طويل كان بيطلع بره الكارت بدل ما يتقصّ بـ«...»
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(color: kindColor.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                            child: Text(
                              kindText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kindColor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text('#${i.id}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(_time(i.at), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 20),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (i.isRx) ...[
                  _rowIf('العميل', i.customer),
                  _rowIf('تليفون العميل', i.phone),
                  _rowIf('صيدليات', i.party),
                  _rowIf('المنطقة', i.region),
                  // ملاحظة العميل كانت في شاشة الروشتات بس
                  if (i.note.isNotEmpty) _row('ملاحظة العميل', i.note),
                  // بحث النواقص مربوط بأصله: كان بيبان روشتة مستقلة بلا أي علاقة
                  if (i.parentRx > 0) _row('بحث نواقص على الروشتة', '#${i.parentRx}'),
                  if (i.searches.isNotEmpty) _row('أبحاث النواقص', i.searches.map((x) => '#$x').join('، ')),
                  if (i.imageIds.isNotEmpty) _thumbs(i),
                  _row('الحالة', statusLabel(i.status)),
                  if (kSearchAr[i.searchState] != null) _row('البحث', kSearchAr[i.searchState]!),
                ] else ...[
                  _rowIf(i.isCourierRequest ? 'صاحب الطلب' : 'العميل', i.customer),
                  _rowIf(i.isCourierRequest ? 'تليفون صاحب الطلب' : 'تليفون العميل', i.phone),
                  // طلب سلة بلا محطات: السطر كان بيقول «المحل: —» بس ما كانش يقول إن الطلب نفسه مفيهوش محطات
                  if (i.isCart && i.stops.isEmpty)
                    const Text('مفيش محطات في الطلب — طلب سلة من غير أي محل أو صيدلية',
                        style: TextStyle(fontSize: 12.5, color: Color(0xFF9C2520), fontWeight: FontWeight.w600))
                  else
                    _rowIf(_partyLabel(i), i.originName.isNotEmpty ? i.originName : i.party),
                  _row('الحالة', i.pre ? 'مستني قبول الصيدلية' : statusLabel(i.status)),
                  if (!i.isProduct && i.accepted) _row('المندوب', i.courier.isEmpty ? 'اتعيّن' : i.courier),
                  if (!i.isProduct && !i.accepted && !i.isCart) _row('المندوب', 'لسه محدش اتعيّن'),
                  if (i.isCart || i.isProduct) _row('قيمة الطلب', money(i.amount)),
                  if (!i.isProduct) _rowIf('الأجرة', _fareLabel(i)),
                  if (i.isCourierRequest && i.pdPrice != null && i.pdPrice! >= 0) _row('السعر المعروض', money(i.pdPrice)),
                  // تليفون الصيدلية: طلب المنتجات مالوش أي إجراء، فوسيلة التواصل هي اللي تخلي «محتاج تدخل» ليها معنى
                  if (i.isProduct) _rowIf('تليفون الصيدلية', i.partyPhone),
                  if (i.reassigns > 0) _row('رجوع للبحث', 'رجع للبحث ${_times(i.reassigns)}'),
                  if (i.disputeReason.isNotEmpty) _row('سبب الاعتراض', i.disputeReason),
                ],
                if (i.pre)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('مستني قبول الصيدلية — مفيش مندوب ولا أزرار تدخل لسه',
                        style: TextStyle(fontSize: 12, color: Color(0xFF6A1B9A), fontWeight: FontWeight.w600)),
                  ),
                if (i.needs != null)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: Color(0xFF9C2520)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(i.needs!, style: const TextStyle(color: Color(0xFF9C2520), fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
                if (i.isCart && i.stopsDeclined)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(10)),
                    child: const Row(
                      children: [
                        Icon(Icons.block, size: 16, color: Color(0xFF9C2520)),
                        SizedBox(width: 6),
                        Expanded(
                          child: Text('كل المحطات اعتذرت — مفيش حد يقدر ينفّذ',
                              style: TextStyle(color: Color(0xFF9C2520), fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
                if (i.isRx && i.pharmacies.isNotEmpty) ...[
                  const Divider(height: 14),
                  ...i.pharmacies.map((p) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child: Text(p.pharmacy, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: p.state.startsWith('رد') ? const Color(0xFFE4F6EA) : const Color(0xFFFCECEA),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(p.state, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                            ]),
                            if (p.region.isNotEmpty || p.shape.isNotEmpty || p.at > 0)
                              Text(
                                [
                                  if (p.region.isNotEmpty) 'المنطقة: ${p.region}',
                                  if (p.shape.isNotEmpty) '${kShapeAr[p.shape] ?? p.shape} — ${p.available}/${p.total} صنف',
                                  if (p.price != null) money(p.price),
                                  if (p.review.isNotEmpty) kReviewAr[p.review] ?? p.review,
                                  if (p.pool.isNotEmpty) 'الحجز: ${poolLabel(p.pool)}',
                                  // حجز وقته فات مش «محجوزة لحد وقت قديم» — بنقول إن المهلة انتهت
                                  if (p.reservedUntil > 0)
                                    (p.reservedUntil * 1000 <= DateTime.now().millisecondsSinceEpoch
                                        ? 'انتهت المهلة'
                                        : 'محجوزة لحد ${_time(p.reservedUntil)}'),
                                  if (p.sentAt > 0) 'اتبعتت ${_time(p.sentAt)}',
                                  if (p.at > 0) 'آخر حدث ${_time(p.at)}',
                                ].join(' · '),
                                style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                              ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),
          if (open) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i.isRx) ...[
                    _row('اتبعتت لـ', '${i.sent} صيدلية'),
                    _row('ردّت', '${i.replied}'),
                    _row('رد جزئي', '${i.partialCount}'),
                    _row('رفض', '${i.refused}'),
                    // الرد اللي الإدارة رفضته بيتحسب في «ردّت» بس مش بيدخل فلتر «ردود جزئية» — السطر ده بيفسّر الفرق
                    if (i.rejectedReplies > 0) _row('ردود مرفوضة', '${i.rejectedReplies}'),
                    _row('سكتت', '${i.silent}'),
                    _row('اطّلعت بلا رد', '${i.seenNoReply}'),
                    _row('انتهت مهلتها', '${i.expired}'),
                    if (i.flag.isNotEmpty) _row('تنبيه المرفق', i.flag),
                  ] else ...[
                    if (i.originLabel.isNotEmpty) _row('نوع الطلب', i.originLabel),
                    if (i.originName.isNotEmpty) _row(_partyLabel(i), i.originName)
                    else if (i.pickup.isNotEmpty) _row(_partyLabel(i), i.pickup)
                    else if (i.party.isNotEmpty) _row(_partyLabel(i), i.party),
                    if (i.acceptedAt > 0) _row('وقت التعيين', _time(i.acceptedAt)),
                    // draft/proposed/approved بس: «none» بيتقال فوق في سطر «الأجرة» فما يتكررش
                    if (i.fareStatus == 'draft' || i.fareStatus == 'proposed' || i.fareStatus == 'approved')
                      _row('حالة الأجرة', kFareAr[i.fareStatus] ?? i.fareStatus),
                    if (i.offerFee != null) _row('عرض العميل', money(i.offerFee)),
                    if (i.dropoff.isNotEmpty) _row('عنوان التسليم', i.dropoff),
                    if (i.details.isNotEmpty) _row('تفاصيل الطلب', i.details),
                    if (i.pdNote.isNotEmpty) _row('ملاحظة صاحب الطلب', i.pdNote),
                    if (i.region.isNotEmpty) _row('المنطقة', i.region),
                    if (i.stops.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      const Text('محطات الطلب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ...i.stops.map((s) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.shop, style: const TextStyle(fontSize: 12.5)),
                                    // عمر المحطة: «مستنية رد المحل» من ٩٠ دقيقة غير «من دقيقتين»
                                    if (s.minutes > 0)
                                      Text('من ${s.minutes} دقيقة', style: const TextStyle(fontSize: 10.5, color: Colors.black45)),
                                  ],
                                ),
                              ),
                              Text(kStopAr[s.state] ?? s.state, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              if (s.total != null) ...[const SizedBox(width: 8), Text(money(s.total), style: const TextStyle(fontSize: 12))],
                            ]),
                          )),
                    ],
                  ],
                  if (i.farePending)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('فيه قاومة أجرة معلقة — التعيين والتبديل مقفولين لحد ما تتقفل',
                          style: TextStyle(fontSize: 12, color: Color(0xFFB26A00), fontWeight: FontWeight.w600)),
                    ),
                  if (widget.canAct && !i.isProduct) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (i.canCompleteManual)
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _completeManual(i),
                            icon: const Icon(Icons.task_alt, size: 18),
                            label: const Text('إكمال يدوي'),
                          ),
                        if (i.canResolveDispute)
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _resolveDispute(i),
                            icon: const Icon(Icons.gavel, size: 18),
                            label: const Text('حسم الاعتراض'),
                          ),
                        if (i.canShopDelivery)
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _shopDelivery(i),
                            icon: const Icon(Icons.storefront_outlined, size: 18),
                            label: const Text('تسليم من المحل'),
                          ),
                        if (i.canAssignCourier && (noCourier ?? '') == '')
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _assignCourier(i, transfer: false),
                            icon: const Icon(Icons.person_add_alt_1, size: 18),
                            label: const Text('تعيين مندوب'),
                          ),
                        if (i.canTransferCourier && (noCourier ?? '') == '')
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _assignCourier(i, transfer: true),
                            icon: const Icon(Icons.swap_horiz, size: 18),
                            label: const Text('تبديل المندوب'),
                          ),
                        if (i.canReassignCourier)
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _reassign(i),
                            icon: const Icon(Icons.restart_alt, size: 18),
                            label: const Text('إرجاع للبحث'),
                          ),
                        if (i.canCartAssign && (noCourier ?? '') == '')
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _cartAssign(i),
                            icon: const Icon(Icons.person_add_alt_1, size: 18),
                            label: const Text('تعيين مندوب'),
                          ),
                        if (i.canCartComplete)
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _cartComplete(i),
                            icon: const Icon(Icons.done_all, size: 18),
                            label: const Text('إكمال يدوي'),
                          ),
                        if (i.canCancel)
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _cancel(i),
                            style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB3261E)),
                            icon: const Icon(Icons.cancel_outlined, size: 18),
                            label: const Text('إلغاء'),
                          ),
                        if (i.status == 'completed' || i.status == 'cancelled')
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Text('الطلب مقفول — للقراءة بس', style: TextStyle(fontSize: 12, color: Colors.black54)),
                          ),
                      ],
                    ),
                    // السبب في الصف نفسه بدل شيت فاضي: «كلهم محجوبين» مش زرار شغال بيرجع 409
                    if ((noCourier ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(children: [
                          const Icon(Icons.block, size: 15, color: Color(0xFF9C2520)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(noCourier!,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF9C2520), fontWeight: FontWeight.w700)),
                          ),
                        ]),
                      ),
                  ] else if (!i.isProduct)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('دورك للقراءة بس — أزرار التدخل للإدارة', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    ),
                  if (i.isRx && widget.onOpenRx != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: widget.onOpenRx,
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('افتح تاب الروشتات للإجراءات'),
                      ),
                    ),
                  if (i.status == 'disputed' && widget.onOpenOrder != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: widget.onOpenOrder,
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: const Text('سبب الاعتراض في تفاصيل الطلب'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// فلتر على شكل «حبة» مرسومة بإيدينا بدل Chip: بنتحكم في الحشو والارتفاع،
/// فمفيش أي حالة بيحصل فيها قص لنص عربي (ده اللي كان بيحصل مع Chip في المتصفح).
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Material(
      color: selected ? kNavy : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: selected ? kNavy : const Color(0xFFB9C6DB), width: 1.1),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check, size: 15, color: Colors.white),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : kNavyDeep,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
