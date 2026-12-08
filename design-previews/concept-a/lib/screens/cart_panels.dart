import 'dart:async';

import '../polling.dart';
import '../ui.dart';
import '../i18n.dart' show AppSettings;
import 'courier_request_widgets.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../theme.dart';

/// لوحات السلة على جانب المحل والمندوب (إضافة على النظام القائم).
/// قرار المالك (10:45 ص): كل الطلبات بتمر على السلة، وطلب فيه أكتر من محل =
/// أوردر واحد بمحطات متعددة ومندوب واحد وأجرة واحدة. المسارات دي موجودة في
/// الباك اند من الأصل (cart.py) ودي واجهتها في التطبيق زي مسارات main نفسها.
/// لو مفتاح السلة مقفول على السيرفر كل النداءات ترجع 404 واللوحات تختفي.

String cartStopLabel(String s) => switch (s) {
      'new' => 'جديد',
      'accepted' => 'اتقبل',
      'ready' => 'جاهز للاستلام',
      'picked' => 'المندوب استلمه',
      'rejected' => 'اعتذر',
      _ => s,
    };

String cartOrderLabel(String s) => switch (s) {
      'searching' => 'بندوّر على مندوب',
      'assigned' => 'مندوب قبل الطلب',
      'collecting' => 'المندوب بيستلم من المحلات',
      'heading_customer' => 'المندوب في الطريق للعميل',
      'arrived' => 'المندوب عند العميل',
      'completed' => 'تم التوصيل',
      'cancelled' || 'canceled' => 'اتلغى',
      _ => s,
    };

String cartItemsSummary(List items) => items
    .whereType<Map>()
    .map((e) => '${e['qty']}× ${e['name'] ?? tr('صنف')}')
    .join(' + ');

/// أرقام الكيبورد العربي والفارسي (٤٠ / ۴۰) والفاصلة العشرية العربية (٫):
/// `double.tryParse` بيرجع null عليها، فالمندوب اللي بيكتب بأرقام عربي كان
/// الزر بيقوله «اكتب أجرة صحيحة» مهما كتب. بنحوّل للأرقام اللاتينية قبل القراءة.
String normalizeFareDigits(String raw) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  const fa = '\u06F0\u06F1\u06F2\u06F3\u06F4\u06F5\u06F6\u06F7\u06F8\u06F9';
  final out = StringBuffer();
  for (final r in raw.runes) {
    final ch = String.fromCharCode(r);
    final a = ar.indexOf(ch);
    final f = fa.indexOf(ch);
    if (a >= 0) {
      out.write(a);
    } else if (f >= 0) {
      out.write(f);
    } else if (ch == '٫') {
      out.write('.'); // فاصلة عشرية عربي
    } else if (ch == '٬') {
      out.write(','); // فاصل آلاف عربي
    } else if (ch.trim().isEmpty) {
      // مسافات: تتشال
    } else {
      out.write(ch);
    }
  }
  return out.toString();
}

/// أجرة من نص المندوب: أرقام عربي/إنجليزي، فاصلة عشرية أو فاصل آلاف.
/// «1,500» = 1500 (٣ أرقام بعد الفاصلة) | «40,5» = 40.5 | «40٫5» = 40.5.
/// أكتر من فاصل واحد (أو فاصلة ونقطة مع بعض) = نص ملخبط → null، بدل ما نقرا
/// «1,5,0» أو «1.500.000» رقم غلط. NaN و Infinity بيرجعوا null كمان.
double? parseFareText(String raw) {
  var s = normalizeFareDigits(raw).trim();
  if (s.isEmpty) return null;
  final commas = ','.allMatches(s).length;
  final dots = '.'.allMatches(s).length;
  if (commas + dots > 1) return null;
  if (commas == 1) {
    final parts = s.split(',');
    s = parts[1].length == 3 ? parts.join('') : '${parts[0]}.${parts[1]}';
  }
  final v = double.tryParse(s);
  if (v == null || !v.isFinite) return null;
  return v;
}

