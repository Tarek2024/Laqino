import 'package:flutter/material.dart';
import '../data.dart';
import '../live.dart';
import 'order_router.dart';
import '../page.dart';
import '../theme.dart';
import 'my_delivery_orders.dart';
import 'delivery_live.dart';

/// شاشة الإشعارات — «عرض الكل» من البروفايل.
/// الوضع المتصل: GET /api/notifications (الحقيقي) والفتح بيعلّم الإشعار مقروء.
/// الديمو: نفس بيانات `notifications`. 3 حالات: تحميل / فاضي / خطأ بإعادة محاولة.
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _Item {
  final int? id;
  final String title;
  final String body;
  final String time;
  final IconData icon;
  final Color color;
  final bool unread;
  final bool tracking;
  final int? orderId; // وضع متصل: رقم الطلب (توصيل عادي أو سلة)
  final OrderKind orderKind;
  const _Item(this.id, this.title, this.body, this.time, this.icon, this.color,
      {this.unread = false, this.tracking = false, this.orderId, this.orderKind = OrderKind.delivery});
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _loading = true;
  bool _error = false;
  List<_Item> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = false;
    });
    if (!live.active) {
      await Future.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      setState(() {
        _items = [
          for (final n in notifications)
            _Item(null, n.$1, n.$2, n.$3, n.$4, n.$5,
                tracking: n.$1 == 'دليفري في الطريق'),
        ];
        _loading = false;
      });
      return;
    }
    try {
      final r = await live.client.notifications();
      final raw = (r['items'] as List?) ?? const [];
      if (!mounted) return;
      setState(() {
        _items = [
          for (final m in raw.whereType<Map>())
            _fromMap(m),
        ];
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = true;
      });
    }
  }

  _Item _fromMap(Map m) {
    final kind = '${m['kind'] ?? ''}';
    final (icon, color) = _style(kind);
    return _Item(
      m['id'] is int ? m['id'] as int : null,
      '${m['title'] ?? ''}',
      '${m['body'] ?? ''}'.trim(),
      _ago(m['created_at']),
      icon,
      color,
      unread: m['read_at'] == null,
      // نوع الطلب من ref_type بتاع الإشعار: cart_order = سلة، order = توصيل عادي
      orderId: m['ref_id'] is int &&
              (m['ref_type'] == 'order' || m['ref_type'] == 'cart_order') &&
              (kind == 'order.status' || kind.startsWith('cart.'))
          ? m['ref_id'] as int
          : null,
      orderKind: orderKindOf(refType: '${m['ref_type'] ?? ''}'),
    );
  }

  (IconData, Color) _style(String kind) {
    if (kind.startsWith('order')) {
      return (Icons.delivery_dining_outlined, const Color(0xFF7C3AED));
    }
    if (kind.startsWith('medical') ||
        kind.startsWith('rx') ||
        kind.startsWith('provider')) {
      return (Icons.local_pharmacy_outlined, const Color(0xFF0EA5E9));
    }
    if (kind.startsWith('wallet')) {
      return (Icons.account_balance_wallet_outlined, AppColors.green);
    }
    if (kind.startsWith('listing')) {
      return (Icons.storefront_outlined, AppColors.orange);
    }
    if (kind.startsWith('application')) {
      return (Icons.verified_outlined, AppColors.green);
    }
    return (Icons.notifications_outlined, AppColors.orange);
  }

  String _ago(dynamic ts) {
    if (ts is! int) return '';
    final d = DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts;
    if (d < 60) return 'الآن';
    if (d < 3600) return '${d ~/ 60} د';
    if (d < 86400) return '${d ~/ 3600} س';
    return '${d ~/ 86400} ي';
  }

  Future<void> _open(_Item n) async {
    if (live.active && n.orderId != null) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DeliveryLiveTrackingPage(orderId: n.orderId!)));
    } else if (!live.active && n.tracking) {
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage()));
    }
    if ((live.active && n.orderId != null) || (!live.active && n.tracking)) {
      _markRead(n);
      return;
    }
    _markRead(n);
  }

  Future<void> _markRead(_Item n) async {
    if (n.id != null && n.unread) {
      setState(() {
        _items = [
          for (final i in _items)
            i.id == n.id
                ? _Item(i.id, i.title, i.body, i.time, i.icon, i.color,
                    tracking: i.tracking, orderId: i.orderId)
                : i
        ];
      });
      try {
        await live.client.markNotificationsRead(ids: [n.id!]);
      } catch (_) {}
      live.refreshNotifCount();
    }
  }

  Future<void> _readAll() async {
    setState(() {
      _items = [
        for (final i in _items)
          _Item(i.id, i.title, i.body, i.time, i.icon, i.color,
              tracking: i.tracking, orderId: i.orderId)
      ];
    });
    try {
      await live.client.markNotificationsRead(all: true);
    } catch (_) {}
    live.refreshNotifCount();
  }

  Widget _row(_Item n) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: AppCard(
        onTap: () => _open(n),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: n.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(n.icon, color: n.color, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(n.title, style: titleSm)),
                      if (n.unread)
                        Container(
                          width: 8,
                          height: 8,
                          margin: const EdgeInsetsDirectional.only(end: 6),
                          decoration: const BoxDecoration(
                              color: AppColors.orange,
                              shape: BoxShape.circle),
                        ),
                      Text(n.time, style: caption),
                    ],
                  ),
                  if (n.body.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(n.body, style: t(12, color: AppColors.muted)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUnread = _items.any((i) => i.unread);
    return PageScaffold(
      child: Column(
        children: [
          PageHeader(
            title: 'الإشعارات',
            subtitle: 'كل تنبيهاتك في مكان واحد',
            action: live.active ? null : const DemoBadge(),
          ),
          if (_loading) ...[
            const SizedBox(height: 120),
            const Center(child: CircularProgressIndicator()),
            const SizedBox(height: 12),
            Center(child: Text('بيحمّل الإشعارات...', style: caption)),
          ] else if (_error)
            Padding(
              padding: const EdgeInsets.all(16),
              child: AppCard(
                child: Column(
                  children: [
                    const Icon(Icons.error_outline,
                        color: AppColors.red, size: 40),
                    const SizedBox(height: 12),
                    Text('حصل خطأ في تحميل الإشعارات', style: titleSm),
                    const SizedBox(height: 4),
                    Text('اتأكد من الاتصال وحاول تاني', style: caption),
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
            )
          else if (_items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: AppCard(
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    children: [
                      const Icon(Icons.notifications_none_outlined,
                          color: AppColors.muted, size: 40),
                      const SizedBox(height: 12),
                      Text('مفيش إشعارات لسه', style: titleSm),
                      const SizedBox(height: 4),
                      Text('تحديثات طلباتك وردود الصيدليات هتظهر هنا',
                          style: caption, textAlign: TextAlign.center),
                    ],
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.only(top: 16, bottom: 24),
                  children: [
                    if (hasUnread && live.active)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: TextButton(
                            onPressed: _readAll,
                            child: Text('تعليم الكل كمقروء',
                                style: t(13,
                                    weight: FontWeight.w700,
                                    color: AppColors.orange)),
                          ),
                        ),
                      ),
                    for (final n in _items) _row(n),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
