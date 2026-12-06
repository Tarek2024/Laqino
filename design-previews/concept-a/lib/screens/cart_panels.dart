import 'dart:async';

import '../polling.dart';
import '../ui.dart';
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
/// «تم التجهيز». نفس مسارات cart_rx.py (GET /api/cart/provider/stops).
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
      final rows = await live.client.cartProviderStops();
      if (mounted) setState(() => _stops = rows.whereType<Map>().toList());
    } catch (_) {
      // مفتاح سلة الروشتات مقفول أو السيرفر مش متاح: مفيش قسم، وروشتات main زي ما هي.
      if (mounted && _stops.isNotEmpty) setState(() => _stops = const []);
    }
  }

  Future<void> _act(int stopId, String act) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await live.client.cartProviderStopAct(stopId, act);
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
    final rows = _stops.where((s) => '${s['status']}' != 'picked' && '${s['status']}' != 'rejected').toList();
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
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                      child: Text(
                          trArgs('طلب {0} • روشتة {1}{2}', [s['order_id'], s['prescription_id'], s['multi'] == true ? ' (مع محلات تانية)' : '']),
                          style: titleSm)),
                  _badge(cartStopLabel(status), AppColors.orange),
                ]),
                const SizedBox(height: 4),
                Text(cartItemsSummary(items), style: body),
                const SizedBox(height: 2),
                Text(trArgs('الإجمالي: {0} ج', [s['items_total']]), style: caption),
                if (status == 'new') ...[
                  const SizedBox(height: 10),
                  _action('قبول المحطة', AppColors.navy, _busy ? null : () => _act(stopId, 'accept')),
                ],
                if (status == 'accepted') ...[
                  const SizedBox(height: 10),
                  _action('تم التجهيز للاستلام', AppColors.orange, _busy ? null : () => _act(stopId, 'ready')),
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
    final live_ = _stops
        .where((s) => '${s['status']}' != 'picked' && '${s['status']}' != 'rejected')
        .toList();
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
  const CourierCartPanel({super.key, this.mine = false, this.onChanged});
  @override
  State<CourierCartPanel> createState() => _CourierCartPanelState();
}

class _CourierCartPanelState extends State<CourierCartPanel> with WidgetsBindingObserver {
  bool _foreground = true;
  List<Map> _orders = const [];
  bool _busy = false;
  final Map<int, TextEditingController> _fare = {};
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
      if (mounted && _orders.isNotEmpty) setState(() => _orders = const []);
    }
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

  Future<void> _run(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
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
        ..._orders.map((o) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(child: widget.mine ? _mineCard(o) : _availableCard(o)),
            )),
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
            child: Row(children: [
              Expanded(
                  child: Text(trArgs('محطة {0} — {1}', [s['seq'] ?? '', s['shop_name'] ?? '']),
                      style: body)),
              _badge(cartStopLabel('${s['stop_status'] ?? 'new'}'), AppColors.navy),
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
        _action('قبول الطلب واقتراح أجرة', AppColors.orange,
            _busy ? null : () => _run(() async {
                  await live.client.cartCourierAccept(id);
                }, 'قبلت الطلب — اقترح الأجرة')),
      ],
    );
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
    if (fareStatus == 'proposed' && fareCtl.text.isEmpty && o['fee'] != null) {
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
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('أجرة التوصيل للرحلة'),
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
                        final fee = double.tryParse(fareCtl.text.trim());
                        if (fee == null || fee <= 0) {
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
                              id, codeCtl.text.trim()),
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
