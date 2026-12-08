import 'package:flutter/material.dart';

import '../api.dart';
import '../labels.dart';
import '../models.dart';
import '../widgets/common.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key, required this.api, required this.onSessionExpired});

  final AdminApi api;
  final VoidCallback onSessionExpired;

  @override
  OrdersScreenState createState() => OrdersScreenState();
}

class OrdersScreenState extends State<OrdersScreen> {
  static const Map<String, String> _filters = {
    'all': 'الكل',
    'live': 'شغّال دلوقتي',
    'searching': 'بحث عن مندوب',
    'awaiting_confirmation': 'بانتظار تأكيد',
    'disputed': 'اعتراض',
    'completed': 'مكتمل',
    'cancelled': 'ملغي',
  };

  static const Map<String, String> _cartFilters = {
    'open': 'المفتوحة',
    'all': 'الكل',
  };

  /// حالات طلب السلة اللي لسه مفتوحة (نفس CART_ADMIN_OPEN في cart.py).
  static const Set<String> _cartOpen = {
    'searching',
    'assigned',
    'collecting',
    'heading_customer',
    'arrived',
  };

  String _mode = 'cart';
  List<DeliveryOrder> _all = const [];
  List<CartOrder> _cart = const [];
  bool _busy = true;
  bool _cartBusy = true;
  String? _error;
  String? _cartError;
  String _filter = 'all';
  String _cartFilter = 'open';
  int? _working;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    await Future.wait<void>([_loadDelivery(), _loadCart()]);
  }

  Future<void> _loadDelivery() async {
    if (!mounted) return;
    setState(() {
      _busy = _all.isEmpty;
      _error = null;
    });
    try {
      final list = await widget.api.orders();
      if (!mounted) return;
      setState(() {
        _all = list;
        _busy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'حصل خطأ غير متوقع، حاول تاني';
      });
    }
  }

  Future<void> _loadCart() async {
    if (!mounted) return;
    setState(() {
      _cartBusy = _cart.isEmpty;
      _cartError = null;
    });
    try {
      final list = await widget.api.cartOrders();
      if (!mounted) return;
      setState(() {
        _cart = list;
        _cartBusy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _cartBusy = false;
        _cartError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _cartBusy = false;
        _cartError = 'حصل خطأ غير متوقع، حاول تاني';
      });
    }
  }

  List<DeliveryOrder> get _visible {
    if (_filter == 'all') return _all;
    if (_filter == 'live') {
      return _all.where((o) => kLiveStatuses.contains(o.status)).toList();
    }
    return _all.where((o) => o.status == _filter).toList();
  }

  List<CartOrder> get _cartVisible =>
      _cartFilter == 'open' ? _cart.where((o) => _cartOpen.contains(o.status)).toList() : _cart;

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _askReason({
    required String title,
    required String hint,
    String confirm = 'تنفيذ',
    bool optional = false,
  }) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _ReasonDialog(title: title, hint: hint, confirm: confirm),
    );
    if (text == null) return null;
    if (!optional && text.length < 3) {
      _toast('اكتب 3 حروف على الأقل');
      return null;
    }
    return text;
  }

  Future<void> _run(Future<void> Function() action, String okMessage) async {
    try {
      await action();
      _toast(okMessage);
      await _loadCart();
    } on ApiException catch (e) {
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (_) {
      _toast('حصل خطأ، حاول تاني');
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  Future<void> _cartCancel(CartOrder o) async {
    final reason = await _askReason(title: 'إلغاء طلب السلة #${o.id}', hint: 'سبب الإلغاء (هيوصل للعميل والمندوب)', confirm: 'إلغاء الطلب');
    if (reason == null || !mounted) return;
    setState(() => _working = o.id);
    await _run(() => widget.api.cartCancel(o.id, reason), 'تم إلغاء الطلب #${o.id}');
  }

  Future<void> _cartComplete(CartOrder o) async {
    final reason = await _askReason(title: 'إكمال يدوي للطلب #${o.id}', hint: 'سبب الإغلاق كـ«تم التسليم يدوي»', confirm: 'إكمال');
    if (reason == null || !mounted) return;
    setState(() => _working = o.id);
    await _run(() => widget.api.cartComplete(o.id, reason), 'تم إكمال الطلب #${o.id}');
  }

  Future<void> _cartShopDelivery(CartOrder o) async {
    final reason = await _askReason(
      title: 'تسليم من المحل — طلب #${o.id}',
      hint: 'ملاحظة اختيارية',
      confirm: 'تسليم من المحل',
      optional: true,
    );
    if (reason == null || !mounted) return;
    setState(() => _working = o.id);
    await _run(() => widget.api.cartShopDelivery(o.id, reason: reason), 'الطلب #${o.id} اتقفل كمُسلَّم من المحل');
  }

  Future<void> _cartAssign(CartOrder o) async {
    final courier = await showModalBottomSheet<Courier>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _CourierSheet(
        api: widget.api,
        orderId: o.id,
        commission: o.commission,
        onSessionExpired: widget.onSessionExpired,
      ),
    );
    if (courier == null || !mounted) return;
    final feeText = await _askReason(
      title: 'أجرة مقترحة للمندوب (اختياري)',
      hint: 'سيبها فاضية والمندوب هيقترح الأجرة',
      confirm: 'تعيين',
      optional: true,
    );
    if (feeText == null || !mounted) return;
    double? fee;
    if (feeText.isNotEmpty) {
      fee = double.tryParse(feeText);
      if (fee == null || fee <= 0) {
        _toast('أجرة غير صالحة');
        return;
      }
    }
    setState(() => _working = o.id);
    await _run(() => widget.api.cartAssign(o.id, courier.id, fee: fee), 'تم تعيين ${courier.name} على الطلب #${o.id}');
  }

  /// نفس _run بس بيحدّث قايمة طلبات التوصيل.
  Future<void> _runDelivery(Future<void> Function() action, String okMessage) async {
    try {
      await action();
      _toast(okMessage);
      await _loadDelivery();
    } on ApiException catch (e) {
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (_) {
      _toast('حصل خطأ، حاول تاني');
    } finally {
      if (mounted) setState(() => _working = null);
    }
  }

  /// تعيين مندوب (transfer=false) أو تحويل الطلب لمندوب تاني (transfer=true).
  Future<void> _assignDelivery(DeliveryOrder o, {required bool transfer}) async {
    final courier = await showModalBottomSheet<OrderCourier>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _OrderCourierSheet(api: widget.api, orderId: o.id, onSessionExpired: widget.onSessionExpired),
    );
    if (courier == null || !mounted) return;
    if (courier.blocked != null) {
      _toast('المندوب ده مش متاح: ${courier.blockedText}');
      return;
    }
    String? reason;
    if (transfer) {
      reason = await _askReason(
        title: 'تغيير مندوب الطلب #${o.id}',
        hint: 'سبب التغيير (بيتسجل في سجل الإدارة)',
        confirm: 'تحويل الطلب',
      );
      if (reason == null || !mounted) return;
    }
    setState(() => _working = o.id);
    await _runDelivery(
      () => widget.api.assignOrder(o.id, courier.id, expectedVersion: o.version, reason: reason),
      transfer ? 'الطلب #${o.id} اتحوّل لـ${courier.name}' : 'تم تعيين ${courier.name} على الطلب #${o.id}',
    );
  }

  Future<void> _reassignDelivery(DeliveryOrder o) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إعادة إسناد الطلب #${o.id}'),
        content: const Text('هيرجع الطلب للبحث من جديد ويتعرض على كل المناديب.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إعادة الإسناد')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    setState(() => _working = o.id);
    await _runDelivery(() => widget.api.reassignOrder(o.id), 'الطلب #${o.id} رجع للبحث');
  }

  Future<void> _cancelDelivery(DeliveryOrder o) async {
    final reason = await _askReason(
      title: 'إلغاء طلب التوصيل #${o.id}',
      hint: 'سبب الإلغاء',
      confirm: 'إلغاء الطلب',
    );
    if (reason == null || !mounted) return;
    setState(() => _working = o.id);
    await _runDelivery(() => widget.api.cancelOrder(o.id, reason), 'تم إلغاء الطلب #${o.id}');
  }

  @override
  Widget build(BuildContext context) {
    final cartVisible = _cartVisible;
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: ChoiceChip(
                    label: const Text('طلبات السلة'),
                    selected: _mode == 'cart',
                    onSelected: (_) => setState(() => _mode = 'cart'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ChoiceChip(
                    label: const Text('طلبات التوصيل'),
                    selected: _mode == 'delivery',
                    onSelected: (_) => setState(() => _mode = 'delivery'),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: (_mode == 'cart' ? _cartFilters : _filters)
                  .entries
                  .map((e) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: (_mode == 'cart' ? _cartFilter : _filter) == e.key,
                          onSelected: (_) => setState(() {
                            if (_mode == 'cart') {
                              _cartFilter = e.key;
                            } else {
                              _filter = e.key;
                            }
                          }),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(child: _mode == 'cart' ? _cartBody(cartVisible) : _body(_visible)),
        ],
      ),
    );
  }

  Widget _cartBody(List<CartOrder> visible) {
    if (_cartBusy && _cart.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_cartError != null && _cart.isEmpty) {
      return ErrorState(message: _cartError!, onRetry: _loadCart);
    }
    if (visible.isEmpty) {
      return const EmptyState(text: 'مفيش طلبات سلة في القسم ده');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final o = visible[i];
        return _CartCard(
          order: o,
          busy: _working == o.id,
          onCancel: () => _cartCancel(o),
          onAssign: () => _cartAssign(o),
          onComplete: () => _cartComplete(o),
          onShopDelivery: () => _cartShopDelivery(o),
        );
      },
    );
  }

  Widget _body(List<DeliveryOrder> visible) {
    if (_busy && _all.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _all.isEmpty) {
      return ErrorState(message: _error!, onRetry: _loadDelivery);
    }
    if (visible.isEmpty) {
      return const EmptyState(text: 'مفيش طلبات في القسم ده');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final o = visible[i];
        return _OrderCard(
          order: o,
          busy: _working == o.id,
          onTap: () => _details(o),
          onAssign: () => _assignDelivery(o, transfer: false),
          onTransfer: () => _assignDelivery(o, transfer: true),
          onReassign: () => _reassignDelivery(o),
          onCancel: () => _cancelDelivery(o),
        );
      },
    );
  }

  void _details(DeliveryOrder o) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('طلب دليفري #${o.id}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                const Spacer(),
                StatusChip(status: o.status),
              ],
            ),
            const SizedBox(height: 14),
            InfoRow(label: 'العميل', value: o.customer.isEmpty ? '—' : o.customer),
            InfoRow(label: 'المندوب', value: o.courier ?? 'لسه مفيش'),
            InfoRow(label: 'من', value: o.pickup.isEmpty ? '—' : o.pickup),
            InfoRow(label: 'إلى', value: o.dropoff.isEmpty ? '—' : o.dropoff),
            InfoRow(label: 'الأجرة', value: money(o.fee)),
            InfoRow(label: 'العمولة', value: money(o.commission)),
            InfoRow(label: 'الوقت', value: timeAgo(o.createdAt)),
            if (o.dispute != null) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF3E0),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text('اعتراض العميل: ${o.dispute}', style: const TextStyle(fontSize: 13)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


/// حوار سبب/ملاحظة — بيملك الـcontroller بنفسه عشان ما يتصفّاش قبل ما الحوار يقفل.
class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.title, required this.hint, required this.confirm});

  final String title;
  final String hint;
  final String confirm;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLines: 2,
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

