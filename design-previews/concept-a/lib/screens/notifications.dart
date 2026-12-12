import '../ui.dart';
import '../data.dart';
import '../live.dart';
import 'order_router.dart';
import '../page.dart';
import '../theme.dart';
import 'my_delivery_orders.dart';
import 'delivery_live.dart';
import 'my_listings_live.dart';
import 'inquiries_live.dart';
import 'rx_router.dart';
import 'chat_list.dart';
import 'circle/circle_home.dart';
import 'circle/request_detail_live.dart';
import 'courier_dashboard.dart';
import 'join.dart';
import 'pharmacy_dashboard.dart';
import 'pharmacy_live.dart';
import 'shop_dashboard.dart';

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
  // اللي الإشعار بيتكلم عنه: نفس ref_type/ref_id اللي السيرفر بيبعته.
  final String refType;
  final int? refId;
  final String link; // link الإشعار من السيرفر (pharmacy / orders / courier / admin:...)
  const _Item(this.id, this.title, this.body, this.time, this.icon, this.color,
      {this.unread = false,
      this.tracking = false,
      this.orderId,
      this.orderKind = OrderKind.delivery,
      this.refType = '',
      this.refId,
      this.link = ''});
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _loading = true;
  bool _error = false;
  List<_Item> _items = [];
  bool _moreLoading = false;
  bool _hasMore = true;
  bool _moreError = false;

  /// الصفحة الأقدم: before=<أصغر id> (السيرفر بيرجّع الأحدث للأقدم).
  Future<void> _more() async {
    if (_moreLoading || !_hasMore || !live.active) return;
    final ids = _items.map((i) => i.id).whereType<int>();
    if (ids.isEmpty) return;
    setState(() {
      _moreLoading = true;
      _moreError = false;
    });
    try {
      final r = await live.client
          .notifications(limit: 30, before: ids.reduce((a, b) => a < b ? a : b));
      final raw = (r['items'] as List?) ?? const [];
      final add = [for (final m in raw.whereType<Map>()) _fromMap(m)];
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...add];
        _hasMore = add.length >= 30;
      });
    } catch (_) {
      // ما نقفلش الزر من غير ما نقول للمستخدم: نعلّم المحاولة كفاشلة ونخلي الزر يعيد.
      if (mounted) setState(() => _moreError = true);
    }
    if (mounted) setState(() => _moreLoading = false);
  }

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
      // مفيش سيرفر: مفيش إشعارات وهمية — بنقول إن مفيش إشعارات.
      if (!mounted) return;
      setState(() {
        _items = const [];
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
    // إنجليزي: العنوان بيتترجم من النوع (kind) — مش من نص السيرفر العربي.
    final kindTitle = notifKindText(kind);
    final enBody = m['ref_id'] is int ? '#${m['ref_id']}' : '';
    return _Item(
      m['id'] is int ? m['id'] as int : null,
      kindTitle.isNotEmpty ? kindTitle : '${m['title'] ?? ''}',
      kindTitle.isNotEmpty ? enBody : '${m['body'] ?? ''}'.trim(),
      _ago(m['created_at']),
      icon,
      color,
      unread: m['read'] is bool ? !(m['read'] as bool) : m['read_at'] == null,
      // نوع الطلب من ref_type بتاع الإشعار: cart_order = سلة، order = توصيل عادي
      orderId: m['ref_id'] is int &&
              (m['ref_type'] == 'order' || m['ref_type'] == 'cart_order') &&
              (kind == 'order.status' || kind.startsWith('cart.'))
          ? m['ref_id'] as int
          : null,
      orderKind: orderKindOf(refType: '${m['ref_type'] ?? ''}'),
      refType: '${m['ref_type'] ?? ''}',
      refId: m['ref_id'] is int ? m['ref_id'] as int : null,
      link: '${m['link'] ?? ''}',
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
    if (ts is! int || ts <= 0) return '';
    final d = DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts;
    if (d < 60) return 'الآن';
    if (d < 3600) return trArgs('{0} د', [d ~/ 60]);
    if (d < 86400) return trArgs('{0} س', [d ~/ 3600]);
    return trArgs('{0} ي', [d ~/ 86400]);
  }

  /// بيفتح اللي الإشعار بيتكلم عنه، وبيعلّمه مقروء.
  Future<void> _open(_Item n) async {
    final nav = Navigator.of(context);
    _markRead(n);
    final id = n.refId;
    final toPharmacy = n.link == 'pharmacy';
    // طلبات السلة (refType=cart_order) كانت بتفتح تتبع العميل دايمًا حتى لو الإشعار للمحل أو
    // المندوب أو الصيدلية، فتطلع «الطلب غير موجود» لغير صاحب الطلب. بنوجّهها بنفس link بتاع
    // إشعارات التوصيل: المحل للوحته، المندوب للوحته، الصيدلية للوحتها، والعميل للتتبع.
    final orderish = n.refType == 'order' || n.refType == 'cart_order';
    switch (n.refType) {
      case 'order':
      case 'cart_order':
        // إشعارات الطلب اللي مش للعميل: الصيدلية (طلب توصيل من ردّها) ترجع
        // لتاب توصيلاتها، والمحل للوحته، والمندوب للوحته — تتبع العميل
        // بيطلّع «الطلب غير موجود» لغير صاحب الطلب.
        if (orderish && toPharmacy) {
          nav.push(MaterialPageRoute(
              builder: (_) => const PharmacyDashboardScreen(initialTab: 3)));
          return;
        }
        if (orderish && n.link == 'shoporders') {
          nav.push(MaterialPageRoute(builder: (_) => const ShopDashboardScreen()));
          return;
        }
        if (orderish && n.link == 'courier') {
          // للمندوب: اللوحة على الطلب نفسه في «طلبي الحالي». التوصيل والسلة
          // ليهم مساحتين أرقام مختلفتين، فكل نوع بيروح حقله.
          openCourierOrder(context,
              deliveryOrderId: n.refType == 'cart_order' ? null : id,
              cartOrderId: n.refType == 'cart_order' ? id : null,
              initialTab: 1);
          return;
        }
        if (id != null) {
          openOrderTracking(context, id, orderKindOf(refType: n.refType),
              seedTitle: n.title, seedBody: n.body);
          return;
        }
      case 'prescription':
        if (id != null) {
          // نفس الشاشة اللي «ردود على روشتتك» بتوصلها، بنفس الرقم.
          openRxReplies(context, id);
          return;
        }
      case 'listing':
        nav.push(MaterialPageRoute(builder: (_) => const MyListingsPage()));
        return;
      case 'inquiry':
        // إشعار استفسار: الصيدلية لتاب استفساراتها في لوحتها، والعميل لقايمة «استعلاماتي».
        if (n.link == 'pharmacy') {
          nav.push(MaterialPageRoute(
              builder: (_) => const PharmacyDashboardScreen(initialTab: 1)));
          return;
        }
        nav.push(MaterialPageRoute(builder: (_) => const MedicineInquiriesPage()));
        return;
      case 'delivery_order':
        // إشعار دليفري للصيدلية (delivery_order): تابات الدليفري في لوحة
        // الصيدلية — نفس مسار order_update + link=pharmacy.
        nav.push(MaterialPageRoute(
            builder: (_) => PharmacyDashboardScreen(
                initialTab: 3, focusDeliveryId: n.refId)));
        return;
      case 'courier_order':
        // «طلب متاح» وتحديث طلب للمندوب: لوحة المندوب على الطلب نفسه.
        // الطلب المتاح مكانه تاب «متاح» (0)، واللوحة بتنقل نفسها لـ«طلبي
        // الحالي» لو الطلب بقى مع المندوب — الرقم هو اللي بيحدد مش التاب.
        openCourierOrder(context,
            deliveryOrderId: (id != null && id > 0) ? id : null);
        return;
      case 'community_request':
      case 'community':
        // إشعار الدايرة: بالطلب لو فيه رقم، وإلا صفحة الدايرة (id_queue وغيره).
        nav.push(MaterialPageRoute(
            builder: (_) => (id != null && id > 0)
                ? CircleRequestLivePage(requestId: id)
                : const CircleHomePage()));
        return;
      case 'chat':
        nav.push(MaterialPageRoute(builder: (_) => ChatListScreen(openThreadId: id)));
        return;
      case 'topup':
        // شحن رصيد المندوب → لوحة المندوب على تاب المحفظة.
        nav.push(MaterialPageRoute(
            builder: (_) => const CourierDashboardScreen(initialTab: 2)));
        return;
      case 'exchange':
        // سوق الرواكد (تاب 4) للصيدلية. إشعارات الأدمن (admin:exchange) مالهاش شاشة هنا.
        if (toPharmacy) {
          nav.push(MaterialPageRoute(
              builder: (_) => const PharmacyDashboardScreen(initialTab: 4)));
          return;
        }
      case 'product_order':
        // طلب جديد للصيدلية → لوحتها؛ تحديث لعميل → طلبات المنتجات بتاعتي.
        nav.push(MaterialPageRoute(
            builder: (_) => toPharmacy
                ? const PharmacyDashboardScreen()
                : MyProductOrdersPage(focusOrderId: id)));
        return;
      case 'product':
        if (toPharmacy) {
          nav.push(MaterialPageRoute(builder: (_) => const PharmacyDashboardScreen()));
          return;
        }
      case 'application':
      case 'couriers':
      case 'courier':
      case 'providers':
        // طلب الانضمام (مندوب/صيدلية): حالة الطلب في «طلبات الانضمام».
        nav.push(MaterialPageRoute(builder: (_) => const JoinApplicationsPage()));
        return;
    }
    // ديمو (مفيش سيرفر): الطلبات بس اللي ليها شاشة.
    if (!live.active && n.tracking) {
      nav.push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage()));
    }
  }

  Future<void> _markRead(_Item n) async {
    if (n.id != null && n.unread) {
      setState(() {
        _items = [
          for (final i in _items)
            i.id == n.id
                ? _Item(i.id, i.title, i.body, i.time, i.icon, i.color,
                    tracking: i.tracking,
                    orderId: i.orderId,
                    orderKind: i.orderKind,
                    refType: i.refType,
                    refId: i.refId,
              link: i.link)
                : i
        ];
      });
      try {
        await live.client.notificationRead(n.id!);
      } catch (_) {
        try {
          await live.client.markNotificationsRead(ids: [n.id!]);
        } catch (_) {}
      }
      live.refreshNotifCount();
    }
  }

  Future<void> _readAll() async {
    setState(() {
      _items = [
        for (final i in _items)
          _Item(i.id, i.title, i.body, i.time, i.icon, i.color,
              tracking: i.tracking,
              orderId: i.orderId,
              orderKind: i.orderKind,
              refType: i.refType,
              refId: i.refId,
              link: i.link)
      ];
    });
    try {
      await live.client.notificationsReadAll();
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
    AppLangScope.of(context);
    final hasUnread = _items.any((i) => i.unread);
    return PageScaffold(
      child: Column(
        children: [
          PageHeader(
            title: 'الإشعارات',
            subtitle: 'كل تنبيهاتك في مكان واحد',
            action: null,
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
                      Icon(Icons.notifications_none_outlined,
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
                    if (_hasMore && live.active)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
                        child: Column(children: [
                          if (_moreError)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(tr('تعذر تحميل الأقدم — جرّب تاني'),
                                  key: const Key('notif_more_error'),
                                  style: t(12, color: AppColors.red)),
                            ),
                          Center(
                          child: _moreLoading
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2))
                              : TextButton(
                                  onPressed: _more,
                                  child: Text('تحميل الأقدم',
                                      style: t(13,
                                          weight: FontWeight.w700,
                                          color: AppColors.orange)),
                                ),
                        ),
                        ]),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