/// الوقت الباقي للمندوب عشان يرد على الأجرة المعدّلة (السيرفر بيسجّل expires_at).
String _counterLeftLabel(int expiresAt) {
  final left = expiresAt - DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (left <= 0) return 'خلص وقت الرد على الأجرة';
  if (left < 60) return 'باقي أقل من دقيقة ترد';
  return trArgs('عندك {0} دقيقة ترد على العميل', [(left + 59) ~/ 60]);
}

Widget _badge(String label, Color color) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label, style: t(12, weight: FontWeight.w800, color: color)),
    );

/// المحطات اللي تتعرض في لوحة المحل/الصيدلية. المرفوضة لأ. والمستلمة (picked)
/// بتظهر بس لما الطلب يكون ملغي: ساعتها بتبقى سجل بضاعة خرجت فعلًا (مراجعة
/// 8 ديسمبر 2026)، فبتتعرض بعلامة «ملغي» بدل ما تختفي ويمسح السجل.
List<Map> _visibleCartStops(List<Map> stops) => stops.where((s) {
      final st = '${s['status']}';
      if (st == 'rejected') return false;
      if (st == 'picked') return '${s['order_status']}' == 'cancelled';
      return true;
    }).toList();

/// شريط «ملغي» + سطر التوضيح لمحطة استلمها المندوب على طلب اتلغى.
Widget _cancelledOrderNote() => Padding(
      padding: const EdgeInsets.only(top: 8),
      // بادج inline في أول السطر (يمين في RTL) والنص الرمادي يكمّل بعده؛ لو
      // المساحة ضيقة النص ينزل تحته محاذي لليمين — مفيش إطار ولا خلفية مدوّرة
      // عشان مايقراش كأنه خانة إدخال (مراجعة 8 ديسمبر 2026).
      child: RichText(
        textDirection: AppSettings.instance.direction,
        textAlign: TextAlign.start,
        text: TextSpan(
          style: caption,
          children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: _badge('ملغي', const Color(0xFFB42318)),
            ),
          ),
            TextSpan(
                text: tr(
                    'الطلب اتلغى بعد ما المندوب استلم الجزء ده — السجل محفوظ عندك للمحاسبة')),
          ],
        ),
      ),
    );

Widget _action(String label, Color color, VoidCallback? onTap) => SizedBox(
      height: 42,
      width: double.infinity,
      child: FilledButton(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(label, style: t(13, weight: FontWeight.w800, color: Colors.white)),
      ),
    );

/// محطات الصيدلية جوه طلبات السلة: العميل ضاف رد الصيدلية للسلة مع أكل من
/// مطاعم تانية، فالطلب واحد والمندوب واحد والأجرة واحدة. الصيدلية بتقبل ثم
/// «تم التجهيز».
/// مصدرين: الروشتات (cart_rx.py: GET /api/cart/provider/stops) وأصناف المنتجات
/// (cart_products.py: GET /api/cart/pharmacy/stops). كل مصدر بأزراره، والكارت
/// بشكل كارت المحل عند المطعم — نفس الحالات ونفس المهلة.
class PharmacyCartStopsSection extends StatefulWidget {
  const PharmacyCartStopsSection({super.key});
  @override
  State<PharmacyCartStopsSection> createState() => _PharmacyCartStopsSectionState();
}

