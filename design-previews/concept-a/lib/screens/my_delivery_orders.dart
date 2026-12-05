import 'dart:async';

import '../polling.dart';
import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'delivery_live.dart';
import 'live_screens.dart' show LiveTrackingPage, orderStatusLabel;

/// طلباتي — قائمة طلبات الدليفري بتاعة العميل (نشطة وسابقة).
/// الطلب النشط يفضل ظاهر هنا ويوصّل لصفحة التتبع في أي وقت.
class MyDeliveryOrdersPage extends StatefulWidget {
  const MyDeliveryOrdersPage({super.key, this.focusOrderId});
  /// الطلب اللي الشاشة اتفتحت عليه من إشعار: بننزل عليه ونبرزه.
  final int? focusOrderId;
  @override
  State<MyDeliveryOrdersPage> createState() => _MyDeliveryOrdersPageState();
}

class _MyDeliveryOrdersPageState extends State<MyDeliveryOrdersPage> {
  List<Map> _orders = [];
  // طلبات السلة (قرار المالك 10:45: كل الطلبات بتمر على السلة): بتتحمّل لو
  // مفتاح السلة مفتوح، وفشلها ما يمنعش طلبات main زي ما كانت.
  List<api.CartOrder> _cartOrders = const [];
  String? _err;
  bool _loading = true;
  AdaptivePoller? _poll;
  bool _lastOk = true;
  final GlobalKey _focusKey = GlobalKey();
  bool _focusLit = false;
  bool _focusChased = false;
  // مرحلة كل طلب زي ما شفناها آخر مرة: لما تتغير من السيرفر بنبرز الكارت.
  final Map<int, String> _seenStage = {};
  int? _litId;
  Timer? _litTimer;

  static const _active = {
    'searching',
    'assigned',
    'heading_pickup',
    'picked_up',
    'heading_customer',
    'arrived',
    'awaiting_confirmation',
  };

  @override
  void initState() {
    super.initState();
    if (!live.active) {
      _loading = false;
      return;
    }
    _load();
    // تحديث تلقائي متكيّف: ثانيتين، بيقف لما مفيش طلب لايف، وبيبطّأ بعد
    // الأخطاء المتتالية (polling.dart).
    _poll = AdaptivePoller(
      tick: () async {
        await _load(silent: true);
        return _lastOk;
      },
      hasLive: _hasLiveOrders,
    )..start();
    // بوش السيرفر: بنوقّظ المؤقت حتى لو البيانات القديمة بتقول مفيش لايف.
    ordersTick.addListener(_onPush);
  }

  @override
  void _onPush() {
    if (!mounted) return;
    _poll?.kick();
    _load(silent: true);
  }

