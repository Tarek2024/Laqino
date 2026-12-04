import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// لوحة الصيدلية — شاشة صاحب الصيدلية (تجريبي بالكامل).
/// تصميم على خريطة الـ endpoints الحقيقية (للتصميم بس — مفيش أي نداء شبكة):
/// POST /api/provider/stock | GET inquiries +
/// POST inquiries/<id>/respond | GET prescriptions +
/// POST prescriptions/<id>/respond | GET deliveries |
/// delivery_enabled (الأدمن بيفتحه؛ ولو مقفول بتظهر حالة
/// «التوصيل مقفول لمحلك»).
/// مفيش نجوم خالص في اللوحة دي (ممنوعة لمحل أو دواء أو مستخدم).
/// مفيش كيلومترات.
class PharmacyDashboardScreen extends StatefulWidget {
  /// '': عادي | 'error': حالة الخطأ | 'empty': قوائم فاضية.
  final String demoState;
  const PharmacyDashboardScreen({super.key, this.demoState = ''});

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
  List<dynamic> _liveDeliveries = [];
  List<dynamic> _liveRequests = [];
  bool _pdEnabled = false; // main: الزر يظهر فقط لو المفتاح العام ومفتاح الصيدلية مفعّلان معًا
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

  int? _replyingIndex;
  final _replyController = TextEditingController();
  final Map<int, String> _replies = {};

  String? _offeringRxId;
  final _offerController = TextEditingController();
  final Map<String, int> _offers = {};

  // ---- سوق الصيدليات (الرواكد): بيع بخصم بين الصيدليات المعتمدة فقط ----
  bool _xLoaded = false;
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

  static const _demoStock = <_StockItem>[
    (name: 'بانادول 500 مجم', unit: 'علبة', count: 24),
    (name: 'أوجمنتين 625 مجم', unit: 'علبة', count: 12),
    (name: 'فيتامين سي 1000', unit: 'علبة', count: 30),
    (name: 'محلول ملح 0.9%', unit: 'زجاجة', count: 45),
    (name: 'كريم مرطب', unit: 'عبوة', count: 8),
  ];

  static const _demoInquiries = <_Inquiry>[
    (
      name: 'أم أحمد',
      question: 'هل بانادول 500 متوفر عندكم؟',
      time: 'منذ 10 دقائق',
    ),
    (
      name: 'محمد علي',
      question: 'عندكم أملوديبين 5 مجم للضغط؟',
      time: 'منذ ساعة',
    ),
    (
      name: 'سارة',
      question: 'فيتامين سي 1000 متوفر؟',
      time: 'منذ ساعتين',
    ),
  ];

  static const _demoRxs = <_Rx>[
    (
      id: 'R-101',
      area: 'مدينة نصر',
      meds: ['بانادول 500 ×2', 'أوجمنتين 625 ×1'],
    ),
    (
      id: 'R-102',
      area: 'المعادي',
      meds: ['فيتامين سي 1000 ×1', 'محلول ملح ×2'],
    ),
  ];

  static const _demoDeliveries = <_Delivery>[
    (id: 'D-301', area: 'المعادي', status: OrderStatus.accepted, fee: 25),
    (id: 'D-302', area: 'الدقي', status: OrderStatus.ready, fee: 20),
    (id: 'D-303', area: 'مدينة نصر', status: OrderStatus.picked, fee: 25),
  ];

