import '../square_image.dart';
import 'rx_pharmacy.dart';
import 'region.dart';
import 'delivery_dashboard_live.dart';
import 'cart_panels.dart';
import 'courier_request_widgets.dart';
import 'dart:convert';

import '../ui.dart';
import 'pharmacy_products_live.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../live.dart';
import '../safe_async.dart';
import '../page.dart';
import '../theme.dart';


/// منتقي صورة الصيدلية (لوجو/غلاف). الاختبارات بتستبدله.
Future<XFile?> Function() pickIdentityImage =
    () => ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);

/// لوحة الصيدلية — شاشة صاحب الصيدلية (تجريبي بالكامل).
/// تصميم على خريطة الـ endpoints الحقيقية (للتصميم بس — مفيش أي نداء شبكة):
/// POST /api/provider/stock | GET inquiries +
/// POST inquiries/<id>/respond | GET prescriptions +
/// POST prescriptions/<id>/respond | GET deliveries |
/// delivery_enabled (الأدمن بيفتحه؛ ولو مقفول بتظهر حالة
/// «التوصيل مقفول لمحلك»).
/// مفيش نجوم خالص في اللوحة دي (ممنوعة لمحل أو دواء أو مستخدم).
/// مفيش كيلومترات.
/// عنوان قسم الروشتات في لوحة الصيدلية: «بانتظار عرض سعر» طول ما فيه روشتة
/// لسه مالهاش رد من الصيدلية، و«اتقدم لها عرض سعر» لما كل المعروض اترد عليه.
String rxSectionTitle(List rxs) =>
    rxs.every((r) => (r as Map)['my_status'] != null)
        ? 'روشتات اتقدم لها عرض سعر'
        : 'روشتات بانتظار عرض سعر';

/// طلب «طلبات التوصيل» في اللوحة: مفتاح التفعيل + القايمة، بنوع واحد صريح
/// عشان القيمة البديلة تبقى من نفس النوع.
typedef PdRequest = ({bool enabled, List items});

Future<PdRequest> pdRequest(api.LaqinoApi c) async {
  final m = await c.providerDeliveryRequests();
  return (enabled: m['enabled'] == true, items: (m['items'] as List?) ?? const []);
}

class PharmacyDashboardScreen extends StatefulWidget {
  /// التاب اللي اللوحة بتتفتح عليه (3 = توصيلات، 4 = سوق الصيدليات).
  final int initialTab;
  /// دليفري معيّن نفتح عليه لوحة الدليفري (إشعار delivery_order).
  final int? focusDeliveryId;
  /// روشتة معيّنة نفتح عليها تاب «روشتات» (2) — إشعار/بوش الصيدلية على روشتة.
  final int? focusRxId;
  const PharmacyDashboardScreen(
      {super.key, this.initialTab = 0, this.focusDeliveryId, this.focusRxId});

  @override
  State<PharmacyDashboardScreen> createState() =>
      _PharmacyDashboardScreenState();
}

typedef _StockItem = ({String name, String unit, int count});
typedef _Inquiry = ({String name, String question, String time});
typedef _Rx = ({String id, String area, List<String> meds});
typedef _Delivery = ({String id, String area, OrderStatus status, int fee});

class _PharmacyDashboardScreenState extends State<PharmacyDashboardScreen> {
  bool _loading = true;
  bool _loadError = false;
  bool _firstLoad = true;
  bool _deliveryOpen = true;
  int _tab = 0; // 0 = مخزون، 1 = استفسارات، 2 = روشتات، 3 = توصيلات، 4 = سوق الصيدليات

  // ---- وضع الربط الحي (a8 phase 2) ----
  bool _liveMode = false;
  bool _actionBusy = false;
  String? _liveNote;
  List<dynamic> _liveInquiries = [];
  List<dynamic> _liveRxs = [];
  // فشل تحميل الروشتات (شبكة/5xx): ممنوع يتحول لليستة فاضية — الليستة القديمة
  // تفضل زي ما هي، والشاشة تقول إن التحديث فشل مع إعادة محاولة.
  bool _liveRxsFailed = false;
  // روشتة الإشعار لو مش في القايمة المحمّلة (اتقفلت/اتخفت/خلصت عند الصيدلية).
  Map? _focusRx;
  bool _focusFailed = false;
  bool _focusTried = false;
  List<dynamic> _liveDeliveries = [];
  List<dynamic> _liveRequests = [];
  bool _pdEnabled = false; // main: الزر يظهر فقط لو المفتاح العام ومفتاح الصيدلية مفعّلان معًا
  // صورة الصيدلية (لوجو/غلاف) من GET /api/provider/identity.
  int? _providerId, _logoFid, _coverFid;
  bool _idBusy = false;
  // فتح/قفل الصيدلية (POST /api/provider/open). null = الحالة لسه ما اتقرتش،
  // فبنقولها بصراحة بدل ما ندّعي إنها مقفولة.
  bool? _isOpen;
  bool _openBusy = false;
  // مخزون الصيدلية من GET /api/provider/stock (إضافة جديدة).
  final List<Map<String, dynamic>> _liveStock = [];
  final Set<int> _reservedRx = {};
  final _stockNameController = TextEditingController();
  final _stockPriceController = TextEditingController();
  String _replyStatus = 'available';
  final _replyPriceController = TextEditingController();

  List<_StockItem> _stock = [];
  List<_Inquiry> _inquiries = [];
  List<_Rx> _rxs = [];
  List<_Delivery> _deliveries = [];
  final _pdQ = TextEditingController();
  Map? _pdFound; // نتيجة GET /provider/delivery-search
  bool _pdFoundByPhone = true;

  int? _replyingIndex;
  final _replyController = TextEditingController();
  final Map<int, String> _replies = {};

  String? _offeringRxId;
  final _offerController = TextEditingController();
  final Map<String, int> _offers = {};