  void dispose() {
    ordersTick.removeListener(_onPush);
    _poll?.dispose();
    _litTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final rows = (await live.client.deliveryOrders()).cast<Map>();
      var cart = const <api.CartOrder>[];
      try {
        cart = await live.client.cartOrders();
      } catch (_) {
        // السلة مقفولة على السيرفر (404): طلبات main زي ما هي.
      }
      if (mounted) {
        final changed = <int>[];
        for (final o in rows) {
          final id = (o['id'] as num?)?.toInt();
          final st = '${o['status']}';
          if (id == null) continue;
          final before = _seenStage[id];
          if (before != null && before != st) changed.add(id);
          _seenStage[id] = st;
        }
        for (final c in cart) {
          final st = '${c.status}';
          final before = _seenStage[c.id];
          if (before != null && before != st) changed.add(c.id);
          _seenStage[c.id] = st;
        }
        setState(() {
          _orders = rows;
          _cartOrders = cart;
          _loading = false;
          _err = null;
          if (changed.isNotEmpty) _litId = changed.last;
        });
        _lastOk = true;
        // البيانات دي طازة: القرار منها (البوش بيكسب المؤقت من _onPush).
        if (_hasLiveOrders()) _poll?.kick();
        if (changed.isNotEmpty) {
          _litTimer?.cancel();
          _litTimer = Timer(const Duration(milliseconds: 2500), () {
            if (mounted) setState(() => _litId = null);
          });
        }
        _ensureFocus();
      }
    } catch (e) {
      _lastOk = false;
      // التحديث الصامت ما يمسحش القايمة المعروضة ولا يطلع خطأ كل مرة.
      if (mounted && !silent) {
        setState(() {
          _loading = false;
          _err = apiErrorText(e, fallback: 'اتأكد من الاتصال');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = [for (final o in _orders) if (_active.contains('${o['status']}')) o];
    final past = [for (final o in _orders) if (!_active.contains('${o['status']}')) o];
    return PageScaffold(
      child: RefreshIndicator(
        onRefresh: _load,
        // cacheExtent واسع: الكارت المستهدف ممكن يكون تحت في القايمة، ولازم
        // يتبني عشان ensureVisible يوصله.
        child: ListView(padding: EdgeInsets.zero, cacheExtent: 4000, children: [
          PageHeader(title: 'طلباتي', subtitle: 'طلبات الدليفري بتاعتك'),
          if (active.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Row(children: [
                Container(
                  key: const Key('orders_live_badge'),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(14)),
                  child: Text('● مباشر', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                ),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_loading) const Center(child: CircularProgressIndicator()),
              if (_err != null) ...[
                Text(_err!, style: t(13, color: AppColors.muted)),
                const SizedBox(height: 8),
                TonalButton(label: 'حاول تاني', icon: Icons.refresh, onTap: () { setState(() { _loading = true; _err = null; }); _load(); }),
              ],
              if (!live.active)
                AppCard(
                  child: Column(children: [
                    Icon(Icons.lock_outline, size: 40, color: AppColors.muted),
                    const SizedBox(height: 8),
                    Text('سجّل دخولك الأول', style: titleSm),
                    const SizedBox(height: 4),
                    Text('طلباتك بتظهر هنا بعد تسجيل الدخول.', style: caption, textAlign: TextAlign.center),
                  ]),
                ),
              if (live.active && !_loading && _err == null && _orders.isEmpty && _cartOrders.isEmpty)
                AppCard(
                  child: Column(children: [
                    Icon(Icons.delivery_dining_outlined, size: 40, color: AppColors.muted),
                    const SizedBox(height: 8),
                    Text('لسه مفيش طلبات', style: titleSm),
                    const SizedBox(height: 4),
                    Text('أول ما تطلب دليفري هيظهر هنا.', style: caption, textAlign: TextAlign.center),
                  ]),
                ),
              if (_cartOrders.isNotEmpty) ...[
                const SectionHeader(title: 'طلبات السلة'),
                const SizedBox(height: 8),
                for (final o in _cartOrders) _focusWrapId(o.id, _cartCard(o)),
                const SizedBox(height: 16),
              ],
              if (active.isNotEmpty) ...[
                const SectionHeader(title: 'طلب جاري'),
                const SizedBox(height: 8),
                for (final o in active)
                  _focusWrapId((o['id'] as num?)?.toInt() ?? 0, _orderCard(o, isActive: true)),
                const SizedBox(height: 16),
              ],
              if (past.isNotEmpty) ...[
                const SectionHeader(title: 'طلبات سابقة'),
                const SizedBox(height: 8),
                for (final o in past)
                  _focusWrapId((o['id'] as num?)?.toInt() ?? 0, _orderCard(o)),
              ],
            ]),
          ),
        ]),
      ),
    );
  }

  /// لو الطلب المستهدف مش في أول رد، بنعيد القراءة 4 مرات بفاصل ثانية.
  Future<void> _ensureFocus() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0 || _focusChased) return;
    _focusChased = true;
    for (var i = 0; i < 4; i++) {
      final known = _orders.any((o) => (o['id'] as num?)?.toInt() == id) ||
          _cartOrders.any((o) => o.id == id);
      if (known) {
        _revealFocus();
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await _load(silent: true);
    }
  }

  /// نزول على كارت الطلب المستهدف وإبرازه مؤقتًا.
  Future<void> _revealFocus() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0) return;
    final known = _orders.any((o) => (o['id'] as num?)?.toInt() == id) ||
        _cartOrders.any((o) => o.id == id);
    if (!known || !mounted) return;
    setState(() => _focusLit = true);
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