  @override
  void initState() {
    super.initState();
    _load();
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

  /// تحميل اللوحة: حي لو المستخدم مسجل دخول، وإلا ديمو.
  void _load() {
    if (widget.demoState.isNotEmpty || !live.active) {
      _loadDemo();
      return;
    }
    setState(() {
      _loading = true;
      _loadError = false;
    });
    final c = live.client;
    Future.wait([
      c.providerInquiries(),
      c.providerPrescriptions(),
      c.providerDeliveries(),
      c.providerStockList().catchError((_) => <dynamic>[]),
      c.providerDeliveryRequests()
          .then((m) => [m['enabled'] == true, (m['items'] as List?) ?? const []])
          .catchError((_) => <dynamic>[false, const []]),
    ]).then((r) {
      if (!mounted) return;
      setState(() {
        _setStockFromServer(r[3]);
        _liveMode = true;
        // قرار الـ user: الصيدلية اللي ردّت على استفسار مش بتشوفه تاني.
        _liveInquiries =
            r[0].where((q) => (q as Map)['my_status'] == null).toList();
        _liveRxs = r[1];
        _liveDeliveries = r[2];
        _pdEnabled = (r[4] as List)[0] == true;
        _liveRequests = (r[4] as List)[1] as List;
        _loading = false;
        _firstLoad = false;
      });
    }).catchError((e) {
      if (!mounted) return;
      if (e is api.ApiError &&
          (e.status == 401 || e.status == 403 || e.status == 404)) {
        // مش صيدلية معتمدة → عرض تجريبي بملاحظة صادقة.
        setState(() {
          _liveMode = false;
          _liveNote =
              'الحساب ده مش مسجل كصيدلية معتمدة — اللوحة بتعرض بيانات تجريبية.';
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
    try {
      final r = await Future.wait([
        c.providerInquiries().catchError((_) => <dynamic>[]),
        c.providerPrescriptions().catchError((_) => <dynamic>[]),
        c.providerDeliveries().catchError((_) => <dynamic>[]),
        c.providerStockList().catchError((_) => <dynamic>[]),
        c.providerDeliveryRequests()
            .then((m) => [m['enabled'] == true, (m['items'] as List?) ?? const []])
            .catchError((_) => <dynamic>[false, const []]),
      ]);
      if (!mounted) return;
      setState(() {
        _setStockFromServer(r[3]);
        _liveInquiries =
            r[0].where((q) => (q as Map)['my_status'] == null).toList();
        _liveRxs = r[1];
        _liveDeliveries = r[2];
        _pdEnabled = (r[4] as List)[0] == true;
        _liveRequests = (r[4] as List)[1] as List;
      });
    } catch (_) {}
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
    if (diff < 3600) return 'منذ ${diff ~/ 60} دقيقة';
    if (diff < 86400) return 'منذ ${diff ~/ 3600} ساعة';
    return 'منذ ${diff ~/ 86400} يوم';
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

  /// تحميل الديمو: تحميل قصير، ثم محتوى — أو خطأ في أول تحميل لو
  /// demoState == 'error' (زرار إعادة المحاولة بيحمل المحتوى عادي)، أو
  /// قوائم فاضية لو demoState == 'empty'.
  void _loadDemo() {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (widget.demoState == 'error' && _firstLoad) {
          _loadError = true;
        } else if (widget.demoState == 'empty' && _firstLoad) {
          _stock = <_StockItem>[];
          _inquiries = <_Inquiry>[];
          _rxs = <_Rx>[];
          _deliveries = <_Delivery>[];
        } else {
          _restoreDemoLists(silent: true);
        }
        _firstLoad = false;
      });
    });
  }

  void _restoreDemoLists({bool silent = false}) {
    setState(() {
      _stock = List.of(_demoStock);
      _inquiries = List.of(_demoInquiries);
      _rxs = List.of(_demoRxs);
      _deliveries = List.of(_demoDeliveries);
    });
    if (!silent) showAppSnack(context, 'تم تحديث البيانات — تجريبي');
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
    showAppSnack(context, 'تم إرسال الرد — تجريبي');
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
    showAppSnack(context, 'تم إرسال العرض — تجريبي');
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PageScaffold(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            PageHeader(
              title: 'لوحة الصيدلية',
              subtitle: _liveMode
                  ? (live.userName ?? 'صيدليتك')
                  : 'صيدلية النور • مدينة نصر',
              action: _liveMode ? null : const DemoBadge(),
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
                    if (!_liveMode) ...[
                      Text(
                        'للتجربة: أضف ?demo=error للرابط لعرض حالة الخطأ، و?demo=empty للقوائم الفاضية.',
                        style: caption,
                      ),
                      const SizedBox(height: 16),
                    ] else
                      const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                            child: _tabButton(
                                0, 'مخزون', Icons.inventory_2_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(
                                1, 'استفسارات', Icons.help_outline)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(2, 'روشتات',
                                Icons.description_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(3, 'توصيلات',
                                Icons.local_shipping_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(
                                4, 'السوق', Icons.swap_horiz)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_tab == 0) _stockTab(),
                    if (_tab == 1) _inquiriesTab(),
                    if (_tab == 2) _rxTab(),
                    if (_tab == 3) _deliveriesTab(),
                    if (_tab == 4) _exchangeTab(),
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
              Switch(
                value: _deliveryOpen,
                activeThumbColor: AppColors.green,
                // في الوضع الحي الأدمن هو اللي بيفتح التوصيل (مفيش endpoint
                // للصيدلية نفسها) — فالسويتش معطّل.
                onChanged: _liveMode
                    ? null
                    : (v) {
                        setState(() => _deliveryOpen = v);
                        showAppSnack(
                            context,
                            v
                                ? 'التوصيل اتفتح لمحلك — تجريبي'
                                : 'التوصيل اتقفل لمحلك — تجريبي');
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

  Widget _tabButton(int index, String label, IconData icon) {
    final selected = _tab == index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() => _tab = index);
          if (index == 4 && !_xLoaded) _loadExchange();
        },
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : Colors.white,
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
            ],
          ),
        ),
      ),
    );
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
        Text('الكمية تجريبية — التحديث مش بيتبعت للسيرفر.', style: caption),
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
                          weight: FontWeight.w900, color: AppColors.navy)),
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
                      child: Text('ردك: $replied', style: bodyBold),
                    ),
                  ] else if (replying) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _replyController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'اكتب ردك...',
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.line),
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
    if (_liveMode) return _liveRxTab();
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
                              Text('روشتة ${rx.id}', style: titleSm)),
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
                      child: Text('تم إرسال العرض: $offered ج',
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
                        hintText: 'اكتب سعر العرض (ج)',
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.line),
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
                          Text('توصيلة ${d.id}', style: titleSm),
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
                        Text('الأجرة: ${d.fee} ج', style: caption),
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
                  hintText: 'اسم الدواء',
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _stockPriceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: 'السعر (ج)',
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line),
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
                          Text('$price ج', style: caption),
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
                        'ردك: ${_respStatusLabel('$myStatus')}'
                        '${q['my_price'] != null ? ' — ${(q['my_price'] as num).round()} ج' : ''}',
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
                          hintText: 'السعر (ج) — مطلوب عند تأكيد التوفر',
                          hintStyle: caption,
                          filled: true,
                          fillColor: AppColors.bg,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: AppColors.line),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                    TextField(
                      controller: _replyController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'ملاحظة للعميل (اختياري)',
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.line),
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

  /// تبويب الروشتات الحي: /provider/prescriptions + رد بعرض سعر.
  Widget _liveRxTab() {
    if (_liveRxs.isEmpty) {
      return _emptyCard(
        'مفيش روشتات لسه',
        'روشتات العملاء اللي محتاجة عرض سعر هتظهر هنا.',
        _refreshLive,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'روشتات بانتظار عرض سعر'),
        const SizedBox(height: 12),
        ..._liveRxs.map((raw) {
          final rx = raw as Map;
          final id = (rx['id'] as num?)?.toInt() ?? 0;
          final key = '$id';
          final myStatus = rx['my_status'];
          final offering = _offeringRxId == key;
          final items = (rx['requested_items'] as List?) ?? const [];
          final images = (rx['images'] as List?) ?? const [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text('روشتة #$id', style: titleSm)),
                      Text(_ago(rx['created_at']), style: caption),
                    ],
                  ),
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
                        'الروشتة صورة (${images.length}) — افتحها من التطبيق الرئيسي.',
                        style: caption),
                  if (rx['claim_expires_at'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                        'الروشتة محجوزة ليك لفترة محدودة — رد قبل انتهاء المهلة.',
                        style: t(12,
                            weight: FontWeight.w700,
                            color: AppColors.orange)),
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
                        'ردك: ${_respStatusLabel('$myStatus')}'
                        '${rx['my_price'] != null ? ' — ${(rx['my_price'] as num).round()} ج' : ''}'
                        '${rx['my_review'] != null && rx['my_review'] != 'approved' ? ' (قيد مراجعة الإدارة)' : ''}',
                        style: bodyBold,
                      ),
                    ),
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
                                          if (mounted) showAppSnack(context, 'اتحجز الصنف للعميل ${api.LaqinoApi.kRxReserveHours} ساعة');
                                        }),
                                style: FilledButton.styleFrom(backgroundColor: AppColors.green),
                                child: Text('احجز الصنف للعميل (${api.LaqinoApi.kRxReserveHours} ساعة)',
                                    style: t(13, weight: FontWeight.w800, color: Colors.white)),
                              ),
                      ),
                    ],
                  ] else if (offering) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: _offerController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly
                      ],
                      decoration: InputDecoration(
                        hintText: 'اكتب سعر العرض (ج)',
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.line),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _replyController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'ملاحظة للعميل (اختياري)',
                        hintStyle: caption,
                        filled: true,
                        fillColor: AppColors.bg,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide:
                              const BorderSide(color: AppColors.line),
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
                                final v = int.tryParse(
                                        _offerController.text.trim()) ??
                                    0;
                                if (v <= 0) {
                                  showAppSnack(context,
                                      'اكتب سعر عرض صحيح أكبر من صفر');
                                  return;
                                }
                                final note = _replyController.text.trim();
                                _runLive(() async {
                                  await live.client
                                      .providerPrescriptionRespond(
                                    id,
                                    status: 'available',
                                    price: v.toDouble(),
                                    note: note.isEmpty ? null : note,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _offeringRxId = null;
                                      _offerController.clear();
                                      _replyController.clear();
                                    });
                                    showAppSnack(context, 'اتبعت العرض');
                                  }
                                  await _refreshLive();
                                });
                              },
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
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: _actionBusy
                            ? null
                            : () => _runLive(() async {
                                  await live.client
                                      .providerPrescriptionRespond(
                                    id,
                                    status: 'unavailable',
                                  );
                                  if (mounted) {
                                    setState(() => _offeringRxId = null);
                                    showAppSnack(
                                        context, 'اتسجل إنها غير متوفرة');
                                  }
                                  await _refreshLive();
                                }),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.red),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text('غير متوفر عندي',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: AppColors.red)),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => setState(() {
                          _offeringRxId = key;
                          _offerController.clear();
                          _replyController.clear();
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

  /// تبويب التوصيلات الحي: /provider/deliveries.
  /// زر «اطلب مندوب» — نفس منطق provider_delivery في main: ضغطة واحدة، عنوان التسليم مطلوب.
  Future<void> _requestCourier() async {
    final addr = TextEditingController();
    final phone = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اطلب مندوب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: addr,
            decoration: const InputDecoration(
                hintText: 'عنوان التسليم (مطلوب)'),
          ),
          TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            decoration:
                const InputDecoration(hintText: 'رقم العميل (اختياري)'),
          ),
          TextField(
            controller: price,
            keyboardType: TextInputType.number,
            decoration:
                const InputDecoration(hintText: 'سعر الطلب (اختياري)'),
          ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('اطلب')),
        ],
      ),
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

  Widget _liveDeliveriesTab() {
    final requestButton = Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 46,
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: _actionBusy ? null : _requestCourier,
          icon: const Icon(Icons.add_road_outlined, size: 20),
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
        if (_pdEnabled) requestButton,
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
                          child: Text('طلب مندوب #$id', style: titleSm),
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
                      Text('المندوب: $courier',
                          key: Key('pd_courier_$id'), style: caption),
                    if (acc.isNotEmpty || del.isNotEmpty)
                      Text([
                        if (acc.isNotEmpty) 'قبول $acc',
                        if (pick.isNotEmpty) 'استلام $pick',
                        if (del.isNotEmpty) 'تسليم $del',
                      ].join(' · '),
                          key: Key('pd_times_$id'), style: caption),
                    if (price != null)
                      Text('سعر الطلب: ${(price as num).round()} ج',
                          style: caption),
                    if (note != null && '$note'.trim().isNotEmpty)
                      Text('ملاحظة: $note', style: caption),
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
                : 'طلب من روشتة #${d['source_id'] ?? ''}';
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
                          Text('توصيلة #$orderId', style: titleSm),
                          const SizedBox(height: 2),
                          Text(src, style: caption),
                          if (courier != null)
                            Text('المندوب: $courier', style: caption),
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
          const Icon(Icons.inbox_outlined, color: AppColors.muted, size: 40),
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
      final r = await Future.wait([
        live.client.exchangeBoard(q: q),
        live.client.exchangeMine(),
        live.client.exchangeReservations(),
      ]);
      if (!mounted) return;
      setState(() {
        _xBoard = ((r[0] as Map)['items'] as List?) ?? [];
        _xMine = r[1] as List;
        _xRes = r[2] as List;
        _xLoaded = true;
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
      builder: (ctx) => AlertDialog(
        title: Text('بلاغ على الإعلان', style: titleSm),
        content: TextField(
          controller: ctrl,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'سبب البلاغ؟'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('إرسال')),
        ],
      ),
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
      child: Image.network(
        live.client.exchangeImageUrl(dealId, fileId),
        width: 52,
        height: 52,
        fit: BoxFit.cover,
        headers: {'Authorization': 'Bearer ${live.client.token}'},
        errorBuilder: (_, __, ___) => Container(
          width: 52,
          height: 52,
          color: AppColors.bg,
          child: const Icon(Icons.image_outlined, color: AppColors.muted),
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
            'الكمية: ${d['qty']} · الصلاحية: ${d['expiry_date']} · خصم $disc%',
            style: caption,
          ),
          const SizedBox(height: 4),
          Text(
            '${price.toStringAsFixed(0)} ج بدل ${orig.toStringAsFixed(0)} ج',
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
              child: Text('سبب الرفض: ${d['reject_reason']}',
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
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _actionBusy ? null : () => _xReport(d),
                    child: const Text('بلاغ'),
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
                    child: const Text('تأكيد البيع'),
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
            const Icon(Icons.swap_horiz, color: AppColors.muted, size: 40),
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
                      icon: const Icon(Icons.add_photo_alternate_outlined,
                          size: 18),
                      label: Text(_xUploading
                          ? 'بيترفع...'
                          : 'صور (${_xImageIds.length}/3)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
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
                  hintText: 'ابحث في السوق',
                  hintStyle: caption,
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.line),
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
              icon: const Icon(Icons.refresh, color: AppColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const SectionHeader(title: 'السوق'),
        const SizedBox(height: 8),
        if (_xBoard.isEmpty)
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
        hintText: hint,
        hintStyle: caption,
        filled: true,
        fillColor: AppColors.bg,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.line),
        ),
      ),
    );
  }
}
