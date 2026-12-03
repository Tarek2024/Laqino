import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data.dart';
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
    _loadDemo();
  }

  @override
  void dispose() {
    _replyController.dispose();
    _offerController.dispose();
    super.dispose();
  }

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
              subtitle: 'صيدلية النور • مدينة نصر',
              action: const DemoBadge(),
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
                      Text('اتأكد من الاتصال وحاول تاني — تجريبي',
                          style: caption),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 48,
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _loadDemo,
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
                    _deliveryStateCard(),
                    const SizedBox(height: 8),
                    Text(
                      'للتجربة: أضف ?demo=error للرابط لعرض حالة الخطأ، و?demo=empty للقوائم الفاضية.',
                      style: caption,
                    ),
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
                onChanged: (v) {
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