  static const _done = {
    'completed',
    'cancelled',
    'canceled',
    'rejected',
    'expired',
  };

  /// فيه أي طلب لسه شغال على الشاشة؟ لو لأ المؤقت بيقف.
  bool _hasLiveOrders() {
    if (_orders.any((o) => !_done.contains('${o['status']}'))) return true;
    return _cartOrders.any((c) => !_done.contains('${c.status}'));
  }

  Widget _focusWrapId(int id, Widget child) {
    final isFocus = widget.focusOrderId == id;
    final isStageLit = _litId == id;
    if (!isFocus && !isStageLit) return child;
    return KeyedSubtree(
      key: isFocus ? _focusKey : null,
      child: Container(
        key: isStageLit
            ? const Key('orders_stage_lit')
            : const Key('orders_focus_card'),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: (isStageLit || (isFocus && _focusLit))
                  ? AppColors.orange
                  : Colors.transparent,
              width: 2),
        ),
        child: child,
      ),
    );
  }

  Widget _cartCard(api.CartOrder o) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => LiveTrackingPage(orderId: o.id)))
            .then((_) => _load()),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(trArgs('طلب #{0}', [o.id]), style: titleSm)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: o.status == 'completed' ? AppColors.greenSoft : AppColors.cream,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(orderStatusLabel(o.status),
                    style: t(12,
                        weight: FontWeight.w800,
                        color: o.status == 'completed' ? AppColors.green : AppColors.orange)),
              ),
            ]),
            const SizedBox(height: 6),
            Text(trArgs('{0} محل في نفس التوصيلة', [o.stops.length]), style: body),
            if (o.fee != null) Text(trArgs('أجرة التوصيل: {0} ج', [o.fee]), style: caption),
            if (o.courierName != null) Text(trArgs('المندوب: {0}', [o.courierName]), style: caption),
            // قرار المالك 6:18م: تقييم طلب السلة زي الطلب العادي — بعد التسليم مرة واحدة.
            if (o.status == 'completed' && !o.rated)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TonalButton(
                  key: const Key('cart_rate_btn'),
                  label: 'قيّم المندوب',
                  icon: Icons.star_border,
                  onTap: () => Navigator.of(context)
                      .push(MaterialPageRoute(
                          builder: (_) => LiveTrackingPage(orderId: o.id)))
                      .then((_) => _load()),
                ),
              ),
            const SizedBox(height: 8),
            Row(children: [
              const Icon(Icons.chevron_left, size: 18, color: AppColors.orange),
              Text('دوس للمتابعة المباشرة',
                  style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _orderCard(Map o, {bool isActive = false}) {
    final st = '${o['status'] ?? ''}';
    final id = (o['id'] as num?)?.toInt() ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => DeliveryLiveTrackingPage(orderId: id)))
            .then((_) => _load()),
        child: AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(trArgs('طلب توصيل #{0}', [id]), style: titleSm)),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: isActive ? AppColors.cream : AppColors.bg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(deliveryStatusAr[st] ?? st,
                    style: t(12, weight: FontWeight.w800, color: isActive ? AppColors.orange : AppColors.muted)),
              ),
            ]),
            const SizedBox(height: 6),
            Text(trArgs('من: {0}', [o['pickup_text']]), style: body),
            Text(trArgs('إلى: {0}', [o['dropoff_text']]), style: body),
            if (o['courier_name'] != null) ...[
              const SizedBox(height: 4),
              Text(trArgs('المندوب: {0}', [o['courier_name']]), style: caption),
            ],
            if (isActive) ...[
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.chevron_left, size: 18, color: AppColors.orange),
                Text('دوس للمتابعة المباشرة', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}