/// كارت طلب السلة مع الأكشنات المسموحة في حالته.
class _CartCard extends StatelessWidget {
  const _CartCard({
    required this.order,
    required this.busy,
    required this.onCancel,
    required this.onAssign,
    required this.onComplete,
    required this.onShopDelivery,
  });

  final CartOrder order;
  final bool busy;
  final VoidCallback onCancel;
  final VoidCallback onAssign;
  final VoidCallback onComplete;
  final VoidCallback onShopDelivery;

  @override
  Widget build(BuildContext context) {
    final stops = order.stops.isEmpty ? '—' : order.stops.join('  ←  ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('سلة #${order.id}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
              const Spacer(),
              StatusChip(status: order.status),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.person_outline, size: 16, color: Color(0xFF5B6B84)),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  order.customerName.isEmpty ? 'عميل غير معروف' : order.customerName,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
              ),
              if (order.region.isNotEmpty)
                Text(order.region, style: const TextStyle(fontSize: 12, color: Color(0xFF5B6B84))),
            ],
          ),
          const SizedBox(height: 6),
          Text(stops, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84))),
          if (order.dropoff.isNotEmpty)
            Text('← ${order.dropoff}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84))),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(Icons.payments_outlined, size: 16, color: Color(0xFF5B6B84)),
              const SizedBox(width: 4),
              Text(money(order.fee), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(width: 14),
              const Icon(Icons.schedule, size: 16, color: Color(0xFF5B6B84)),
              const SizedBox(width: 4),
              Text(timeAgo(order.createdAt), style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84))),
              const Spacer(),
              if ((order.courierName ?? '').isNotEmpty)
                Flexible(
                  child: Text(
                    order.courierName!,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Color(0xFF1B7F3B), fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          if (order.open) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (order.canAssign)
                  FilledButton.tonalIcon(
                    onPressed: busy ? null : onAssign,
                    icon: const Icon(Icons.person_add_alt, size: 18),
                    label: const Text('تعيين مندوب'),
                  ),
                if (order.canComplete)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onComplete,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('إكمال يدوي'),
                  ),
                if (order.canShopDelivery)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onShopDelivery,
                    icon: const Icon(Icons.storefront_outlined, size: 18),
                    label: const Text('تسليم من المحل'),
                  ),
                if (order.canCancel)
                  OutlinedButton.icon(
                    onPressed: busy ? null : onCancel,
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('إلغاء'),
                    style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB3261E)),
                  ),
              ],
            ),
          ],
          if (busy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(minHeight: 2),
          ],
        ],
      ),
    );
  }
}

