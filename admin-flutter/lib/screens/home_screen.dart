import 'package:flutter/material.dart';

import '../api.dart';
import '../config.dart';
import '../models.dart';
import '../push/push.dart';
import 'notifications_screen.dart';
import 'ops_hub_screen.dart';
import 'orders_screen.dart';
import 'prescriptions_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.session,
    required this.onSignOut,
    required this.onSessionExpired,
    this.pushServiceFactory,
  });

  final AdminApi api;
  final Session session;
  final VoidCallback onSignOut;
  final VoidCallback onSessionExpired;
  final PushService Function()? pushServiceFactory;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _ordersKey = GlobalKey<OrdersScreenState>();
  final _rxKey = GlobalKey<PrescriptionsScreenState>();
  final _opsKey = GlobalKey<OpsHubScreenState>();
  final _feedKey = GlobalKey<NotificationsScreenState>();

  int _tab = 0;
  int _unread = 0;
  PushService? _push;
  String? _fcmToken;

  @override
  void initState() {
    super.initState();
    _loadBadge();
    _startPush();
  }

  Future<void> _loadBadge() async {
    try {
      final feed = await widget.api.notifications(limit: 1);
      if (!mounted) return;
      setState(() => _unread = feed.unread);
    } on ApiException catch (e) {
      if (e.isAuthError) widget.onSessionExpired();
    } catch (_) {
      // الجرس مش أساسي لفتح الشاشات.
    }
  }

  Future<void> _startPush() async {
    final push = (widget.pushServiceFactory ?? createPushService)();
    _push = push;
    final token = await push.start(_onPushOpened);
    if (token == null || token.isEmpty) return;
    _fcmToken = token;
    try {
      await widget.api.registerDevice(token);
    } catch (_) {
      // 503 لما الإرسال مش مفعّل على السيرفر: التوكن بيتسجل بعدين مع كل فتحة.
    }
  }

  void _onPushOpened(String kind, String? oid) {
    if (!mounted) return;
    final tab = kind == 'admin_rx' ? 1 : 0;
    setState(() => _tab = tab);
    if (tab == 0) {
      _ordersKey.currentState?.reload();
    } else {
      _rxKey.currentState?.reload();
    }
    _loadBadge();
  }

  Future<void> _refreshCurrent() async {
    switch (_tab) {
      case 0:
        await _ordersKey.currentState?.reload();
        break;
      case 1:
        await _rxKey.currentState?.reload();
        break;
      default:
        await _feedKey.currentState?.reload();
    }
    await _loadBadge();
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('خروج من الحساب'),
        content: const Text('هتحتاج تدخل رقمك وكلمة المرور تاني.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('خروج')),
        ],
      ),
    );
    if (ok != true) return;
    final token = _fcmToken;
    if (token != null) {
      try {
        await widget.api.unregisterDevice(token);
      } catch (_) {
        // لو فشل، السيرفر هيبطل يبعت للتوكن القديم مع أول تسجيل جديد.
      }
    }
    await _push?.stop();
    try {
      await widget.api.logout();
    } catch (_) {
      // الجلسة بتتمسح محليًا على أي حال.
    }
    widget.onSignOut();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.session.name.isEmpty ? 'حساب الإدارة' : widget.session.name;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(AppConfig.appName),
            Text(
              name,
              style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w500),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _refreshCurrent,
            icon: const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'خروج',
            onPressed: _confirmSignOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          OrdersScreen(
            key: _ordersKey,
            api: widget.api,
            onSessionExpired: widget.onSessionExpired,
          ),
          PrescriptionsScreen(
            key: _rxKey,
            api: widget.api,
            onSessionExpired: widget.onSessionExpired,
          ),
          OpsHubScreen(
            key: _opsKey,
            api: widget.api,
            onSessionExpired: widget.onSessionExpired,
            // الموظف بيشوف قراءة بس — السيرفر بيرفض أزرار التدخل عليه 403.
            canAct: widget.session.role == 'admin',
            // التحديث التلقائي بيشتغل للتاب المختار بس
            active: _tab == 2,
            onOpenRx: () => setState(() => _tab = 1),
            onOpenOrder: () => setState(() => _tab = 0),
          ),
          NotificationsScreen(
            key: _feedKey,
            api: widget.api,
            onSessionExpired: widget.onSessionExpired,
            onUnreadChanged: (unread) {
              if (unread != _unread) setState(() => _unread = unread);
            },
            onShowNeeds: () {
              setState(() => _tab = 1);
              _rxKey.currentState?.selectNeeds();
            },
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) {
          setState(() => _tab = index);
          if (index == 3) _loadBadge();
        },
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.delivery_dining_outlined),
            selectedIcon: Icon(Icons.delivery_dining),
            label: 'الطلبات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.medication_outlined),
            selectedIcon: Icon(Icons.medication),
            label: 'الروشتات',
          ),
          const NavigationDestination(
            icon: Icon(Icons.dashboard_customize_outlined),
            selectedIcon: Icon(Icons.dashboard_customize),
            label: 'المركز',
          ),
          NavigationDestination(
            icon: _unread > 0
                ? Badge(label: Text('$_unread'), child: const Icon(Icons.notifications_outlined))
                : const Icon(Icons.notifications_outlined),
            selectedIcon: _unread > 0
                ? Badge(label: Text('$_unread'), child: const Icon(Icons.notifications))
                : const Icon(Icons.notifications),
            label: 'التنبيهات',
          ),
        ],
      ),
    );
  }
}
