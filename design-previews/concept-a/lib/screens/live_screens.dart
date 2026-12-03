import 'dart:async';
import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// Live cart + order tracking against the Laqino test server (Ahmed).
/// Rules (user decisions): the courier proposes the fare and the customer
/// approves it; shops are paid outside the app, the customer pays the courier
/// the fare in cash; a rejecting shop does not change the fare.

String _orderStatusLabel(String s) => switch (s) {
      'searching' => 'بندوّر على مندوب',
      'assigned' => 'مندوب قبل الطلب',
      'collecting' => 'المندوب بيستلم من المحلات',
      'heading_customer' => 'المندوب في الطريق إليك',
      'arrived' => 'المندوب وصل عندك',
      'completed' => 'تم التوصيل',
      'cancelled' || 'canceled' => 'اتلغى',
      _ => s,
    };

OrderStatus _stopStatus(String s) => OrderStatus.values
    .firstWhere((o) => o.apiValue == s, orElse: () => OrderStatus.newOrder);

class LiveCartPage extends StatefulWidget {
  final CartModel cart;
  const LiveCartPage({super.key, required this.cart});
  @override
  State<LiveCartPage> createState() => _LiveCartPageState();
}

class _LiveCartPageState extends State<LiveCartPage> {
  final _addr = TextEditingController();
  bool _busy = false;
  List<api.CartOrder>? _orders;

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  @override
  void dispose() {
    _addr.dispose();
    super.dispose();
  }

  Future<void> _loadOrders() async {
    try {
      final o = await live.client.cartOrders();
      if (mounted) setState(() => _orders = o);
    } catch (_) {}
  }

