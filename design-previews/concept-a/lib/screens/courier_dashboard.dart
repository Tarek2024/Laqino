import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';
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
  /// '': عادي | 'error': حالة الخطأ | 'empty': قوائم فاضية.
  final String demoState;
  const CourierDashboardScreen({super.key, this.demoState = ''});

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

class _CourierDashboardScreenState extends State<CourierDashboardScreen> {
  bool _loading = true;
  bool _loadError = false;
  bool _firstLoad = true;
  bool _online = true;
  int _tab = 0; // 0 = متاح، 1 = طلبي الحالي، 2 = المحفظة

  List<_AvailOrder> _available = [];
  _AvailOrder? _current;
  OrderStatus _currentStatus = OrderStatus.accepted;
  String? _lastDeliveredId;

  // مسار الأجرة: none → waiting → approved.
  final _fareController = TextEditingController();
  String _fareState = 'none';
  int _fareValue = 0;

  // كود التسليم (إجباري قبل «تم التسليم»).
  final _codeController = TextEditingController();
  String? _codeError;

  // المحفظة (تجريبي).
  int _balance = 1250;
  final _topupController = TextEditingController();
  List<(String, int, bool)> _txns = [
    ('أجرة توصيل طلب #4821', 25, true),
    ('أجرة توصيل طلب #4819', 25, true),
    ('سحب رصيد', -100, false),
    ('أجرة توصيل طلب #4815', 20, true),
  ];