class _PharmacyCartStopsSectionState extends State<PharmacyCartStopsSection> {
  List<Map> _stops = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!live.active) return;
    try {
      // المصدرين مع بعض: روشتة + أصناف منتجات. فشل واحد ما يمنعش التاني.
      final both = await Future.wait<List>([
        live.client.cartProviderStops().catchError((_) => const <Map>[]),
        live.client.cartPharmacyStops().catchError((_) => const <Map>[]),
      ]);
      final rows = <Map>[
        ...both[0].whereType<Map>().map((m) => {...m, '_src': 'rx'}),
        ...both[1].whereType<Map>().map((m) => {...m, '_src': 'product'}),
      ];
      if (mounted) setState(() => _stops = rows);
    } catch (_) {
      // مفتاح سلة الروشتات مقفول أو السيرفر مش متاح: مفيش قسم، وروشتات main زي ما هي.
      if (mounted && _stops.isNotEmpty) setState(() => _stops = const []);
    }
  }

  /// رفض محطة منتجات: تأكيد + سبب قبل الرفض (نفس نمط رفض المندوب في _reject).
  /// الرفض بيعدّل إجمالي الطلب والمحطة بتختفي من القايمة، فمفيش تراجع — عشان
  /// كده بنسأل الأول والسبب بيتبعت للسيرفر (cart_products.py بيقبله).
  Future<void> _rejectProductStop(int stopId) async {
    final ctl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('ph_stop_reject_dialog'),
        title: Text(tr('رفض محطة الصيدلية')),
        content: TextField(
          key: const Key('ph_stop_reject_reason'),
          controller: ctl,
          autofocus: true,
          maxLines: 2,
          decoration: InputDecoration(hintText: tr('سبب الرفض (بيتسجل مع الطلب)')),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(), child: Text(tr('رجوع'))),
          FilledButton(
              key: const Key('ph_stop_reject_ok'),
              onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: Text(tr('ارفض'))),
        ],
      ),
    );
    if (reason == null) return; // رجع: مفيش رفض
    await _act(stopId, 'reject', src: 'product', reason: reason);
  }

  Future<void> _act(int stopId, String act, {String src = 'rx', String? reason}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // كل مصدر على مساره: روشتة → provider/stops، منتجات → pharmacy/stops
      if (src == 'product') {
        await live.client.cartPharmacyStopAct(stopId, act, reason: reason);
      } else {
        await live.client.cartProviderStopAct(stopId, act, reason: reason);
      }
      if (mounted) {
        showAppSnack(
            context,
            act == 'accept' ? 'قبلت محطة الصيدلية' : act == 'ready' ? 'المحطة جاهزة للاستلام' : 'اعتذرت عن المحطة',
            icon: Icons.check_circle_outline);
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final rows = _visibleCartStops(_stops);
    if (rows.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'طلبات السلة'),
        const SizedBox(height: 4),
        Text('رد روشتة العميل دخل سلة مع أصناف من محلات تانية — نفس الطلب ونفس المندوب.',
            style: caption),
        const SizedBox(height: 10),
        ...rows.map((s) {
          final stopId = (s['stop_id'] as num).toInt();
          final status = '${s['status']}';
          final items = (s['items'] as List?) ?? const [];
          final isProduct = s['_src'] == 'product';
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          isProduct
                              ? trArgs('طلب {0} • محطة {1}{2}', [s['order_id'], s['stop_id'], (s['multi'] == true) ? ' (متعدد المحلات)' : ''])
                              : trArgs('طلب {0} • روشتة {1}{2}', [s['order_id'], s['prescription_id'], s['multi'] == true ? ' (مع محلات تانية)' : '']),
                          style: titleSm)),
                  _badge(cartStopLabel(status), AppColors.orange),
                ]),
                const SizedBox(height: 4),
                Text(cartItemsSummary(items), style: body),
                const SizedBox(height: 2),
                Text(trArgs('الإجمالي: {0} ج', [s['items_total']]), style: caption),
                if ('${s['order_status']}' == 'cancelled') _cancelledOrderNote(),
                if (status == 'new') ...[
                  const SizedBox(height: 10),
                  _action('قبول المحطة', AppColors.navy,
                      _busy ? null : () => _act(stopId, 'accept', src: isProduct ? 'product' : 'rx')),
                ],
                if (status == 'accepted') ...[
                  const SizedBox(height: 10),
                  _action('تم التجهيز للاستلام', AppColors.orange,
                      _busy ? null : () => _act(stopId, 'ready', src: isProduct ? 'product' : 'rx')),
                ],
                // رفض محطة المنتجات (cart_products.py:145,154): نفس مسار reject
                // بتاع المحل/الروشتة. بيرجّع المحطة rejected وبيعدّل إجمالي
                // الطلب — دورة الطلب نفسها ما بتتلمسش من هنا.
                if (isProduct && (status == 'new' || status == 'accepted')) ...[
                  const SizedBox(height: 8),
                  _action(tr('رفض المحطة'), AppColors.red,
                      _busy ? null : () => _rejectProductStop(stopId)),
                ],
                if (status == 'ready')
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(10)),
                      child: Text('جاهز — في انتظار المندوب يستلمه', style: bodyBold),
                    ),
                  ),
              ]),
            ),
          );
        }),
        const SizedBox(height: 16),
      ],
    );
  }
}