  // ---- سوق الصيدليات (الرواكد): بيع بخصم بين الصيدليات المعتمدة فقط ----
  bool _xLoaded = false;
  /// مفيش منطقة للعميل: سوق التبادل بيتفلتر بالمنطقة، فبنعرض حالة اختيار.
  bool _xNeedRegion = false;
  List<dynamic> _xBoard = [];
  List<dynamic> _xMine = [];
  List<dynamic> _xRes = [];
  final _xqController = TextEditingController();
  final _xtController = TextEditingController();
  final _xdController = TextEditingController();
  final _xqtyController = TextEditingController();
  final _xoController = TextEditingController();
  final _xpController = TextEditingController();
  DateTime? _xExpiry;
  final List<int> _xImageIds = [];
  bool _xUploading = false;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 4);
    _load();
    // إشعار دليفري لصيدلية معيّنة: بنفتح لوحة الدليفري على نفس الطلب فورًا،
    // مش نسيب المستخدم يدوّر عليه في التاب.
    if (widget.focusDeliveryId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DeliveryDashboardPage(
                base: '/provider',
                focusOrderId: widget.focusDeliveryId)));
      });
    }
  }

  @override
  void dispose() {
    _replyController.dispose();
    _offerController.dispose();
    _stockNameController.dispose();
    _stockPriceController.dispose();
    _replyPriceController.dispose();
    super.dispose();
  }

  /// تحميل اللوحة: حي لو المستخدم مسجل دخول، وإلا حالة فاضية صريحة.
  void _load() {
    if (!live.active) {
      _loadDemo();
      return;
    }
    setState(() {
      _loading = true;
      _loadError = false;
    });
    final c = live.client;
    // كل عنصر في الـwait ليه قيمة بديلة من نفس النوع عبر orFallback: الـcatchError
    // كان بيرمي ArgumentError من الـhandler نفسه لما النوع يختلف، فكان أي فشل
    // واحد بيحوّل اللوحة كلها لشاشة خطأ. النداءات الثلاثة الأساسية مالهاش بديل:
    // فشلها معناه إن مفيش لوحة أصلًا، وبيتعامل معاه تحت بالتفصيل.
    Future.wait<dynamic>([
      c.providerInquiries(),
      c.providerPrescriptions(),
      c.providerDeliveries(),
      orFallback(c.providerStockList(), <dynamic>[]),
      orFallback(pdRequest(c), (enabled: false, items: <dynamic>[])),
      // فشل قراءة الهوية مايوقفش اللوحة؛ البلوك بيظهر من غير صور.
      orFallback(c.providerIdentityInfo(), <dynamic, dynamic>{}),
    ]).then((r) {
      if (!mounted) return;
      setState(() {
        _setStockFromServer(r[3]);
        _liveMode = true;
        // قرار الـ user: الصيدلية اللي ردّت على استفسار مش بتشوفه تاني.
        _liveInquiries =
            r[0].where((q) => (q as Map)['my_status'] == null).toList();
        _liveRxs = r[1];
        _liveRxsFailed = false;
        _liveDeliveries = r[2];
        _pdEnabled = (r[4] as PdRequest).enabled;
        _liveRequests = (r[4] as PdRequest).items;
        _identityFrom(r[5] as Map);
        _loading = false;
        _firstLoad = false;
      });
      _readOpenState();
      if (widget.focusRxId != null) _loadFocus();
    }).catchError((e) {
      if (!mounted) return;
      // 401 = الجلسة اتلغت، مش «الحساب مش صيدلية معتمدة». الخروج نفسه بيتعمل من
      // استقبال 401 العام في live؛ هنا بنسيب اللوحة على حالة خطأ صريحة بسبب
      // مفهوم بدل رسالة مضللة عن التسجيل.
      if (e is api.ApiError && e.status == 401) {
        // جلسة منتهية: نفس مسار «مش صيدلية» في العرض (ملاحظة صريحة)، بس بالسبب
        // الحقيقي. الخروج والرجوع لشاشة الدخول بيتعملوا من استقبال 401 العام.
        setState(() {
          _liveMode = false;
          _liveNote = 'انتهت الجلسة، سجّل الدخول تاني.';
          _loading = false;
          _firstLoad = false;
        });
        _restoreDemoLists(silent: true);
        return;
      }
      if (e is api.ApiError && (e.status == 403 || e.status == 404)) {
        // مش صيدلية معتمدة → عرض تجريبي بملاحظة صادقة.
        setState(() {
          _liveMode = false;
          _liveNote =
              'الحساب ده مش مسجل كصيدلية معتمدة — مفيش بيانات للعرض.';
          _loading = false;
          _firstLoad = false;
        });
        _restoreDemoLists(silent: true);
        return;
      }
      setState(() {
        _loading = false;
        _loadError = true;
      });
    });
  }

  void _setStockFromServer(List<dynamic> rows) {
    if (rows.isEmpty && _liveStock.isNotEmpty) return; // endpoint failed: keep what we have
    _liveStock
      ..clear()
      ..addAll([
        for (final r in rows.cast<Map>())
          {
            'medicine_name': r['medicine_name'],
            'price': r['price'],
            'available': r['available'] == 1 || r['available'] == true,
          }
      ]);
  }

  Future<void> _refreshLive() async {
    if (!_liveMode) return;
    final c = live.client;
    // نفس قاعدة _load: بدائل من نفس النوع، ففشل نداء واحد مايوقفش التحديث كله
    // (قبل كده كان بيوقع في catch (_) {} ومافيش تحديث خالص). الجلسة المنتهية
    // (401) بتتعامل من استقبال 401 العام في live.
    // الروشتات بتتعامل لوحدها: فشلها مش «صفر روشتات»، والليستة القديمة بتتحفظ.
    var rxsFailed = false;
    Future<List<dynamic>> rxCall() async {
      try {
        return (await c.providerPrescriptions()).cast<dynamic>();
      } catch (_) {
        rxsFailed = true;
        return <dynamic>[];
      }
    }
    final r = await Future.wait<dynamic>([
      orFallback(c.providerInquiries(), <dynamic>[]),
      rxCall(),
      orFallback(c.providerDeliveries(), <dynamic>[]),
      orFallback(c.providerStockList(), <dynamic>[]),
      orFallback(pdRequest(c), (enabled: false, items: <dynamic>[])),
    ]);
    if (!mounted) return;
    setState(() {
      _setStockFromServer(r[3]);
      _liveInquiries =
          r[0].where((q) => (q as Map)['my_status'] == null).toList();
      _liveRxsFailed = rxsFailed;
      if (!rxsFailed) _liveRxs = r[1];  // فشل التحديث ما يمسحش الليستة اللي على الشاشة
      _liveDeliveries = r[2];
      _pdEnabled = (r[4] as PdRequest).enabled;
      _liveRequests = (r[4] as PdRequest).items;
    });
    if (widget.focusRxId != null) {
      _focusTried = false;
      await _loadFocus();
    }
  }

  /// الإشعار ممكن يشاور على روشتة مش في القايمة المحمّلة (اتقفلت، اتخفت عند
  /// الصيدلية، أو خلصت). بنجيبها لوحدها عشان focusRxId يبان فعلًا، ولو مالهاش
  /// صلاحية بنقول السبب صراحة بدل ما الشاشة تفضل فاضية.
  Future<void> _loadFocus() async {
    final id = widget.focusRxId;
    if (id == null || !_liveMode || _focusTried) return;
    final inList =
        _liveRxs.any((r) => r is Map && ((r['id'] as num?)?.toInt() ?? 0) == id);
    _focusTried = true;
    if (inList) return;
    try {
      final q = await live.client.providerRxQuote(id);
      if (!mounted) return;
      final resp = q['response'] as Map?;
      setState(() {
        _focusFailed = false;
        _focusRx = {
          'id': id,
          'requested_items': q['requested_items'] ?? const [],
          'images': q['images'] ?? const [],
          'my_status': resp?['status'],
          'my_price': resp?['price'],
          'offer_state': null,
          'claim_expires_at': null,
        };
      });
    } catch (_) {
      if (mounted) setState(() => _focusFailed = true);
    }
  }

  Future<void> _runLive(Future<void> Function() fn) async {
    if (_actionBusy) return;
    setState(() => _actionBusy = true);
    try {
      await fn();
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في الاتصال — حاول تاني');
    } finally {
      if (mounted) setState(() => _actionBusy = false);
    }
  }

  String _ago(dynamic createdAt) {
    final ts = (createdAt as num?)?.toInt() ?? 0;
    if (ts <= 0) return '';
    final diff = DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts;
    if (diff < 120) return 'دلوقتي';
    if (diff < 3600) return trArgs('منذ {0} دقيقة', [diff ~/ 60]);
    if (diff < 86400) return trArgs('منذ {0} ساعة', [diff ~/ 3600]);
    return trArgs('منذ {0} يوم', [diff ~/ 86400]);
  }

  String _respStatusLabel(String s) => switch (s) {
        'available' => 'متوفر',
        'unavailable' => 'غير متوفر',
        'needs_confirmation' => 'محتاج تأكيد',
        _ => s,
      };

  String _pdStatusLabel(String s) => switch (s) {
        'searching' => 'بانتظار مندوب',
        'assigned' => 'تم القبول',
        'heading_pickup' => 'في الطريق للصيدلية',
        'picked_up' => 'تم الاستلام',
        'heading_customer' => 'في الطريق للعميل',
        'completed' => 'تم التسليم',
        'cancelled' => 'ملغي',
        'disputed' => 'قيد المراجعة',
        _ => s,
      };

  String _hhmm(dynamic secs) {
    final n = (secs as num?)?.toInt() ?? 0;
    if (n <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(n * 1000);
    final h = d.hour.toString().padLeft(2, '0');
    final m = d.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _deliveryStatusLabel(String s) => switch (s) {
        'searching' => 'بيدور على مندوب',
        'assigned' => 'المندوب قبل الطلب',
        'heading_pickup' => 'المندوب في الطريق ليك',
        'picked_up' => 'المندوب استلم الطلب',
        'heading_customer' => 'في الطريق للعميل',
        'arrived' => 'المندوب وصل للعميل',
        'awaiting_confirmation' => 'بانتظار تأكيد التسليم',
        'completed' => 'تم التوصيل',
        'cancelled' => 'اتلغى',
        _ => s,
      };

  /// من غير سيرفر: مفيش بيانات صيدلية حقيقية — حالة فاضية، مش داتا تجريبية.
  void _loadDemo() {
    setState(() {
      _loading = false;
      _loadError = false;
      _stock = <_StockItem>[];
      _inquiries = <_Inquiry>[];
      _rxs = <_Rx>[];
      _deliveries = <_Delivery>[];
    });
  }

  void _restoreDemoLists({bool silent = false}) {
    if (_liveMode) {
      _load();
      return;
    }
    setState(() {
      _stock = <_StockItem>[];
      _inquiries = <_Inquiry>[];
      _rxs = <_Rx>[];
      _deliveries = <_Delivery>[];
    });
    if (!silent) showAppSnack(context, 'مفيش بيانات من غير اتصال بالسيرفر');
  }

  void _changeStock(int index, int delta) {
    setState(() {
      final item = _stock[index];
      final next = (item.count + delta).clamp(0, 9999);
      _stock[index] = (name: item.name, unit: item.unit, count: next);
    });
  }

  void _sendReply(int index) {
    final text = _replyController.text.trim();
    if (text.isEmpty) {
      showAppSnack(context, 'اكتب الرد الأول');
      return;
    }
    setState(() {
      _replies[index] = text;
      _replyingIndex = null;
      _replyController.clear();
    });
    showAppSnack(context, 'تم إرسال الرد');
  }

  void _sendOffer(String rxId) {
    final v = int.tryParse(_offerController.text.trim()) ?? 0;
    if (v <= 0) {
      showAppSnack(context, 'اكتب سعر عرض صحيح أكبر من صفر');
      return;
    }
    setState(() {
      _offers[rxId] = v;
      _offeringRxId = null;
      _offerController.clear();
    });
    showAppSnack(context, 'تم إرسال العرض');
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return AppDirectionality(child: PageScaffold(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            PageHeader(
              title: 'لوحة الصيدلية',
              subtitle: live.userName ?? 'صيدليتك',
              action: _liveMode ? _identityButton() : null,
            ),
            if (_liveMode) _openCloseCard(),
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
                      Text('اتأكد من الاتصال وحاول تاني',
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
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(_liveNote!, style: caption),
                      ),
                      const SizedBox(height: 8),
                    ],
                    _deliveryStateCard(),
                    const SizedBox(height: 8),
                    const SizedBox(height: 16),
                    PhTabStrip(
                      selected: _tab,
                      onSelect: (i) {
                        setState(() => _tab = i);
                        if (i == 4 && !_xLoaded) _loadExchange();
                      },
                      tabs: [
                        (index: 0, label: 'مخزون', icon: Icons.inventory_2_outlined),
                        (index: 1, label: 'استفسارات', icon: Icons.help_outline),
                        (index: 2, label: 'روشتات', icon: Icons.description_outlined),
                        (index: 3, label: 'توصيلات', icon: Icons.local_shipping_outlined),
                        (index: 4, label: 'السوق', icon: Icons.swap_horiz),
                        if (_liveMode)
                          (index: 5, label: 'منتجاتي', icon: Icons.inventory_outlined),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_tab == 0) _stockTab(),
                    if (_tab == 1) _inquiriesTab(),
                    if (_tab == 2) _rxTab(),
                    if (_tab == 3) _deliveriesTab(),
                    if (_tab == 4) _exchangeTab(),
                    if (_tab == 5) const PharmacyProductsTab(),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _deliveryStateCard() {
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
                    Text('التوصيل لمحلك', style: titleSm),
                    const SizedBox(height: 2),
                    Text(
                      _deliveryOpen
                          ? 'التوصيل مفتوح لمحلك — الطلبات بتوصل للعملاء.'
                          : 'التوصيل مقفول لمحلك.',
                      style: caption,
                    ),
                  ],
                ),
              ),
              // في الوضع الحي الأدمن هو اللي بيفتح التوصيل (مفيش endpoint
              // للصيدلية نفسها) — فبنعرض الحالة كبادج «مفتوح/مقفول» بدل سويتش
              // معطّل بيترسم رمادي وكأته التوصيل مقفول.
              if (_liveMode)
                Container(
                  key: const Key('ph_delivery_state_badge'),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.muted.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  // مفيش حالة توصيل جاية من السيرفر للصيدلية، فالبادج ما بيدّعيش
                  // «مفتوح»: بيقول الحقيقة إن الأدمن هو اللي بيظبطها.
                  child: Text(tr('الحالة بتتظبط من الإدارة'),
                      style: t(12,
                          weight: FontWeight.w800, color: AppColors.muted)),
                )
              else
                Switch(
                  value: _deliveryOpen,
                  activeThumbColor: AppColors.green,
                  onChanged: (v) {
                    setState(() => _deliveryOpen = v);
                    showAppSnack(context,
                        v ? 'التوصيل اتفتح لمحلك' : 'التوصيل اتقفل لمحلك');
                  },
                ),
            ],
          ),
          if (!_deliveryOpen) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('التوصيل مقفول لمحلك',
                      style: t(14,
                          weight: FontWeight.w800, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(
                    'الأدمن هو اللي بيفتح التوصيل لمحلك — لو محتاج تفتحه كلم الإدارة.',
                    style: caption,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---- صورة الصيدلية (لوجو + غلاف) ----

  void _identityFrom(Map m) {
    _providerId = (m['id'] as num?)?.toInt() ?? _providerId;
    _logoFid = (m['logo_file_id'] as num?)?.toInt();
    _coverFid = (m['cover_file_id'] as num?)?.toInt();
  }

  // ---- فتح/قفل الصيدلية (نفس سلوك لوحة المحل وmain) ----

  Future<void> _readOpenState() async {
    final pid = _providerId;
    if (pid == null) return;
    try {
      final v = await live.client
          .providerOpenState(providerId: pid, regionId: live.listRegionId);
      if (!mounted || v == null) return;
      setState(() => _isOpen = v);
    } catch (_) {}
  }

  Future<void> _toggleOpen(bool v) async {
    if (_openBusy) return;
    setState(() => _openBusy = true);
    try {
      final now = await live.client.providerSetOpen(v);
      if (!mounted) return;
      setState(() {
        _isOpen = now;
        _openBusy = false;
      });
      showAppSnack(context, now ? 'الصيدلية اتفتحت' : 'الصيدلية اتقفلت');
    } on api.ApiError catch (e) {
      if (!mounted) return;
      setState(() => _openBusy = false);
      showAppSnack(context, e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _openBusy = false);
      showAppSnack(context, 'تعذّر تحديث حالة الصيدلية، حاول تاني');
    }
  }

  Widget _openCloseCard() {
    final open = _isOpen;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: AppCard(
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حالة الصيدلية', style: titleSm),
                  const SizedBox(height: 2),
                  Text(
                    open == null
                        ? 'اختار حالتك: الصيدلية بتستقبل طلبات السلة وهي مفتوحة.'
                        : (open
                            ? 'الصيدلية مفتوحة — بتستقبل طلبات السلة.'
                            : 'الصيدلية مقفولة — مش بتستقبل طلبات سلة.'),
                    style: caption,
                  ),
                ],
              ),
            ),
            // الحالة لسه ما اتقرتش: القلّاب مقفول (معطّل) بدل ما يبان OFF
            // وكأن الصيدلية مقفولة وهي مش كده.
            Switch(
              key: const Key('pharmacy_open_switch'),
              value: open ?? false,
              activeThumbColor: AppColors.green,
              onChanged: (open == null || _openBusy) ? null : _toggleOpen,
            ),
          ],
        ),
      ),
    );
  }

  Widget _identityButton() => InkWell(
        key: const Key('pharmacy_identity_btn'),
        borderRadius: BorderRadius.circular(14),
        onTap: _identitySheet,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: _logoFid != null
              ? SquareImage(
                  // مسار المزوّد محمي بالتوكن — netImage بيسقط الهيدر وياخد 401.
                  image: live.authImage(
                      live.client.providerIdentityImageUrl(_logoFid!)),
                  key: const Key('pharmacy_logo_avatar'),
                  width: 44,
                  height: 44,
                  errorBuilder: (_, __, ___) => _logoPlaceholder())
              : _logoPlaceholder(),
        ),
      );

  Widget _logoPlaceholder() => Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: AppColors.greenSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.local_pharmacy_outlined, color: AppColors.green, size: 22),
      );

  Future<void> _identitySheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          AppLangScope.of(ctx);
          return AppDirectionality(child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('صورة الصيدلية', style: titleSm),
            const SizedBox(height: 4),
            Text('اللوجو بيظهر للعملاء في صفحة صيدليتك وفي الكروت.', style: caption),
            const SizedBox(height: 12),
            _identityCard('logo', setSheet),
            const SizedBox(height: 12),
            _identityCard('cover', setSheet),
          ]),
        ));
        },
      ),
    );
  }

  Widget _identityCard(String kind, void Function(void Function()) setSheet) {
    final isLogo = kind == 'logo';
    final fid = isLogo ? _logoFid : _coverFid;
    final w = isLogo ? 64.0 : 120.0;
    final h = isLogo ? 64.0 : 68.0;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(isLogo ? 'اللوجو' : 'الغلاف', style: t(13, weight: FontWeight.w800)),
        const SizedBox(height: 8),
        Row(children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: fid != null
                ? SquareImage(
                    image: live.authImage(
                        live.client.providerIdentityImageUrl(fid)),
                    key: Key('pharmacy_${kind}_preview'),
                    width: w,
                    height: h,
                    errorBuilder: (_, __, ___) => _identityEmpty(w, h))
                : _identityEmpty(w, h),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                height: 36,
                width: double.infinity,
                child: OutlinedButton(
                  key: Key('pharmacy_${kind}_change'),
                  onPressed: _idBusy ? null : () => _pickIdentity(kind, setSheet),
                  child: Text(fid == null ? 'ارفع صورة' : 'تغيير', style: t(12, weight: FontWeight.w800)),
                ),
              ),
              if (_idBusy) ...[
                const SizedBox(height: 8),
                Row(key: Key('pharmacy_${kind}_progress'), children: [
                  const SizedBox(
                      width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                  const SizedBox(width: 8),
                  Text('جاري رفع الصورة...', style: t(12, weight: FontWeight.w700)),
                ]),
              ],
              if (fid != null) ...[
                const SizedBox(height: 6),
                SizedBox(
                  height: 36,
                  width: double.infinity,
                  child: TextButton(
                    key: Key('pharmacy_${kind}_remove'),
                    onPressed: _idBusy ? null : () => _clearIdentity(kind, setSheet),
                    child: Text('إزالة', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                  ),
                ),
              ],
            ]),
          ),
        ]),
      ]),
    );
  }

  Widget _identityEmpty(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.line)),
        child: Icon(Icons.image_outlined, color: AppColors.muted),
      );

  Future<void> _pickIdentity(String kind, void Function(void Function()) setSheet) async {
    // أي مسار هنا لازم ينتهي بحاجة يشوفها المستخدم: تقدم، نجاح، أو سبب فشل.
    XFile? picked;
    try {
      picked = await pickIdentityImage();
    } catch (e) {
      if (mounted) {
        showAppSnack(context, 'مش عارفين نفتح صور الموبايل — اسمح للتطبيق بالصور وجرّب تاني');
      }
      return;
    }
    if (picked == null) return; // المستخدم قفل المنتقي بنفسه
    List<int> bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (_) {
      if (mounted) showAppSnack(context, 'مش عارفين نقرا الصورة دي — جرّب صورة تانية');
      return;
    }
    if (bytes.isEmpty) {
      if (mounted) showAppSnack(context, 'الملف فاضي — جرّب صورة تانية');
      return;
    }
    if (bytes.length > 4000000) {
      if (mounted) showAppSnack(context, 'الصورة كبيرة (الحد 4 ميجابايت)');
      return;
    }
    setState(() => _idBusy = true);
    setSheet(() {});
    try {
      final fid = await live.client.uploadFileBase64(base64Encode(bytes));
      final r = await live.client.providerIdentity(
          logoFileId: kind == 'logo' ? fid : null,
          coverFileId: kind == 'cover' ? fid : null);
      if (!mounted) return;
      setState(() => _identityFrom(r));
      setSheet(() {});
      // من غير كدب: لو السيرفر رجّع المفتاح فاضي، الصورة مااتحفظتش.
      final saved = (r[kind == 'logo' ? 'logo_file_id' : 'cover_file_id'] as num?)?.toInt();
      if (saved == null) {
        showAppSnack(context, 'الصورة اترفعت بس السيرفر ماسجلهاش — جرّب تاني');
      } else {
        showAppSnack(context, kind == 'logo' ? 'اللوجو اتغير' : 'الغلاف اتغير');
      }
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'مش عارفين نحفظ الصورة دلوقتي — جرّب تاني');
    } finally {
      if (mounted) { setState(() => _idBusy = false); setSheet(() {}); }
    }
  }

  Future<void> _clearIdentity(String kind, void Function(void Function()) setSheet) async {
    setState(() => _idBusy = true);
    setSheet(() {});
    try {
      final r = await live.client.providerIdentity(
          clearLogo: kind == 'logo', clearCover: kind == 'cover');
      if (!mounted) return;
      setState(() => _identityFrom(r));
      setSheet(() {});
      showAppSnack(context, kind == 'logo' ? 'اللوجو اتشال' : 'الغلاف اتشال');
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'مش عارفين نحفظ التغيير دلوقتي — جرّب تاني');
    } finally {
      if (mounted) { setState(() => _idBusy = false); setSheet(() {}); }
    }
  }

  Widget _stockTab() {
    if (_liveMode) return _liveStockTab();
    if (_stock.isEmpty) {
      return _emptyCard(
        'مفيش أصناف في المخزون',
        'الأصناف اللي تضيفها هتظهر هنا.',
        () => _restoreDemoLists(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'المخزون'),
        const SizedBox(height: 4),
        const SizedBox(height: 12),
        ..._stock.asMap().entries.map((e) {
          final i = e.key;
          final item = e.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, style: titleSm),
                        const SizedBox(height: 2),
                        Text(item.unit, style: caption),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.remove_circle_outline,
                        color: AppColors.red),
                    onPressed: () => _changeStock(i, -1),
                  ),
                  Text('${item.count}',
                      style: t(16,
                          weight: FontWeight.w900, color: AppColors.heading)),
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline,
                        color: AppColors.green),
                    onPressed: () => _changeStock(i, 1),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _inquiriesTab() {
    if (_liveMode) return _liveInquiriesTab();
    if (_inquiries.isEmpty) {
      return _emptyCard(
        'مفيش استفسارات لسه',
        'استفسارات العملاء عن الأدوية هتظهر هنا.',
        () => _restoreDemoLists(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'استفسارات العملاء'),
        const SizedBox(height: 12),
        ..._inquiries.asMap().entries.map((e) {
          final i = e.key;
          final q = e.value;
          final replied = _replies[i];
          final replying = _replyingIndex == i;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(q.name, style: titleSm)),
                      Text(q.time, style: caption),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(q.question, style: body),
                  if (replied != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(trArgs('ردك: {0}', [replied]), style: bodyBold),
                    ),
                  ] else if (replying) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _replyController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: tr('اكتب ردك...'),
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              BorderSide(color: AppColors.line),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _sendReply(i),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('ابعت الرد',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: Colors.white)),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _replyingIndex = i;
                          _replyController.clear();
                        }),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.orange),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('رد',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _rxTab() {
    if (_liveMode) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [const PharmacyCartStopsSection(), _liveRxTab()],
      );
    }
    if (_rxs.isEmpty) {
      return _emptyCard(
        'مفيش روشتات لسه',
        'روشتات العملاء اللي محتاجة عرض سعر هتظهر هنا.',
        () => _restoreDemoLists(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'روشتات بانتظار عرض سعر'),
        const SizedBox(height: 12),
        ..._rxs.map((rx) {
          final offered = _offers[rx.id];
          final offering = _offeringRxId == rx.id;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child:
                              Text(trArgs('روشتة {0}', [rx.id]), style: titleSm)),
                      Text(rx.area, style: caption),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ...rx.meds.map((m) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          children: [
                            const Icon(Icons.medication_outlined,
                                size: 16, color: AppColors.orange),
                            const SizedBox(width: 6),
                            Expanded(child: Text(m, style: body)),
                          ],
                        ),
                      )),
                  if (offered != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(trArgs('تم إرسال العرض: {0} ج', [offered]),
                          style: bodyBold),
                    ),
                  ] else if (offering) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _offerController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly
                      ],
                      decoration: InputDecoration(
                        hintText: tr('اكتب سعر العرض (ج)'),
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              BorderSide(color: AppColors.line),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _sendOffer(rx.id),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('ابعت العرض',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: Colors.white)),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _offeringRxId = rx.id;
                          _offerController.clear();
                        }),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.orange),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('رد بعرض سعر',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _deliveriesTab() {
    if (_liveMode) return _liveDeliveriesTab();
    if (_deliveries.isEmpty) {
      return _emptyCard(
        'مفيش توصيلات لسه',
        'توصيلات الصيدلية هتظهر هنا.',
        () => _restoreDemoLists(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'توصيلات الصيدلية'),
        const SizedBox(height: 12),
        ..._deliveries.map((d) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.local_shipping_outlined,
                          color: AppColors.orange, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(trArgs('توصيلة {0}', [d.id]), style: titleSm),
                          const SizedBox(height: 2),
                          Text(d.area, style: caption),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.cream,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(d.status.label,
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                        const SizedBox(height: 4),
                        Text(trArgs('الأجرة: {0} ج', [d.fee]), style: caption),
                      ],
                    ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  /// تبويب المخزون الحي: مفيش endpoint بيرجع قائمة المخزون، فبنعرض
  /// الأصناف اللي اتضافت في الجلسة ونبعت كل تعديل للسيرفر فورًا.
  Widget _liveStockTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('أضف صنف للمخزون', style: titleSm),
              const SizedBox(height: 4),
              Text(
                'السيرفر بيحفظ توفر الصنف وسعره بس ومش بيرجع قائمة كاملة — الأصناف اللي بتضيفها هنا بتفضل ظاهرة في الجلسة دي.',
                style: caption,
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _stockNameController,
                decoration: InputDecoration(
                  hintText: tr('اسم الدواء'),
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
                controller: _stockPriceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: tr('السعر (ج)'),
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
                height: 46,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _actionBusy
                      ? null
                      : () {
                          final name = _stockNameController.text.trim();
                          final price =
                              int.tryParse(_stockPriceController.text.trim()) ??
                                  0;
                          if (name.length < 2) {
                            showAppSnack(context, 'اكتب اسم الدواء');
                            return;
                          }
                          if (price <= 0) {
                            showAppSnack(context, 'اكتب سعر صحيح أكبر من صفر');
                            return;
                          }
                          _runLive(() async {
                            await live.client.providerStockSet(
                                medicineName: name,
                                available: true,
                                price: price.toDouble());
                            if (mounted) {
                              setState(() {
                                _liveStock.removeWhere((s) =>
                                    '${s['medicine_name']}'.toLowerCase() ==
                                    name.toLowerCase());
                                _liveStock.insert(0, {
                                  'medicine_name': name,
                                  'price': price,
                                  'available': true,
                                });
                                _stockNameController.clear();
                                _stockPriceController.clear();
                              });
                              showAppSnack(context, 'اتحفظ الصنف');
                            }
                          });
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('أضف الصنف',
                      style: t(13,
                          weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_liveStock.isEmpty)
          _emptyCard(
            'مفيش أصناف في المخزون',
            'أضف صنف من الفورم فوق وهيظهر هنا.',
            _refreshLive,
          )
        else ...[
          const SectionHeader(title: 'مخزون الصيدلية'),
          const SizedBox(height: 12),
          ..._liveStock.map((s) {
            final name = '${s['medicine_name']}';
            final price = (s['price'] as num?)?.toInt() ?? 0;
            final available = s['available'] == true;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: titleSm),
                          const SizedBox(height: 2),
                          Text(trArgs('{0} ج', [price]), style: caption),
                        ],
                      ),
                    ),
                    Text(available ? 'متوفر' : 'غير متوفر', style: caption),
                    Switch(
                      value: available,
                      activeThumbColor: AppColors.green,
                      onChanged: _actionBusy
                          ? null
                          : (v) => _runLive(() async {
                                await live.client.providerStockSet(
                                    medicineName: name,
                                    available: v,
                                    price: v ? price.toDouble() : null);
                                if (mounted) {
                                  setState(() => s['available'] = v);
                                }
                              }),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ],
    );
  }

  /// تبويب الاستفسارات الحي: /provider/inquiries + رد حقيقي.
  Widget _liveInquiriesTab() {
    if (_liveInquiries.isEmpty) {
      return _emptyCard(
        'مفيش استفسارات مفتوحة دلوقتي',
        'استفسارات العملاء عن الأدوية في منطقتك هتظهر هنا.',
        _refreshLive,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'استفسارات العملاء'),
        const SizedBox(height: 12),
        ..._liveInquiries.map((raw) {
          final q = raw as Map;
          final id = (q['id'] as num?)?.toInt() ?? 0;
          final myStatus = q['my_status'];
          final replying = _replyingIndex == id;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text('${q['medicine_name'] ?? ''}',
                              style: titleSm)),
                      Text(_ago(q['created_at']), style: caption),
                    ],
                  ),
                  if ('${q['note'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('${q['note']}', style: body),
                  ],
                  if (myStatus != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${trArgs('ردك: {0}', [_respStatusLabel('$myStatus')])}'
                        '${q['my_price'] != null ? ' — ${(q['my_price'] as num).round()}${moneySuffix()}' : ''}',
                        style: bodyBold,
                      ),
                    ),
                  ] else if (replying) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final (st, lb) in [
                          ('available', 'متوفر'),
                          ('unavailable', 'غير متوفر'),
                          ('needs_confirmation', 'محتاج تأكيد'),
                        ])
                          ChoiceChip(
                            label: Text(lb,
                                style: t(12, weight: FontWeight.w700)),
                            selected: _replyStatus == st,
                            onSelected: (_) =>
                                setState(() => _replyStatus = st),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_replyStatus == 'available') ...[
                      TextField(
                        controller: _replyPriceController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        decoration: InputDecoration(
                          hintText: tr('السعر (ج) — مطلوب عند تأكيد التوفر'),
                          hintStyle: caption,
                          filled: true,
                          fillColor: AppColors.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                BorderSide(color: AppColors.line),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _replyController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: tr('ملاحظة للعميل (اختياري)'),
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              BorderSide(color: AppColors.line),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _actionBusy
                            ? null
                            : () {
                                final price = int.tryParse(
                                        _replyPriceController.text.trim()) ??
                                    0;
                                if (_replyStatus == 'available' &&
                                    price <= 0) {
                                  showAppSnack(context,
                                      'اكتب السعر عند تأكيد التوفر');
                                  return;
                                }
                                final note = _replyController.text.trim();
                                _runLive(() async {
                                  await live.client.providerInquiryRespond(
                                    id,
                                    status: _replyStatus,
                                    price: _replyStatus == 'available'
                                        ? price.toDouble()
                                        : null,
                                    note: note.isEmpty ? null : note,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _replyingIndex = null;
                                      _replyController.clear();
                                      _replyPriceController.clear();
                                    });
                                    showAppSnack(context, 'اتبعت الرد');
                                  }
                                  await _refreshLive();
                                });
                              },
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.navy,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('ابعت الرد',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: Colors.white)),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _replyingIndex = id;
                          _replyStatus = 'available';
                          _replyController.clear();
                          _replyPriceController.clear();
                        }),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.orange),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('رد',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  /// دقايق الحجز الباقية من claim_expires_at (السيرفر بيرجّعها في قايمة روشتات الصيدلية):
  /// null = مفيش حجز نشط باسم الصيدلية، فمفيش زرار اعتذار.
  int? _claimMinutesLeft(dynamic expiresAt) {
    if (expiresAt is! num || expiresAt <= 0) return null;
    final left =
        expiresAt.toInt() - DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (left <= 0) return null;
    return (left / 60).ceil();
  }

  /// اعتذار الصيدلية عن حجزها (D-05): الحجز بيتحرر فورًا على السيرفر والطلب
  /// بيتحوّل للصيدلية اللي بعدها بنفس مسار انتهاء المهلة.
  Future<void> _releaseClaim(int id) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('rx_release_claim_dialog'),
        title: Text(tr('اعتذار عن الطلب؟')),
        content: Text(tr(
            'هيتحوّل فورًا لصيدلية تانية ومش هيرجعلك تاني. لو ردّيت على الطلب بالفعل، عدّل تسعيرتك بدل الاعتذار.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(tr('رجوع'))),
          TextButton(
              key: const Key('rx_release_claim_confirm'),
              onPressed: () => Navigator.pop(c, true),
              child: Text(tr('اعتذر'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _runLive(() async {
      final r = await live.client.providerPrescriptionReleaseClaim(id);
      if (!mounted) return;
      showAppSnack(
          context,
          r['next_provider'] == true
              ? tr('اعتذرت عن الطلب — اتحوّل لصيدلية تانية')
              : tr('اعتذرت عن الطلب — مفيش صيدلية تانية متاحة دلوقتي'));
    });
    await _refreshLive();
  }

  /// تبويب الروشتات الحي: /provider/prescriptions + رد بعرض سعر.
  /// الروشتة اللي الإشعار/البوش جاي عليها تتقدّم الأول عشان تبان من غير
  /// ما الصيدلية تدوّر عليها في القايمة.
  List _orderedLiveRxs() {
    final f = widget.focusRxId;
    if (f == null) return _liveRxs;
    int idOf(Object? m) => m is Map ? ((m['id'] as num?)?.toInt() ?? 0) : 0;
    final list = [..._liveRxs];
    list.sort((a, b) => (idOf(a) == f ? 0 : 1).compareTo(idOf(b) == f ? 0 : 1));
    return list;
  }

  /// فشل تحديث الروشتات: رسالة صريحة + «إعادة المحاولة» (مش «مفيش روشتات»).
  Widget _rxRefreshFailedCard() {
    return AppCard(
      child: Column(
        children: [
          Icon(Icons.wifi_off_outlined, color: AppColors.muted, size: 40),
          const SizedBox(height: 8),
          Text(tr('تعذّر تحديث الروشتات'), style: titleSm),
          const SizedBox(height: 4),
          Text(tr('الاتصال بالسيرفر فشل. الليستة اللي على الشاشة زي ما هي — جرّب تاني.'),
              style: caption, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _refreshLive,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.orange),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              child: Text(tr('إعادة المحاولة'), style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _liveRxTab() {
    if (_liveRxs.isEmpty && _focusRx == null && !_focusFailed && !_liveRxsFailed) {
      if (widget.focusRxId != null) {
        // فيه روشتة مستهدفة لسه بتتحمّل — منعرضش «مفيش روشتات» في اللحظة دي.
        return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()));
      }
      return _emptyCard(
        'مفيش روشتات لسه',
        'روشتات العملاء اللي محتاجة عرض سعر هتظهر هنا.',
        _refreshLive,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_liveRxsFailed) ...[
          // فشل تحديث: رسالة صريحة + إعادة محاولة. الليستة القديمة تفضل تحت.
          _rxRefreshFailedCard(),
          const SizedBox(height: 12),
        ],
        if (_focusRx != null) ...[
          AppCard(
            key: Key('rx_focus_${widget.focusRxId}'),
            borderColor: AppColors.orange,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(trArgs('روشتة #{0}', [widget.focusRxId]),
                            style: titleSm)),
                    Text('من الإشعار', style: caption),
                  ]),
                  const SizedBox(height: 6),
                  RxProviderBody(
                      key: ValueKey('rxfocus_${widget.focusRxId}'),
                      rx: _focusRx!,
                      onChanged: _refreshLive),
                ]),
          ),
          const SizedBox(height: 12),
        ],
        if (_focusFailed) ...[
          AppCard(
            key: Key('rx_focus_missing_${widget.focusRxId}'),
            child: Text(
                trArgs(
                    'الروشتة #{0} مش متاحة في قايمتك دلوقتي — ممكن تكون اتقفلت أو اتحجزت لصيدلية تانية.',
                    [widget.focusRxId]),
                style: caption),
          ),
          const SizedBox(height: 12),
        ],
        if (_liveRxs.isNotEmpty) ...[
        // العنوان بيتبع الحالة: لو كل الروشتات المعروضة اترد عليها، مابقاش فيه
        // «بانتظار عرض سعر».
        SectionHeader(title: rxSectionTitle(_liveRxs)),
        const SizedBox(height: 12),
        ..._orderedLiveRxs().map((raw) {
          final rx = raw as Map;
          final id = (rx['id'] as num?)?.toInt() ?? 0;
          final key = '$id';
          final myStatus = rx['my_status'];
          final items = (rx['requested_items'] as List?) ?? const [];
          final images = (rx['images'] as List?) ?? const [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              key: widget.focusRxId == id ? Key('rx_focus_$id') : null,
              borderColor:
                  widget.focusRxId == id ? AppColors.orange : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(trArgs('روشتة #{0}', [id]), style: titleSm)),
                      Text(_ago(rx['created_at']), style: caption),
                    ],
                  ),
                  // D-05: الصيدلية الحاملة حجز شايفة المدة الباقية وزرار اعتذار — من غيره كانت الحالة الوحيدة إنها تستنى المهلة.
                  if (_claimMinutesLeft(rx['claim_expires_at']) != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      key: Key('rx_claim_banner_$id'),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: AppColors.orange.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(10)),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.timer_outlined,
                                    size: 16, color: AppColors.orange),
                                const SizedBox(width: 6),
                                Expanded(
                                    child: Text(
                                        trArgs('معاك حجز على الطلب — باقي {0} دقيقة',
                                            [_claimMinutesLeft(rx['claim_expires_at'])]),
                                        style: caption)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              height: 40,
                              width: double.infinity,
                              child: OutlinedButton(
                                key: Key('rx_release_claim_$id'),
                                onPressed: _actionBusy
                                    ? null
                                    : () => _releaseClaim(id),
                                style: OutlinedButton.styleFrom(
                                  side: const BorderSide(color: AppColors.red),
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10)),
                                ),
                                child: Text(tr('اعتذار عن الطلب'),
                                    style: t(13,
                                        weight: FontWeight.w800,
                                        color: AppColors.red)),
                              ),
                            ),
                          ]),
                    ),
                  ],
                  if ('${rx['note'] ?? ''}'.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('${rx['note']}', style: body),
                  ],
                  const SizedBox(height: 6),
                  ...items.map((it) => Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          children: [
                            const Icon(Icons.medication_outlined,
                                size: 16, color: AppColors.orange),
                            const SizedBox(width: 6),
                            Expanded(child: Text('$it', style: body)),
                          ],
                        ),
                      )),
                  if (items.isEmpty && images.isNotEmpty)
                    Text(
                        trArgs('الروشتة صورة ({0}) — افتحها من التطبيق الرئيسي.', [images.length]),
                        style: caption),
                  const SizedBox(height: 10),
                  RxProviderBody(key: ValueKey('rxbody_$id'), rx: rx, onChanged: _refreshLive),
                  if ('$myStatus' == 'available') ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: _reservedRx.contains(id)
                          ? OutlinedButton(
                              key: Key('rx_release_$id'),
                              onPressed: _actionBusy
                                  ? null
                                  : () => _runLive(() async {
                                        await live.client.providerPrescriptionRelease(id);
                                        if (mounted) setState(() => _reservedRx.remove(id));
                                        if (mounted) showAppSnack(context, 'اتلغى الحجز');
                                      }),
                              child: Text('إلغاء الحجز للعميل',
                                  style: t(13, weight: FontWeight.w800, color: AppColors.red)),
                            )
                          : FilledButton(
                              key: Key('rx_reserve_$id'),
                              onPressed: _actionBusy
                                  ? null
                                  : () => _runLive(() async {
                                        await live.client.providerPrescriptionReserve(id);
                                        if (mounted) setState(() => _reservedRx.add(id));
                                        if (mounted) showAppSnack(context, trArgs('اتحجز الصنف للعميل {0} ساعة', [api.LaqinoApi.kRxReserveHours]));
                                      }),
                              style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                              child: Text(trArgs('احجز الصنف للعميل ({0} ساعة)', [api.LaqinoApi.kRxReserveHours]),
                                  style: t(13, weight: FontWeight.w800, color: Colors.white)),
                            ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
        ],
      ],
    );
  }

  /// تبويب التوصيلات الحي: /provider/deliveries.
  /// زر «اطلب مندوب» — نفس منطق provider_delivery في main: ضغطة واحدة، عنوان التسليم مطلوب.
  Future<void> _requestCourier() async {
    final addr = TextEditingController();
    final phone = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        AppLangScope.of(ctx);
        return AlertDialog(
        title: const Text('اطلب مندوب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: addr,
            decoration: InputDecoration(
                hintText: tr('عنوان التسليم (مطلوب)')),
          ),
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration:
                InputDecoration(hintText: tr('رقم العميل (اختياري)')),
          ),
          TextField(
            controller: price,
            keyboardType: TextInputType.number,
            decoration:
                InputDecoration(hintText: tr('سعر الطلب (اختياري)')),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('اطلب')),
        ],
      );
      },
    );
    if (ok != true) return;
    if (addr.text.trim().length < 3) {
      if (mounted) showAppSnack(context, 'اكتب عنوان التسليم');
      return;
    }
    await _runLive(() async {
      await live.client.providerDeliveryRequest(
        dropoffText: addr.text.trim(),
        customerPhone: phone.text.trim().isEmpty ? null : phone.text.trim(),
        price: int.tryParse(price.text.trim()),
        requestKey: 'ph-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (mounted) showAppSnack(context, 'طلب المندوب اتبعت');
    });
    await _refreshLive();
  }

  Future<void> _pdSearch(bool byPhone) async {
    final v = _pdQ.text.trim();
    if (v.isEmpty) return;
    try {
      final r = await live.client.providerDeliverySearch(phone: byPhone ? v : null, courier: byPhone ? null : v);
      if (mounted) setState(() { _pdFound = r; _pdFoundByPhone = byPhone; });
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'تعذّر الاتصال بالسيرفر');
    }
  }

  Widget _pdSearchCard() {
    final f = _pdFound;
    final items = (f?['items'] as List?) ?? const [];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('بحث في طلباتك', style: titleSm),
          TextField(
            key: Key('pd_search_q'),
            controller: _pdQ,
            decoration: InputDecoration(hintText: tr('رقم عميل أو اسم/رقم مندوب')),
          ),
          Row(children: [
            TextButton(key: Key('pd_search_phone'), onPressed: () => _pdSearch(true), child: Text('بحث برقم عميل')),
            TextButton(key: Key('pd_search_courier'), onPressed: () => _pdSearch(false), child: const Text('بحث بمندوب')),
          ]),
          if (f != null && _pdFoundByPhone)
            Text(trArgs('العميل {0}: اليوم {1} · الشهر {2} · الإجمالي {3} (بدون الملغي)', [f['phone'], f['today'], f['month'], f['total']]),
                key: const Key('pd_search_summary'), style: caption),
          if (f != null && !_pdFoundByPhone)
            Text(((f['couriers'] as List?) ?? const []).isEmpty ? 'مفيش مندوب بالاسم/الرقم ده اتعامل معاك' : trArgs('المندوب: {0} — {1} طلب', [joinList(f['couriers'] as List), items.length]),
                key: const Key('pd_search_summary'), style: caption),
          for (final x in items.take(20))
            Text('#${(x as Map)['id']} — ${_pdStatusLabel('${x['status']}')} — ${x['dropoff_text'] ?? ''}', style: caption),
        ]),
      ),
      SizedBox(height: 12),
    ]);
  }

  Widget _liveDeliveriesTab() {
    final requestButton = Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 46,
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _actionBusy ? null : _requestCourier,
          icon: Icon(Icons.add_road_outlined, size: 20),
          label: const Text('اطلب مندوب'),
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.navy,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // توصيلات السلة (GET /api/cart/provider/stops): نفس القسم اللي في الروشتات.
        const PharmacyCartStopsSection(),
        if (_pdEnabled) requestButton,
        Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            key: Key('open_delivery_dash'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => DeliveryDashboardPage(
                    base: '/provider',
                    focusOrderId: widget.focusDeliveryId))),
            icon: Icon(Icons.insights_outlined, size: 20),
            label: const Text('لوحة الدليفري'),
          ),
        ),
        _pdSearchCard(),
        const SectionHeader(title: 'طلبات اطلب مندوب'),
        const SizedBox(height: 12),
        if (_liveRequests.isEmpty)
          _emptyCard('مفيش طلبات مندوب لسه',
              'لما تضغط «اطلب مندوب» الطلب هيظهر هنا مع المندوب والوقت.',
              _refreshLive)
        else
          ..._liveRequests.map((raw) {
            final d = raw as Map;
            final id = (d['id'] as num?)?.toInt() ?? 0;
            final status = '${d['status'] ?? ''}';
            final courier = d['courier_name'];
            final acc = _hhmm(d['accepted_at']);
            final pick = _hhmm(d['picked_at']);
            final del = _hhmm(d['delivered_at']);
            final price = d['pd_price'];
            final note = d['pd_note'];
            final canConfirm = status == 'picked_up' || status == 'heading_customer';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(trArgs('طلب مندوب #{0}', [id]), style: titleSm),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.cream,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(_pdStatusLabel(status),
                              key: Key('pd_status_$id'),
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${d['dropoff_text'] ?? ''}', style: caption),
                    if (courier != null)
                      Text(trArgs('المندوب: {0}', [courier]),
                          key: Key('pd_courier_$id'), style: caption),
                    if (acc.isNotEmpty || del.isNotEmpty)
                      Text([
                        if (acc.isNotEmpty) trArgs('قبول {0}', [acc]),
                        if (pick.isNotEmpty) trArgs('استلام {0}', [pick]),
                        if (del.isNotEmpty) trArgs('تسليم {0}', [del]),
                      ].join(' · '),
                          key: Key('pd_times_$id'), style: caption),
                    if (price != null)
                      Text(trArgs('سعر الطلب: {0} ج', [(price as num).round()]),
                          style: caption),
                    if (note != null && '$note'.trim().isNotEmpty)
                      Text(trArgs('ملاحظة: {0}', [note]), style: caption),
                    if (status == 'searching' || status == 'assigned' || status == 'heading_pickup') ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 40,
                        width: double.infinity,
                        child: OutlinedButton(
                          key: Key('pd_cancel_$id'),
                          onPressed: _actionBusy ? null : () => _cancelCourierRequest(id),
                          child: Text('إلغاء', style: t(12, weight: FontWeight.w800, color: AppColors.muted)),
                        ),
                      ),
                    ],
                    if (canConfirm) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 40,
                        width: double.infinity,
                        child: OutlinedButton(
                          key: Key('pd_delivered_$id'),
                          onPressed: _actionBusy
                              ? null
                              : () => _markDelivered(id),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.orange),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('تم التسليم',
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 18),
        const SectionHeader(title: 'توصيلات طلبات العملاء'),
        const SizedBox(height: 12),
        if (_liveDeliveries.isEmpty)
          _emptyCard('مفيش توصيلات لسه', 'توصيلات طلبات العملاء هتظهر هنا.',
              _refreshLive)
        else
          ..._liveDeliveries.map((raw) {
            final d = raw as Map;
            final orderId = (d['order_id'] as num?)?.toInt() ?? 0;
            final status = '${d['status'] ?? ''}';
            final src = d['source_type'] == 'inquiry'
                ? ('${d['medicine_name'] ?? 'استفسار دواء'}')
                : trArgs('طلب من روشتة #{0}', [d['source_id'] ?? '']);
            final courier = d['courier_name'];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.local_shipping_outlined,
                          color: AppColors.orange, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(trArgs('توصيلة #{0}', [orderId]), style: titleSm),
                          const SizedBox(height: 2),
                          Text(src, style: caption),
                          if (courier != null)
                            Text(trArgs('المندوب: {0}', [courier]), style: caption),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(_deliveryStatusLabel(status),
                          style: t(12,
                              weight: FontWeight.w800,
                              color: AppColors.orange)),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  /// «تم التسليم» يدويًا من الصيدلية — نفس مسار main: POST /provider/delivery-requests/<id>/delivered
  /// (متاح بعد الاستلام فقط، وبيشتغل حتى لو المفتاح العام مقفول).
  /// «إلغاء» طلب المندوب (searching/assigned/heading_pickup فقط) — نفس main: POST /delivery/orders/<id>/cancel
  Future<void> _cancelCourierRequest(int id) async {
    if (!await confirmCancelCourier(context)) return;
    await _runLive(() async {
      await live.client.cancelDeliveryOrder(id);
      if (mounted) showAppSnack(context, 'اتلغى طلب المندوب');
    });
    await _refreshLive();
  }

  Future<void> _markDelivered(int id) async {
    await _runLive(() async {
      await live.client.providerDeliveryDelivered(id);
      if (mounted) showAppSnack(context, 'الطلب اتقفل مسلَّم');
    });
    await _refreshLive();
  }

  Widget _emptyCard(String title, String sub, VoidCallback onAction) {
    return AppCard(
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, color: AppColors.muted, size: 40),
          const SizedBox(height: 8),
          Text(title, style: titleSm),
          const SizedBox(height: 4),
          Text(sub, style: caption, textAlign: TextAlign.center),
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
              child: Text('تحديث البيانات',
                  style:
                      t(13, weight: FontWeight.w800, color: AppColors.orange)),
            ),
          ),
        ],
      ),
    );
  }

  // ==================== سوق الصيدليات (الرواكد) ====================
  // بيع بخصم بين الصيدليات المعتمدة فقط — العميل العادي لا يراه أبدًا.
  // العقد: GET /provider/exchange (+/mine +/reservations) وPOST /provider/exchange/<id>/<action>.

  String _xStatus(String s) => switch (s) {
        'pending' => 'قيد المراجعة',
        'approved' => 'منشور',
        'rejected' => 'مرفوض/موقوف',
        'reserved' => 'محجوز',
        'sold' => 'تم البيع',
        _ => s,
      };

  Future<void> _loadExchange({String? q}) async {
    if (!_liveMode) return;
    try {
      await live.ensureGpsRegion();
      final rid = live.listRegionId;
      final r = await Future.wait([
        // السوق بيتفلتر بمنطقة العميل: من غير منطقة مفيش لوحة، بس
        // إعلاناتي وحجوزاتي بتفضل تظهر عشان مش فلترة.
        rid == null
            ? Future<Map>.value(<String, dynamic>{'items': const []})
            : live.client.exchangeBoard(q: q, regionId: rid),
        live.client.exchangeMine(),
        live.client.exchangeReservations(),
      ]);
      if (!mounted) return;
      setState(() {
        _xBoard = ((r[0] as Map)['items'] as List?) ?? [];
        _xMine = r[1] as List;
        _xRes = r[2] as List;
        _xLoaded = true;
        _xNeedRegion = rid == null;
      });
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {}
  }

  Future<void> _xPickImages() async {
    final remain = 3 - _xImageIds.length;
    if (remain <= 0) {
      showAppSnack(context, 'الحد الأقصى 3 صور');
      return;
    }
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1200);
    if (picked.isEmpty) return;
    setState(() => _xUploading = true);
    try {
      for (final f in picked.take(remain)) {
        final id = await live.client
            .uploadMarketImageBase64(base64Encode(await f.readAsBytes()));
        _xImageIds.add(id);
      }
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في رفع الصور');
    } finally {
      if (mounted) setState(() => _xUploading = false);
    }
  }

  void _xSubmit() {
    if (_xtController.text.trim().length < 3) {
      showAppSnack(context, 'اكتب اسم الدواء (3 أحرف على الأقل)');
      return;
    }
    if (_xExpiry == null) {
      showAppSnack(context, 'اختار تاريخ الصلاحية');
      return;
    }
    if (_xImageIds.isEmpty) {
      showAppSnack(context, 'أرفق صورة العبوة وتاريخ الصلاحية');
      return;
    }
    final d = _xExpiry!;
    final iso =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    _runLive(() async {
      await live.client.exchangeCreate({
        'title': _xtController.text.trim(),
        'details': _xdController.text.trim(),
        'qty': int.tryParse(_xqtyController.text.trim()) ?? 0,
        'expiry_date': iso,
        'orig_price': double.tryParse(_xoController.text.trim()) ?? 0,
        'price': double.tryParse(_xpController.text.trim()) ?? 0,
        'image_file_ids': List.of(_xImageIds),
      });
      if (!mounted) return;
      setState(() {
        _xtController.clear();
        _xdController.clear();
        _xqtyController.clear();
        _xoController.clear();
        _xpController.clear();
        _xExpiry = null;
        _xImageIds.clear();
      });
      showAppSnack(context, 'تم إرسال الإعلان للمراجعة.');
      await _loadExchange();
    });
  }

  Future<void> _xReport(Map d) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        AppLangScope.of(ctx);
        return AlertDialog(
        title: Text('بلاغ على الإعلان', style: titleSm),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: InputDecoration(hintText: tr('سبب البلاغ؟')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال')),
        ],
      );
      },
    );
    if (ok != true) return;
    _runLive(() async {
      await live.client.exchangeAct(d['id'] as int, 'report',
          reason: ctrl.text.trim());
      if (mounted) showAppSnack(context, 'وصل بلاغك للإدارة.');
    });
  }

  Widget _xThumb(int dealId, int fileId) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SquareImage.network(
        live.client.exchangeImageUrl(dealId, fileId),
        width: 52,
        height: 52,
        headers: {'Authorization': 'Bearer ${live.client.token}'},
        errorBuilder: (_, __, ___) => Container(
          width: 52,
          height: 52,
          color: AppColors.bg,
          child: Icon(Icons.image_outlined, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _xContactLine(String label, Map? contact) {
    if (contact == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        '$label: ${contact['pharmacy']} — ${contact['phone']}',
        style: t(13, weight: FontWeight.w700, color: AppColors.ink),
      ),
    );
  }

  Widget _xDealCard(Map d, {required String kind}) {
    final id = d['id'] as int;
    final status = '${d['status']}';
    final mine = d['mine'] == true;
    final images = (d['images'] as List?) ?? [];
    final orig = (d['orig_price'] as num?)?.toDouble() ?? 0;
    final price = (d['price'] as num?)?.toDouble() ?? 0;
    final disc = (d['discount_pct'] as num?)?.toInt() ?? 0;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('${d['title']}',
                    style: t(15, weight: FontWeight.w800)),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_xStatus(status), style: caption),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${d['pharmacy']} · ${d['region_name'] ?? ''}',
            style: caption,
          ),
          const SizedBox(height: 4),
          Text(
            trArgs('الكمية: {0} · الصلاحية: {1} · خصم {2}%', [d['qty'], d['expiry_date'], disc]),
            style: caption,
          ),
          const SizedBox(height: 4),
          Text(
            trArgs('{0} ج بدل {1} ج', [price.toStringAsFixed(0), orig.toStringAsFixed(0)]),
            style: t(14, weight: FontWeight.w800, color: AppColors.orange),
          ),
          if ((d['details'] as String?)?.isNotEmpty == true) ...[
            const SizedBox(height: 4),
            Text('${d['details']}', style: caption),
          ],
          if (images.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              children: [
                for (final f in images) _xThumb(id, f as int),
              ],
            ),
          ],
          if (kind == 'mine' &&
              status == 'rejected' &&
              (d['reject_reason'] as String?)?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(trArgs('سبب الرفض: {0}', [d['reject_reason']]),
                  style: caption.copyWith(color: Colors.red)),
            ),
          if (kind == 'mine' && d['buyer'] != null)
            _xContactLine('المشتري', d['buyer'] as Map),
          if (kind == 'res') _xContactLine('البائع', d['seller'] as Map?),
          const SizedBox(height: 10),
          Row(
            children: [
              if (kind == 'board' && !mine && status == 'approved') ...[
                Expanded(
                  child: FilledButton(
                    onPressed: _actionBusy
                        ? null
                        : () => _runLive(() async {
                              await live.client.exchangeAct(id, 'reserve');
                              if (mounted) {
                                showAppSnack(context,
                                    'تم الحجز — بيانات البائع في «حجوزاتي».');
                              }
                              await _loadExchange();
                            }),
                    child: const Text('حجز'),
                  ),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _actionBusy ? null : () => _xReport(d),
                    child: Text('بلاغ'),
                  ),
                ),
              ],
              if (kind == 'mine' && status != 'reserved' && status != 'sold')
                Expanded(
                  child: OutlinedButton(
                    onPressed: _actionBusy
                        ? null
                        : () => _runLive(() async {
                              await live.client.exchangeAct(id, 'delete');
                              await _loadExchange();
                            }),
                    child: const Text('حذف'),
                  ),
                ),
              if (kind == 'mine' && status == 'reserved')
                Expanded(
                  child: FilledButton(
                    onPressed: _actionBusy
                        ? null
                        : () => _runLive(() async {
                              await live.client.exchangeAct(id, 'sold');
                              if (mounted) {
                                showAppSnack(context, 'تم تأكيد البيع.');
                              }
                              await _loadExchange();
                            }),
                    child: Text('تأكيد البيع'),
                  ),
                ),
              if (kind == 'res' && status == 'reserved')
                Expanded(
                  child: OutlinedButton(
                    onPressed: _actionBusy
                        ? null
                        : () => _runLive(() async {
                              await live.client.exchangeAct(id, 'release');
                              await _loadExchange();
                            }),
                    child: const Text('فك الحجز'),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _exchangeTab() {
    if (!_liveMode) {
      return AppCard(
        child: Column(
          children: [
            Icon(Icons.swap_horiz, color: AppColors.muted, size: 40),
            const SizedBox(height: 8),
            Text('سوق الصيدليات', style: titleSm),
            const SizedBox(height: 4),
            Text(
              'سوق الرواكد بين الصيدليات المعتمدة بس — سجّل دخولك بحساب صيدلية معتمدة عشان تنشر أو تحجز.',
              style: caption,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('انشر دواء فائض (الرواكد)', style: titleSm),
              const SizedBox(height: 4),
              Text(
                'بيع بخصم للصيدليات المعتمدة بس — الإعلان بيتراجع من الإدارة، والصلاحية المتبقية لازم 60 يوم على الأقل، والخصم 5% على الأقل.',
                style: caption,
              ),
              const SizedBox(height: 10),
              _xField(_xtController, 'اسم الدواء'),
              const SizedBox(height: 8),
              _xField(_xdController, 'تفاصيل (اختياري)', maxLines: 2),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                      child: _xField(_xqtyController, 'الكمية',
                          numeric: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _xField(_xoController, 'السعر الأصلي',
                          numeric: true)),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _xField(_xpController, 'سعر الخصم',
                          numeric: true)),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final now = DateTime.now();
                        final d = await showDatePicker(
                          context: context,
                          initialDate:
                              now.add(const Duration(days: 90)),
                          firstDate: now.add(const Duration(days: 60)),
                          lastDate:
                              now.add(const Duration(days: 3650)),
                        );
                        if (d != null) setState(() => _xExpiry = d);
                      },
                      icon: const Icon(Icons.date_range, size: 18),
                      label: Text(
                        _xExpiry == null
                            ? 'تاريخ الصلاحية'
                            : '${_xExpiry!.year}-${_xExpiry!.month.toString().padLeft(2, '0')}-${_xExpiry!.day.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _xUploading ? null : _xPickImages,
                      icon: Icon(Icons.add_photo_alternate_outlined,
                          size: 18),
                      label: Text(_xUploading
                          ? 'بيترفع...'
                          : trArgs('صور ({0}/3)', [_xImageIds.length])),
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10),
              SizedBox(
                height: 46,
                width: double.infinity,
                child: FilledButton(
                  onPressed: _actionBusy ? null : _xSubmit,
                  child: const Text('إرسال للمراجعة'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _xqController,
                textInputAction: TextInputAction.search,
                onSubmitted: (v) => _loadExchange(q: v.trim()),
                decoration: InputDecoration(
                  hintText: tr('ابحث في السوق'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.card,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: () => _loadExchange(q: _xqController.text.trim()),
              icon: const Icon(Icons.search, color: AppColors.orange),
            ),
            IconButton(
              onPressed: () => _loadExchange(),
              icon: Icon(Icons.refresh, color: AppColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: 'السوق'),
        const SizedBox(height: 8),
        if (_xBoard.isEmpty && _xNeedRegion)
          AppCard(
            key: const Key('exchange_need_region'),
            child: Column(children: [
              Text('محتاجين منطقتك عشان نعرض سوق التبادل الخاص بمنطقتك',
                  style: caption, textAlign: TextAlign.center),
              const SizedBox(height: 6),
              TextButton(
                key: const Key('exchange_need_region_btn'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (ctx) {
                      AppLangScope.of(ctx);
                      return RegionScreen(
                          changeMode: true,
                          onSaved: () {
                            Navigator.of(context).maybePop();
                            _loadExchange();
                          },
                          onUnauthorized: () => Navigator.of(context).maybePop(),
                        );
                    })),
                child: Text('اختار منطقتك',
                    style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ]),
          )
        else if (_xBoard.isEmpty)
          AppCard(
              child: Text('مفيش إعلانات في السوق دلوقتي.', style: caption))
        else
          ..._xBoard.map((d) => _xDealCard(d as Map, kind: 'board')),
        const SizedBox(height: 12),
        const SectionHeader(title: 'إعلاناتي'),
        const SizedBox(height: 8),
        if (_xMine.isEmpty)
          AppCard(child: Text('لسه منشرتش إعلانات.', style: caption))
        else
          ..._xMine.map((d) => _xDealCard(d as Map, kind: 'mine')),
        const SizedBox(height: 12),
        const SectionHeader(title: 'حجوزاتي'),
        const SizedBox(height: 8),
        if (_xRes.isEmpty)
          AppCard(child: Text('مفيش حجوزات.', style: caption))
        else
          ..._xRes.map((d) => _xDealCard(d as Map, kind: 'res')),
      ],
    );
  }

  Widget _xField(TextEditingController ctrl, String hint,
      {bool numeric = false, int maxLines = 1}) {
    return TextField(
      controller: ctrl,
      maxLines: maxLines,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      inputFormatters: numeric
          ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
          : null,
      decoration: InputDecoration(
        hintText: tr(hint),
        hintStyle: caption,
        filled: true,
        fillColor: AppColors.bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppColors.line),
        ),
      ),
    );
  }
}

/// تاب واحد في لوحة الصيدلية: عرض ثابت، والأيقونة فوق النص.
class PhTabChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  const PhTabChip(
      {super.key,
      required this.label,
      required this.icon,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            decoration: BoxDecoration(
              color: selected ? AppColors.orange : AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: selected ? AppColors.orange : AppColors.line),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon,
                    color: selected ? Colors.white : AppColors.muted, size: 20),
                const SizedBox(height: 4),
                Text(label,
                    textAlign: TextAlign.center,
                    style: t(12,
                        weight: FontWeight.w800,
                        color: selected ? Colors.white : AppColors.ink)),
              ],
            ),
          ),
        ),
      );
}

/// شريط تابات بيلف على أكتر من سطر بدل ما يتزنق: كل تاب بياخد عرض محسوب
/// من عدد التابات اللي بتدخل في السطر، فأي عدد يفضل مقروء ومفيش تاب مخفي.
class PhTabStrip extends StatelessWidget {
  final List<({int index, String label, IconData icon})> tabs;
  final int selected;
  final void Function(int) onSelect;
  const PhTabStrip(
      {super.key,
      required this.tabs,
      required this.selected,
      required this.onSelect});

  /// أقل عرض مقبول للتاب الواحد (النص + الحشو).
  static const double minChipWidth = 86;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (ctx, cs) {
          final w = cs.maxWidth;
          var perRow = ((w + 8) / (minChipWidth + 8)).floor();
          if (perRow < 1) perRow = 1;
          if (perRow > tabs.length) perRow = tabs.length;
          final chipW = (w - (perRow - 1) * 8) / perRow;
          return Wrap(
            key: const Key('ph_tabs_strip'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tb in tabs)
                SizedBox(
                  width: chipW,
                  child: PhTabChip(
                      key: ValueKey('ph_tab_${tb.index}'),
                      label: tb.label,
                      icon: tb.icon,
                      selected: selected == tb.index,
                      onTap: () => onSelect(tb.index)),
                ),
            ],
          );
        },
      );
}
