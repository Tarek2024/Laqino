import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  int _tab = 0; // 0 = مخزون، 1 = استفسارات، 2 = روشتات، 3 = توصيلات

  // ---- وضع الربط الحي (a8 phase 2) ----
  bool _liveMode = false;
  bool _actionBusy = false;
  String? _liveNote;
  List<dynamic> _liveInquiries = [];
  List<dynamic> _liveRxs = [];
  List<dynamic> _liveDeliveries = [];
  // مخزون الجلسة: مفيش endpoint بيرجع قائمة مخزون الصيدلية من السيرفر،
  // فاللوحة بتحتفظ بالأصناف اللي اتضافت في الجلسة دي وبتقول كده بصراحة.
  final List<Map<String, dynamic>> _liveStock = [];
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
    ]).then((r) {
      if (!mounted) return;
      setState(() {
        _liveMode = true;
        // قرار الـ user: الصيدلية اللي ردّت على استفسار مش بتشوفه تاني.
        _liveInquiries =
            r[0].where((q) => (q as Map)['my_status'] == null).toList();
        _liveRxs = r[1];
        _liveDeliveries = r[2];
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

  Future<void> _refreshLive() async {
    if (!_liveMode) return;
    final c = live.client;
    try {
      final r = await Future.wait([
        c.providerInquiries(),
        c.providerPrescriptions(),
        c.providerDeliveries(),
      ]);
      if (!mounted) return;
      setState(() {
        _liveInquiries =
            r[0].where((q) => (q as Map)['my_status'] == null).toList();
        _liveRxs = r[1];
        _liveDeliveries = r[2];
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
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_tab == 0) _stockTab(),
                    if (_tab == 1) _inquiriesTab(),
                    if (_tab == 2) _rxTab(),
                    if (_tab == 3) _deliveriesTab(),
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
        onTap: () => setState(() => _tab = index),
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
            'مفيش أصناف اتضافت في الجلسة دي',
            'أضف صنف من الفورم فوق وهيظهر هنا.',
            _refreshLive,
          )
        else ...[
          const SectionHeader(title: 'أصناف الجلسة دي'),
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
  Widget _liveDeliveriesTab() {
    if (_liveDeliveries.isEmpty) {
      return _emptyCard(
        'مفيش توصيلات لسه',
        'توصيلات الصيدلية هتظهر هنا.',
        _refreshLive,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'توصيلات الصيدلية'),
        const SizedBox(height: 12),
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
}