/// محطات المحل جوه طلبات السلة (طلب واحد فيه أكتر من محل): قبول ثم تم التجهيز.
class ShopCartStopsSection extends StatefulWidget {
  final int shopId;
  const ShopCartStopsSection({super.key, required this.shopId});
  @override
  State<ShopCartStopsSection> createState() => _ShopCartStopsSectionState();
}

class _ShopCartStopsSectionState extends State<ShopCartStopsSection> {
  List<Map> _stops = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ShopCartStopsSection old) {
    super.didUpdateWidget(old);
    if (old.shopId != widget.shopId) _load();
  }

  Future<void> _load() async {
    if (!live.active || widget.shopId <= 0) return;
    try {
      final rows = await live.client.cartShopStops(widget.shopId);
      if (mounted) {
        setState(() => _stops = rows.whereType<Map>().toList());
      }
    } catch (_) {
      // مفتاح السلة مقفول أو السيرفر مش متاح: مفيش قسم سلة، وطلبات main زي ما هي.
      if (mounted && _stops.isNotEmpty) setState(() => _stops = const []);
    }
  }

  Future<void> _act(int stopId, String act) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await live.client.cartShopStopAct(widget.shopId, stopId, act);
      if (mounted) {
        showAppSnack(
            context,
            act == 'accept'
                ? 'قبلت محطة السلة'
                : act == 'ready'
                    ? 'المحطة جاهزة للاستلام'
                    : 'اعتذرت عن المحطة',
            icon: Icons.check_circle_outline);
      }
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final live_ = _visibleCartStops(_stops);
    if (live_.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'طلبات السلة'),
        const SizedBox(height: 4),
        Text('محطة بتاعتك جوه طلب واحد فيه أكتر من محل — قبول ثم «تم التجهيز للاستلام».',
            style: caption),
        const SizedBox(height: 10),
        ...live_.map((s) {
          final stopId = (s['stop_id'] as num).toInt();
          final status = '${s['status']}';
          final items = (s['items'] as List?) ?? const [];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                        child: Text(
                            trArgs('طلب {0} • محطة {1}{2}', [s['order_id'], s['stop_id'], (s['multi'] == true) ? ' (متعدد المحلات)' : '']),
                            style: titleSm)),
                    _badge(cartStopLabel(status), AppColors.orange),
                  ]),
                  const SizedBox(height: 4),
                  Text(cartItemsSummary(items), style: body),
                  const SizedBox(height: 2),
                  Text(trArgs('الإجمالي: {0} ج', [s['items_total']]), style: caption),
                if ('${s['order_status']}' == 'cancelled') _cancelledOrderNote(),
                  if (status == 'new') ...[
                    const SizedBox(height: 10),
                    _action('قبول المحطة', AppColors.navy,
                        _busy ? null : () => _act(stopId, 'accept')),
                  ],
                  if (status == 'accepted') ...[
                    const SizedBox(height: 10),
                    _action('تم التجهيز للاستلام', AppColors.orange,
                        _busy ? null : () => _act(stopId, 'ready')),
                  ],
                  if (status == 'ready')
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                            color: AppColors.cream,
                            borderRadius: BorderRadius.circular(10)),
                        child: Text('جاهز — في انتظار المندوب يستلمه', style: bodyBold),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 6),
      ],
    );
  }
}

/// طلبات السلة عند المندوب: متاحة (قبول + اقتراح أجرة) أو طلبي الحالي
/// (استلام كل محطة على حدة، ثم في الطريق، ثم وصلت، ثم كود التسليم).
class CourierCartPanel extends StatefulWidget {
  final bool mine;
  final VoidCallback? onChanged;

  /// المندوب قبل الطلب: نفس ميكانيزم التوصيل (courier_dashboard._jumpToCurrentOrder)
  /// — ينقله تاب «طلبي الحالي» ويبرز الطلب. من غير كده اللوحة بتختفي من «متاح»
  /// والمندوب مش بيلاقي حقل الأجرة.
  final ValueChanged<int>? onAccepted;

