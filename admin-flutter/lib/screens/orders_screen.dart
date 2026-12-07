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

  List<DeliveryOrder> _all = const [];
  bool _busy = true;
  String? _error;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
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

  List<DeliveryOrder> get _visible {
    if (_filter == 'all') return _all;
    if (_filter == 'live') {
      return _all.where((o) => kLiveStatuses.contains(o.status)).toList();
    }
    return _all.where((o) => o.status == _filter).toList();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: _filters.entries
                  .map((e) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: _filter == e.key,
                          onSelected: (_) => setState(() => _filter = e.key),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(child: _body(visible)),
        ],
      ),
    );
  }

  Widget _body(List<DeliveryOrder> visible) {
    if (_busy && _all.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _all.isEmpty) {
      return ErrorState(message: _error!, onRetry: reload);
    }
    if (visible.isEmpty) {
      return const EmptyState(text: 'مفيش طلبات في القسم ده');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      itemCount: visible.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) => _OrderCard(order: visible[i], onTap: () => _details(visible[i])),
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

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order, required this.onTap});

  final DeliveryOrder order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
                style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84)),
              ),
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
            ],
          ),
        ),
      ),
    );
  }
}