  static const _demoAvailable = <_AvailOrder>[
    (
      id: '#4822',
      shop: 'بيتزا كينج',
      items: 'مارجريتا + فطير مشكل',
      value: 150,
      address: 'مدينة نصر – شارع عباس العقاد',
    ),
    (
      id: '#4823',
      shop: 'كبابجي الحاتي',
      items: 'كباب مشكل + رز',
      value: 210,
      address: 'مدينة نصر – شارع مكرم عبيد',
    ),
    (
      id: '#4824',
      shop: 'برجر هاوس',
      items: 'برجر دبل + بطاطس',
      value: 130,
      address: 'مصر الجديدة – شارع روكسي',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _loadDemo();
  }

  @override
  void dispose() {
    _fareController.dispose();
    _codeController.dispose();
    _topupController.dispose();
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
        } else {
          _available = widget.demoState == 'empty' && _firstLoad
              ? <_AvailOrder>[]
              : List.of(_demoAvailable);
        }
        _firstLoad = false;
      });
    });
  }

  void _restoreDemoLists() {
    setState(() => _available = List.of(_demoAvailable));
    showAppSnack(context, 'تم تحديث البيانات — تجريبي');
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
      _tab = 1;
    });
    showAppSnack(context, 'قبلت الطلب ${order.id} — تجريبي');
  }

  void _rejectOrder(_AvailOrder order) {
    setState(() => _available.remove(order));
    showAppSnack(context, 'رفضت الطلب ${order.id} — تجريبي');
  }

  void _advanceStatus() {
    setState(() {
      _currentStatus = _currentStatus == OrderStatus.accepted
          ? OrderStatus.ready
          : OrderStatus.picked;
    });
  }

  void _suggestFare() {
    final v = int.tryParse(_fareController.text.trim()) ?? 0;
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
    if (_codeController.text.trim() != DemoOrder.pickupCode) {
      setState(
          () => _codeError = 'الكود غلط — اتأكد من كود التسليم وحاول تاني');
      return;
    }
    setState(() {
      _lastDeliveredId = _current?.id;
      _current = null;
      _codeController.clear();
      _codeError = null;
    });
    showAppSnack(context, 'تم التسليم — شكرًا');
  }

  void _topUp() {
    final v = int.tryParse(_topupController.text.trim()) ?? 0;
    if (v <= 0) {
      showAppSnack(context, 'اكتب مبلغ صحيح أكبر من صفر');
      return;
    }
    setState(() {
      _balance += v;
      _txns.insert(0, ('شحن رصيد', v, true));
      _topupController.clear();
    });
    showAppSnack(context, 'تم الشحن — تجريبي');
  }

  List<(String, String, bool, bool)> _stepsFor(OrderStatus s) {
    final idx = switch (s) {
      OrderStatus.accepted => 0,
      OrderStatus.ready => 1,
      OrderStatus.picked => 2,
      _ => 0,
    };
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

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PageScaffold(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            PageHeader(
              title: 'لوحة الدليفري',
              subtitle: '${DemoOrder.captainName} • مندوب',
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
                    _identityCard(),
                    const SizedBox(height: 12),
                    _onlineCard(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _statBox('12', 'طلب اليوم'),
                        const SizedBox(width: 10),
                        _statBox('340 ج', 'أرباح اليوم'),
                      ],
                    ),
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
                    const SizedBox(height: 16),
                    if (_tab == 0) _availableTab(),
                    if (_tab == 1) _currentTab(),
                    if (_tab == 2) _walletTab(),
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
            child: Center(
              child: Text(DemoOrder.captainFirstName.characters.first,
                  style:
                      t(26, weight: FontWeight.w900, color: Colors.white)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(DemoOrder.captainName, style: titleSm),
                const SizedBox(height: 2),
                // التقييم بالنجوم مسموح للمندوب بس (تقييمه هو).
                Row(
                  children: [
                    const Icon(Icons.star, color: AppColors.amber, size: 16),
                    const SizedBox(width: 4),
                    Text('4.9 • 86 تقييم',
                        style: t(12,
                            weight: FontWeight.w700, color: AppColors.ink)),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(
            height: 38,
            child: OutlinedButton(
              onPressed: () =>
                  showAppSnack(context, 'تغيير الصورة من إعدادات الحساب — تجريبي'),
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
                  setState(() => _online = v);
                  showAppSnack(
                      context,
                      v
                          ? 'أنت متاح دلوقتي — تجريبي'
                          : 'أنت مش متاح — تجريبي');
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
        ],
      ),
    );
  }

  Widget _statBox(String value, String label) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.line),
        ),
        child: Column(
          children: [
            Text(value,
                style:
                    t(20, weight: FontWeight.w900, color: AppColors.navy)),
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

  Widget _availableTab() {
    if (!_online) {
      return AppCard(
        child: Column(
          children: [
            const Icon(Icons.pause_circle_outlined,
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
                        Text('طلب ${o.id}',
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
                        const Icon(Icons.location_on_outlined,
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

  Widget _currentTab() {
    final order = _current;
    if (order == null) {
      return _emptyCard(
        'مفيش طلب حالي',
        _lastDeliveredId == null
            ? 'اقبل طلب من تبويب «متاح» عشان يظهر هنا.'
            : 'تم تسليم الطلب $_lastDeliveredId — شكرًا.',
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
                  Text('طلب ${order.id}',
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
                  const Icon(Icons.location_on_outlined,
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
          steps: _stepsFor(_currentStatus),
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

  Widget _fareCard() {
    return AppCard(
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
              controller: _fareController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                hintText: 'اكتب الأجرة المقترحة (ج)',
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
                'اقترحت أجرة $_fareValue ج — بانتظار موافقة المستخدم.',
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
                child: Text('محاكاة موافقة المستخدم (تجريبي)',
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
                      'وافق المستخدم على الأجرة $_fareValue ج.',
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
            controller: _codeController,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            onChanged: (_) => setState(() => _codeError = null),
            decoration: InputDecoration(
              hintText: 'اكتب كود التسليم (6 أرقام)',
              hintStyle: caption,
              filled: true,
              fillColor: AppColors.bg,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.line),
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
          const SizedBox(height: 6),
          Text(
            'للتجربة: كود التسليم الديمو ${DemoOrder.pickupCode}.',
            style: caption,
          ),
        ],
      ),
    );
  }

  Widget _walletTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('رصيدك', style: titleSm),
              const SizedBox(height: 4),
              priceText(_balance, size: 24, color: AppColors.navy),
              const SizedBox(height: 2),
              Text('الرصيد تجريبي — مفيش شحن حقيقي.', style: caption),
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
                  hintText: 'اكتب المبلغ (ج)',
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
                        '${txn.$3 ? '+' : '-'}${txn.$2} ج',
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

  Widget _emptyCard(String title, String sub, VoidCallback onAction,
      {String actionLabel = 'تحديث البيانات'}) {
    return AppCard(
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, color: AppColors.muted, size: 40),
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