  /// الطلب اللي لازم حقل الأجرة يتفوّكس عليه بعد الانتقال (فتح الكيبورد جاهز للكتابة).
  final int? focusOrderId;
  const CourierCartPanel(
      {super.key,
      this.mine = false,
      this.onChanged,
      this.onAccepted,
      this.focusOrderId});
  @override
  State<CourierCartPanel> createState() => _CourierCartPanelState();
}

class _CourierCartPanelState extends State<CourierCartPanel> with WidgetsBindingObserver {
  bool _foreground = true;
  List<Map> _orders = const [];
  bool _busy = false;
  final Map<int, TextEditingController> _fare = {};
  final Map<int, FocusNode> _fareFocus = {};
  final Set<int> _autoFocused = {};
  final Map<int, GlobalKey> _cardKeys = {};
  final Set<int> _scrolledTo = {};
  // الأجرة اللي المندوب كتبها بنفسه: التحديث الدوري ما يمسحهاش ولا يعيد تعبئتها فوقه.
  final Set<int> _fareEdited = {};
  final Map<int, TextEditingController> _code = {};
  AdaptivePoller? _poll;
  bool _lastOk = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    // تحديث دوري متكيّف: الطلبات الجديدة تظهر من غير ما المندوب يقفل الشاشة،
    // والمؤقت بيقف لما مفيش طلب لايف وبيبطّأ بعد الأخطاء.
    _poll = AdaptivePoller(
      tick: () async {
        if (_busy) return true;
        await _load();
        return _lastOk;
      },
      // اللوحة ظاهرة = التحديث شغّال حتى لو القايمة فاضية دلوقتي، عشان الطلب
      // الجديد يظهر من غير ما المندوب يخرج ويدخل.
      hasLive: () => true,
      base: const Duration(seconds: 4),
    )..start();
    // قبول الطلب/تغيير الحالة بيوصل بوش: نحدّث فورًا مش بعد التايمر.
    ordersTick.addListener(_onTick);
    cartPanelRefresh.addListener(_onTick);
  }

  /// في الخلفية مفيش polling (حمل على السيرفر والبطارية)، وبيرجع لما التطبيق يرجع.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _load();
      _poll?.kick();
    } else {
      _poll?.pause();
    }
  }

  @override
  void didUpdateWidget(covariant CourierCartPanel old) {
    super.didUpdateWidget(old);
    // نفس الـState بيتعاد استخدامه لما اللوحة تتنقل بين «متاح» و«طلبي الحالي»:
    // من غير ده كروت الطلبات المتاحة بتظهر لحظيًا بشكل «طلبي» لحد التايمر الجاي.
    if (old.mine != widget.mine) {
      _orders = const [];
      _load();
    }
  }

  void _onTick() {
    if (!_busy && mounted && _foreground) {
      _poll?.kick(); // إشارة خارجية: المؤقت يرجع حتى لو كان واقف
      _load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ordersTick.removeListener(_onTick);
    cartPanelRefresh.removeListener(_onTick);
    _poll?.dispose();
    for (final c in _fare.values) {
      c.dispose();
    }
    for (final f in _fareFocus.values) {
      f.dispose();
    }
    for (final c in _code.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    if (!live.active) return;
    try {
      final rows = widget.mine
          ? await live.client.cartCourierMine()
          : await live.client.cartCourierAvailable();
      if (mounted) setState(() => _orders = rows.whereType<Map>().toList());
      _lastOk = true;
      if (_foreground && _hasLiveOrder()) _poll?.kick();
    } catch (_) {
      _lastOk = false;
      // خطأ شبكة مؤقت ما يفضّيش اللوحة: تفريغها كان بيفك الويدجت (ويمسح
      // نص الأجرة اللي المندوب بيكتبه) لأول رد فاشل، والطلب بيرجع في التحديث اللي بعده.
    }
  }

  /// رفض طلب سلة: تسجيل رفض للمندوب بس — الطلب يفضل «بندوّر على مندوب» لباقي المناديب.
  Future<void> _reject(int id) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('رفض طلب السلة')),
        content: Text(tr('الطلب هيتشال من قايمتك ويفضل متاح لباقي المناديب. متأكد؟')),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(tr('رجوع'))),
          FilledButton(
              key: Key('cart_reject_ok_$id'),
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.red),
              child: Text(tr('ارفض'))),
        ],
      ),
    );
    if (yes != true) return;
    await _run(() async => live.client.cartCourierReject(id), 'رفضت الطلب');
  }

  static const _done = {
    'completed',
    'cancelled',
    'canceled',
    'rejected',
    'expired',
  };

  /// فيه طلب لسه شغال على اللوحة؟ لو لأ المؤقت بيقف.
  bool _hasLiveOrder() =>
      _orders.any((o) => !_done.contains('${o['status']}'));

  /// بترجّع true لو العملية نجحت فعلاً. اللي بعدها (زي الانتقال لتاب «طلبي
  /// الحالي») لازم يتعلّق بالنتيجة: قبل كده كانت void، فقبول فاشل (409 الطلب
  /// اتاخد / 402 الرصيد) كان بينقل المندوب على تاب فاضي ويضيّع مكان الطلب.
  Future<bool> _run(Future<void> Function() f, String ok) async {
    if (_busy) return false;
    var done = false;
    setState(() => _busy = true);
    try {
      await f();
      done = true;
      if (mounted) showAppSnack(context, ok, icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    }
    await _load();
    widget.onChanged?.call();
    if (mounted) setState(() => _busy = false);
    return done;
  }

  @override
  Widget build(BuildContext context) {
    if (_orders.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(title: widget.mine ? 'طلبي من السلة' : 'طلبات سلة متاحة'),
        const SizedBox(height: 4),
        Text(
            widget.mine
                ? 'رحلة واحدة بمحطات متعددة — استلم من كل محطة، وأجرة واحدة للرحلة كلها.'
                : 'طلب فيه محطات من أكتر من محل: توصيلة واحدة وأجرة واحدة.',
            style: caption),
        const SizedBox(height: 10),
        ..._orders.map((o) {
          final id = (o['id'] as num?)?.toInt() ?? 0;
          final key = _cardKeys.putIfAbsent(id, () => GlobalKey());
          final lit = widget.focusOrderId == id;
          // إشعار طلب سلة: الشاشة بتتفتح على كارت الطلب نفسه (تمرير + إطار)
          // بدل ما تفتح من فوق والطلب يبقى تحت — نفس اللي اتعمل في التوصيل.
          if (lit && !_scrolledTo.contains(id)) {
            _scrolledTo.add(id);
            WidgetsBinding.instance.addPostFrameCallback((_) async {
              final ctx = key.currentContext;
              if (ctx != null && ctx.mounted) {
                await Scrollable.ensureVisible(ctx,
                    duration: const Duration(milliseconds: 300),
                    alignment: 0.15);
              }
            });
          }
          return Padding(
            key: key,
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
                borderColor: lit ? AppColors.orange : null,
                child: widget.mine ? _mineCard(o) : _availableCard(o)),
          );
        }),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _stopsLine(Map o) {
    final stops = ((o['stops'] as List?) ?? const []).whereType<Map>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final s in stops)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                    child: Text(trArgs('محطة {0} — {1}', [s['seq'] ?? '', s['shop_name'] ?? '']),
                        style: body)),
                _badge(cartStopLabel('${s['stop_status'] ?? 'new'}'), AppColors.navy),
              ]),
              // قرار المالك (7 ديسمبر 2026): المندوب بيرن على المحل/الصيدلية بنفسه —
              // الرقم بييجي في رد الطلب للمندوب بس (shop_phone)، والضغط بيفتح الاتصال.
              if ('${s['shop_phone'] ?? ''}'.trim().isNotEmpty)
                courierPhoneLink('${s['shop_phone']}',
                    key: Key('cart_shop_call_${s['stop_type'] ?? 'shop'}_${s['id']}')),
            ]),
          ),
      ],
    );
  }

  Widget _availableCard(Map o) {
    final id = (o['id'] as num).toInt();
    final stops = ((o['stops'] as List?) ?? const []).whereType<Map>().toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(trArgs('طلب سلة {0}', [o['id']]), style: titleSm)),
          _badge(trArgs('{0} محطة', [stops.length]), AppColors.orange),
        ]),
        const SizedBox(height: 4),
        Text(stops.map((s) => '${s['shop_name']}').join(' ← '), style: body),
        const SizedBox(height: 2),
        Text(trArgs('الأصناف: {0} ج • أجرة مرجعية: {1} ج', [o['items_total'], o['reference_fee'] ?? '—']),
            style: caption),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: _action('قبول الطلب واقتراح أجرة', AppColors.orange,
                _busy ? null : () => _accept(id)),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            height: 42,
            child: OutlinedButton(
              key: Key('cart_reject_$id'),
              onPressed: _busy ? null : () => _reject(id),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                side: BorderSide(color: AppColors.red, width: 1.5),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('رفض',
                  style: t(13, weight: FontWeight.w800, color: AppColors.red)),
            ),
          ),
        ]),
      ],
    );
  }

  /// القبول: بنسجّله ثم ننقل المندوب فورًا لتاب «طلبي الحالي» اللي فيه حقل الأجرة.
  /// قبل كده اللوحة كانت بتختفي من «متاح» والمندوب مش عارف يكتب الأجرة فين.
  Future<void> _accept(int id) async {
    final ok = await _run(() async {
      await live.client.cartCourierAccept(id);
    }, 'قبلت الطلب — اكتب الأجرة');
    // الانتقال بس لما القبول ينجح: الطلب اللي اتاخد من مندوب تاني أو الرصيد
    // مش مكفي بيرجع خطأ، والمندوب لازم يفضل مكانه في «متاح».
    if (ok && mounted) widget.onAccepted?.call(id);
  }

  Widget _mineCard(Map o) {
    final id = (o['id'] as num).toInt();
    final status = '${o['status']}';
    final fareStatus = '${o['fare_status']}';
    final stops = ((o['stops'] as List?) ?? const []).whereType<Map>().toList();
    final open = stops
        .where((s) => !['picked', 'rejected'].contains('${s['stop_status']}'))
        .toList();
    final counter = o['counter'] as Map?;
    final fareCtl = _fare.putIfAbsent(id, () => TextEditingController());
    final fareNode = _fareFocus.putIfAbsent(id, () => FocusNode());
    // بعد القبول الشاشة بتنتقل هنا: نفوّكس خانة الأجرة مرة واحدة عشان الكيبورد يفتح.
    if (widget.focusOrderId == id &&
        !_autoFocused.contains(id) &&
        (fareStatus == 'draft' || fareStatus == 'proposed')) {
      _autoFocused.add(id);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) fareNode.requestFocus();
      });
    }
    if (fareStatus == 'proposed' &&
        fareCtl.text.isEmpty &&
        !_fareEdited.contains(id) &&
        o['fee'] != null) {
      fareCtl.text = '${(o['fee'] as num).round()}';
    }
    final codeCtl = _code.putIfAbsent(id, () => TextEditingController());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(trArgs('طلب سلة {0}', [id]), style: titleSm)),
          _badge(cartOrderLabel(status), AppColors.orange),
        ]),
        const SizedBox(height: 6),
        _stopsLine(o),
        const SizedBox(height: 4),
        Text(trArgs('الأصناف: {0} ج', [o['items_total']]), style: caption),
        if (fareStatus == 'approved')
          Text(trArgs('الأجرة المتفق عليها: {0} ج', [o['fee']]), style: bodyBold)
        else if (fareStatus == 'draft' || fareStatus == 'proposed') ...[
          const SizedBox(height: 8),
          // نقطة 6 من ملاحظاته: المندوب يقدر يعدّل الأجرة اللي اقترحها قبل ما
          // العميل يوافق. السيرفر بيسمح بده أصلًا (fare_status IN draft/proposed).
          if (fareStatus == 'proposed')
            Text(
                trArgs('أجرتك الحالية: {0} ج — العميل لسه ما وافقش، تقدر تعدّلها من تحت.', [o['fee']]),
                style: caption),
          if (fareStatus == 'proposed') const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: TextField(
                key: Key('cart_fare_$id'),
                controller: fareCtl,
                focusNode: fareNode,
                keyboardType: const TextInputType.numberWithOptions(
                    decimal: true, signed: false),
                textInputAction: TextInputAction.done,
                onChanged: (_) => _fareEdited.add(id),
                decoration: InputDecoration(
                  labelText: tr('أجرة التوصيل للرحلة'),
                  hintText: tr('مثال: 40'),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              height: 44,
              child: FilledButton(
                onPressed: _busy
                    ? null
                    : () {
                        final fee = parseFareText(fareCtl.text);
                        if (fee == null || !fee.isFinite || fee <= 0) {
                          showAppSnack(context, 'اكتب أجرة صحيحة',
                              icon: Icons.info_outline);
                          return;
                        }
                        _run(() async => live.client.cartCourierFare(id, fee),
                            'اقترحت الأجرة — العميل بيراجعها');
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.orange,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: Text(fareStatus == 'proposed' ? 'عدّل' : 'اقترح',
                    style: t(13, weight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ]),
        ],
        if (counter != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
                color: AppColors.cream, borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(trArgs('العميل عدّل الأجرة إلى {0} ج', [counter['amount'] is num ? (counter['amount'] as num).round() : counter['amount']]), style: bodyBold),
              if ((counter['expires_at'] as num?) != null) ...[
                const SizedBox(height: 2),
                Text(
                    _counterLeftLabel(
                        (counter['expires_at'] as num).toInt()),
                    key: const Key('cart_counter_left'),
                    style: t(12, color: AppColors.muted)),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                    child: _action('اقبل', AppColors.green,
                        _busy ? null : () => _run(() async => live.client.cartCourierCounterRespond(id, true), 'قبلت الأجرة الجديدة'))),
                const SizedBox(width: 8),
                Expanded(
                    child: _action('اعتذر', AppColors.red,
                        _busy ? null : () => _run(() async => live.client.cartCourierCounterRespond(id, false), 'اعتذرت عن الطلب'))),
              ]),
            ]),
          ),
        ],
        if (fareStatus == 'approved') ...[
          const SizedBox(height: 8),
          ...open.map((s) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _action(
                    trArgs('استلمت من {0} (محطة {1})', [s['shop_name'], s['seq']]),
                    AppColors.navy,
                    _busy
                        ? null
                        : () => _run(
                            () async {
                              // المحل والصيدلية ليهم نفس الـid في جدولين مختلفين:
                              // لازم الـendpoint حسب نوع المحطة.
                              final sid = (s['id'] as num).toInt();
                              switch ('${s['stop_type'] ?? 'shop'}') {
                                case 'pharmacy':
                                  await live.client.cartCourierRxPicked(id, sid);
                                case 'pharmacy_product':
                                  await live.client.cartCourierProductPicked(id, sid);
                                default:
                                  await live.client.cartCourierPicked(id, sid);
                              }
                            },
                            'سجّلت استلام المحطة')),
              )),
          if (status == 'collecting' && open.isEmpty)
            _action('في الطريق للعميل', AppColors.orange,
                _busy ? null : () => _run(() async => live.client.cartCourierAdvance(id, 'heading_customer'), 'في الطريق للعميل')),
          if (status == 'heading_customer')
            _action('وصلت عند العميل', AppColors.orange,
                _busy ? null : () => _run(() async => live.client.cartCourierAdvance(id, 'arrived'), 'وصلت عند العميل')),
          if (status == 'arrived') ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  key: Key('cart_code_$id'),
                  controller: codeCtl,
                  keyboardType: TextInputType.number,
                  inputFormatters: const [DigitsOnlyFormatter()],
                  decoration: InputDecoration(
                    labelText: tr('كود التسليم'),
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                height: 44,
                child: FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () async => live.client.cartCourierHandover(
                              id, normalizeDigits(codeCtl.text.trim())),
                          'تم تسليم الطلب'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.green,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('تم التسليم',
                      style: t(13, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ]),
          ],
        ],
        if (status == 'assigned' && fareStatus != 'approved')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _action('اعتذر عن الطلب', AppColors.red,
                _busy ? null : () => _run(() async => live.client.cartCourierRelease(id), 'اعتذرت عن الطلب')),
          ),
      ],
    );
  }
}