  Future<void> _checkout() async {
    final cart = widget.cart;
    if (_busy) return;
    if (_addr.text.trim().length < 5) {
      showAppSnack(context, 'اكتب عنوان التسليم بالتفصيل', icon: Icons.info_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      await live.client.clearCart();
      for (final l in cart.lines) {
        if (l.shopId == 0 || l.itemId == 0) {
          throw api.ApiError(400, 'الصنف ${l.name} مش من السيرفر. امسح السلة وضيف من المطاعم');
        }
        await live.client.addToCart(l.shopId, l.itemId, qty: l.qty);
      }
      final r = await live.client.checkout(
          _addr.text.trim(), 'app-${DateTime.now().microsecondsSinceEpoch}');
      cart.clear();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) => LiveTrackingPage(orderId: r['id'] as int)));
    } catch (e) {
      if (mounted) {
        showAppSnack(context, e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر',
            icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _group(CartModel cart, String shop) {
    final lines = cart.linesFor(shop);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(shop, style: t(15, weight: FontWeight.w800, color: AppColors.navy)),
            const SizedBox(height: 6),
            ...lines.map((l) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(children: [
                    Expanded(child: Text(l.name, style: t(13, weight: FontWeight.w700))),
                    IconButton(
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                        onPressed: () => cart.setQty(l.name, l.qty - 1, shopId: l.shopId)),
                    Text('${l.qty}', style: t(14, weight: FontWeight.w800)),
                    IconButton(
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                        onPressed: () => cart.setQty(l.name, l.qty + 1, shopId: l.shopId)),
                    SizedBox(width: 56, child: priceText(l.price * l.qty, size: 13)),
                  ]),
                )),
            const Divider(),
            Row(children: [
              Expanded(child: Text('إجمالي منتجات المحل', style: t(12, color: AppColors.muted))),
              priceText(cart.shopSubtotal(shop)),
            ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListenableBuilder(
        listenable: widget.cart,
        builder: (_, __) {
          final cart = widget.cart;
          return Column(children: [
            PageHeader(
                title: 'السلة',
                subtitle: 'رحلة متعددة المحلات • متصل بالسيرفر التجريبي'),
            Expanded(
              child: cart.lines.isEmpty
                  ? ListView(padding: const EdgeInsets.all(16), children: [
                      const SizedBox(height: 24),
                      Center(child: Text('السلة فاضية', style: t(16, weight: FontWeight.w800))),
                      const SizedBox(height: 18),
                      Text('طلباتي', style: t(14, weight: FontWeight.w800, color: AppColors.navy)),
                      const SizedBox(height: 8),
                      if (_orders == null)
                        const Center(child: CircularProgressIndicator())
                      else if (_orders!.isEmpty)
                        Text('مفيش طلبات لسه', style: t(13, color: AppColors.muted))
                      else
                        ..._orders!.map((o) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) => LiveTrackingPage(orderId: o.id))),
                                child: Row(children: [
                                  Expanded(
                                      child: Text('طلب #${o.id} • ${o.stops.length} محل',
                                          style: t(13, weight: FontWeight.w700))),
                                  Text(_orderStatusLabel(o.status),
                                      style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                                ]),
                              ),
                            )),
                    ])
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      ...cart.shops.map((s) => _group(cart, s)),
                      AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('أجرة التوصيل', style: t(14, weight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(CartModel.feePendingLabel,
                              style: t(13, weight: FontWeight.w700, color: AppColors.orange)),
                          const SizedBox(height: 6),
                          Text(
                              'المندوب بيقترح الأجرة وانت بتوافق عليها. الأصناف بتدفعها للمحل مباشرة، والأجرة كاش للمندوب.',
                              style: t(12, color: AppColors.muted, height: 1.5)),
                        ]),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _addr,
                        decoration: InputDecoration(
                          labelText: 'عنوان التسليم',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      OrangeButton(
                        label: _busy ? 'جاري الإرسال...' : 'تأكيد الطلب',
                        icon: Icons.check_circle_outline,
                        onTap: _busy ? null : _checkout,
                      ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }
}

class LiveTrackingPage extends StatefulWidget {
  final int orderId;
  const LiveTrackingPage({super.key, required this.orderId});
  @override
  State<LiveTrackingPage> createState() => _LiveTrackingPageState();
}

class _LiveTrackingPageState extends State<LiveTrackingPage> {
  api.CartOrder? _o;
  String? _err;
  Timer? _timer;
  bool _busy = false;
  // Server-side reply window (cart_stop_reply_minutes) is an admin-only
  // setting; the agreed default is 30 and the server auto-rejects on expiry.
  static const int _replyMin = api.LaqinoApi.cartReplyMinutesDefault;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  /// Seconds left for a shop to reply before its stop auto-rejects.
  int _stopSecondsLeft(api.CartOrder o) =>
      o.createdAt + _replyMin * 60 - DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final o = await live.client.cartOrder(widget.orderId);
      if (mounted) setState(() { _o = o; _err = null; });
    } catch (e) {
      if (mounted) setState(() => _err = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر');
    }
  }

  Future<void> _act(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) showAppSnack(context, ok, icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) showAppSnack(context, e is api.ApiError ? e.message : 'تعذّر الاتصال', icon: Icons.error_outline);
    }
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  Widget _fareCard(api.CartOrder o) {
    if (o.fareStatus == 'proposed' && o.fee != null) {
      return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('المندوب اقترح أجرة التوصيل', style: t(14, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          priceText(o.fee!, size: 22, color: AppColors.orange),
          const SizedBox(height: 4),
          Text('كاش للمندوب عند الاستلام. الأصناف بتدفعها للمحل.',
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
                child: OrangeButton(
                    label: 'موافق',
                    icon: Icons.check_outlined,
                    onTap: _busy
                        ? null
                        : () => _act(() => live.client.approveFare(o.id, seenFee: o.fee), 'تمت الموافقة على الأجرة'))),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _act(() => live.client.rejectFare(o.id), 'رفضت الأجرة وهندوّر على مندوب تاني'),
                    child: Text('رفض', style: t(14, weight: FontWeight.w800, color: AppColors.red)))),
          ]),
        ]),
      );
    }
    if (o.fareStatus == 'approved' && o.fee != null) {
      return AppCard(
          child: Row(children: [
        Expanded(child: Text('أجرة التوصيل (اتفقنا عليها)', style: t(13, weight: FontWeight.w700))),
        priceText(o.fee!, color: AppColors.green),
      ]));
    }
    return AppCard(
        child: Row(children: [
      Expanded(child: Text('أجرة التوصيل', style: t(13, weight: FontWeight.w700))),
      Text(CartModel.feePendingLabel, style: t(12, weight: FontWeight.w700, color: AppColors.orange)),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final done = o != null && (o.status == 'completed' || o.status == 'cancelled' || o.status == 'canceled');
    return PageScaffold(
      child: Column(children: [
        PageHeader(title: 'طلب #${widget.orderId}', subtitle: o == null ? '...' : _orderStatusLabel(o.status)),
        Expanded(
          child: o == null
              ? Center(child: _err != null ? Text(_err!, style: t(14, color: AppColors.red)) : const CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (_err != null) Text(_err!, style: t(12, color: AppColors.red)),
                  if (!done && o.deliveryCode != null)
                    AppCard(
                        child: Column(children: [
                      Text('كود التسليم (قوله للمندوب عند الاستلام)', style: t(12, color: AppColors.muted)),
                      const SizedBox(height: 6),
                      Text(o.deliveryCode!, style: t(30, weight: FontWeight.w900, color: AppColors.navy)),
                    ])),
                  const SizedBox(height: 10),
                  if (o.courierName != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                          child: Row(children: [
                        const IconTile(
                            icon: Icons.delivery_dining_outlined,
                            from: AppColors.orange,
                            to: AppColors.orangeDark,
                            size: 48),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(o.courierName!, style: t(14, weight: FontWeight.w800)),
                            if (o.courierPhone != null)
                              Text(o.courierPhone!, style: t(12, color: AppColors.muted)),
                          ]),
                        ),
                        Text('المندوب', style: t(12, weight: FontWeight.w700, color: AppColors.muted)),
                      ])),
                    ),
                  _fareCard(o),
                  const SizedBox(height: 10),
                  Text('المحلات', style: t(14, weight: FontWeight.w800, color: AppColors.navy)),
                  const SizedBox(height: 6),
                  ...o.stops.map((s) {
                    final st = _stopStatus(s.stopStatus);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(s.shopName, style: t(14, weight: FontWeight.w800))),
                          Text(st.label, style: t(12, weight: FontWeight.w800, color: st.color)),
                        ]),
                        if (!done && s.stopStatus == 'new') ...[
                          const SizedBox(height: 4),
                          Text(
                              _stopSecondsLeft(o) > 0
                                  ? 'يفاضل للمحل ~${_stopSecondsLeft(o) ~/ 60 + 1} دقيقة يرد وإلا بيتقفل تلقائي'
                                  : 'انتهت مهلة رد المحل — بيتقفل تلقائي',
                              style: t(12, color: AppColors.muted)),
                        ],
                        if (st == OrderStatus.rejected) ...[
                          const SizedBox(height: 4),
                          Text('${s.rejectReason ?? 'المحل اعتذر'} — الأجرة زي ما هي والأصناف دي اتشالت.',
                              style: t(12, color: AppColors.red, height: 1.4)),
                        ],
                      ])),
                    );
                  }),
                  const SizedBox(height: 8),
                  if (!done && (o.status == 'searching' || o.status == 'assigned'))
                    OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _act(() => live.client.cancelOrder(o.id), 'اتلغى الطلب'),
                        child: Text('إلغاء الطلب', style: t(14, weight: FontWeight.w800, color: AppColors.red))),
                ]),
        ),
      ]),
    );
  }
}