/// اختيار مندوب لتعيين/تحويل طلب توصيل — الممنوع بيبان رمادي مع السبب.
class _OrderCourierSheet extends StatefulWidget {
  const _OrderCourierSheet({required this.api, required this.orderId, required this.onSessionExpired});

  final AdminApi api;
  final int orderId;
  final VoidCallback onSessionExpired;

  @override
  State<_OrderCourierSheet> createState() => _OrderCourierSheetState();
}

class _OrderCourierSheetState extends State<_OrderCourierSheet> {
  List<OrderCourier> _list = const [];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.orderCouriers(widget.orderId);
      if (!mounted) return;
      setState(() {
        _list = list;
        _busy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'حصل خطأ، حاول تاني';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('اختار مندوب', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            const Text(
              'المناديب الممنوعين بيبانوا رمادي مع السبب',
              style: TextStyle(fontSize: 12, color: Color(0xFF5B6B84)),
            ),
            const SizedBox(height: 12),
            if (_busy)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!, style: const TextStyle(color: Color(0xFFB3261E))),
              )
            else if (_list.isEmpty)
              const Padding(padding: EdgeInsets.all(12), child: Text('مفيش مناديب معتمدين'))
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final c = _list[i];
                    final blocked = c.blocked != null;
                    return ListTile(
                      enabled: !blocked,
                      leading: Icon(
                        blocked ? Icons.block : Icons.person_outline,
                        color: blocked ? const Color(0xFFB3261E) : const Color(0xFF1B7F3B),
                      ),
                      title: Text(c.name.isEmpty ? 'مندوب #${c.id}' : c.name),
                      subtitle: Text(
                        [
                          if (c.region.isNotEmpty) c.region,
                          if (c.availableBalance != null) 'متاح ${money(c.availableBalance)}',
                          if (c.rejectedBefore) 'رفض الطلب قبل كده',
                          if (blocked) c.blockedText,
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: blocked ? const Color(0xFFB3261E) : const Color(0xFF5B6B84)),
                      ),
                      onTap: () => Navigator.pop(context, c),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// اختيار مندوب للتعيين اليدوي.
class _CourierSheet extends StatefulWidget {
  const _CourierSheet({required this.api, required this.orderId, this.commission = 0, required this.onSessionExpired});

  final AdminApi api;
  final int orderId;

  /// عمولة الطلب: المندوب اللي رصيده أقل منها السيرفر بيرفضه 409، فالشيت بيمنعه من الأول.
  final num commission;
  final VoidCallback onSessionExpired;

  @override
  State<_CourierSheet> createState() => _CourierSheetState();
}

class _CourierSheetState extends State<_CourierSheet> {
  List<Courier> _list = const [];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await widget.api.cartCouriers(orderId: widget.orderId);
      if (!mounted) return;
      setState(() {
        _list = list;
        _busy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'حصل خطأ، حاول تاني';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('اختار مندوب', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 10),
            if (_busy)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              ErrorState(message: _error!, onRetry: _load)
            else if (_list.isEmpty)
              const EmptyState(text: 'مفيش مناديب معتمدين')
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final c = _list[i];
                    // نفس قواعد شيت المركز بالظبط: منطقة مش مغطاة أو رصيد أقل من العمولة = ممنوع،
                    // والسبب في عنوان السطر مش في سطر تحته.
                    final blocked = (c.coversKnown && !c.coversOrder)
                        ? 'مش بيغطي منطقة الطلب'
                        : (c.available != null && widget.commission > 0 && c.available! < widget.commission)
                            ? 'رصيده ${money(c.available)} أقل من عمولة الطلب ${money(widget.commission)}'
                            : '';
                    final disabled = blocked.isNotEmpty;
                    final name = c.name.isEmpty ? 'مندوب #${c.id}' : c.name;
                    return ListTile(
                      enabled: !disabled,
                      leading: Icon(
                        disabled ? Icons.block : Icons.person_outline,
                        color: disabled ? const Color(0xFFB3261E) : const Color(0xFF1B7F3B),
                      ),
                      title: Text(
                        disabled ? '$name — $blocked' : name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: disabled ? const Color(0xFFB3261E) : null,
                        ),
                      ),
                      subtitle: Text([
                        if (c.region.isNotEmpty) c.region,
                        if (c.available != null) 'رصيد ${money(c.available)}',
                      ].join(' · ')),
                      trailing: Icon(disabled ? Icons.block : Icons.chevron_left),
                      onTap: disabled ? null : () => Navigator.of(context).pop(c),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.onTap,
    this.busy = false,
    this.onAssign,
    this.onTransfer,
    this.onReassign,
    this.onCancel,
  });

  final DeliveryOrder order;
  final VoidCallback onTap;
  final bool busy;
  final VoidCallback? onAssign;
  final VoidCallback? onTransfer;
  final VoidCallback? onReassign;
  final VoidCallback? onCancel;

  bool get _searching => order.status == 'searching';
  bool get _assigned => order.status == 'assigned' || order.status == 'heading_pickup';

  @override
  Widget build(BuildContext context) {
    final started = order.searchStartedAt > 0 ? order.searchStartedAt : order.createdAt;
    final waited = DateTime.now().millisecondsSinceEpoch ~/ 1000 - started;
    final waiting = _searching && waited > 60;
    final lateSearch = waiting && waited > 10 * 60;
    const muted = Color(0xFF5B6B84);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('#${order.id}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const Spacer(),
                  StatusChip(status: order.status),
                ],
              ),
              const SizedBox(height: 8),
              if (order.customer.isNotEmpty)
                Text(order.customer, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '${order.pickup.isEmpty ? '—' : order.pickup}  ←  ${order.dropoff.isEmpty ? '—' : order.dropoff}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: muted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.payments_outlined, size: 16, color: muted),
                  const SizedBox(width: 4),
                  Text(money(order.fee), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 14),
                  const Icon(Icons.schedule, size: 16, color: muted),
                  const SizedBox(width: 4),
                  Text(timeAgo(order.createdAt), style: const TextStyle(fontSize: 13, color: muted)),
                  const Spacer(),
                  if (order.courier != null)
                    Flexible(
                      child: Text(
                        order.courier!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF1B7F3B), fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
              if (waiting) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.timer_outlined, size: 14, color: lateSearch ? const Color(0xFFB3261E) : muted),
                    const SizedBox(width: 4),
                    Text(
                      'بيدور ${timeAgo(started)}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: lateSearch ? const Color(0xFFB3261E) : muted,
                      ),
                    ),
                  ],
                ),
              ],
              if (_searching || _assigned) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_searching)
                      FilledButton.tonalIcon(
                        onPressed: busy ? null : onAssign,
                        icon: const Icon(Icons.person_add_alt, size: 18),
                        label: const Text('تعيين مندوب'),
                      ),
                    if (_assigned)
                      FilledButton.tonalIcon(
                        onPressed: busy ? null : onTransfer,
                        icon: const Icon(Icons.swap_horiz, size: 18),
                        label: const Text('تغيير المندوب'),
                      ),
                    if (_assigned)
                      OutlinedButton.icon(
                        onPressed: busy ? null : onReassign,
                        icon: const Icon(Icons.refresh, size: 18),
                        label: const Text('إعادة إسناد'),
                      ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : onCancel,
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('إلغاء'),
                      style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB3261E)),
                    ),
                  ],
                ),
              ],
              if (busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(minHeight: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}


