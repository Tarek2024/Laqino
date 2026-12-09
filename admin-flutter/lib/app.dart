import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'api.dart';
import 'config.dart';
import 'models.dart';
import 'push/push.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'session_store.dart';
import 'theme.dart';

class AdminApp extends StatelessWidget {
  const AdminApp({
    super.key,
    required this.store,
    required this.apiFactory,
    this.pushServiceFactory,
  });

  final SessionStore store;
  final AdminApi Function(String? token) apiFactory;
  final PushService Function()? pushServiceFactory;

  /// المسارات الوحيدة في التطبيق — كلها شاشات إدارة. مفيش مسار لواجهة
  /// المستخدم العادي ولا deep link بيودي عليها (شرط المالك).
  static const Map<String, String> routes = {'/': 'AuthGate'};

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: adminTheme(),
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: AuthGate(
        store: store,
        apiFactory: apiFactory,
        pushServiceFactory: pushServiceFactory,
      ),
    );
  }
}

/// بوابة الدخول: مفيش أي حالة بتوصل لواجهة المستخدم.
/// - مفيش جلسة → شاشة دخول الأدمن.
/// - جلسة محفوظة → يتأكد من الدور عبر /api/me قبل أي شاشة.
/// - دور مش إداري أو 401 → يمسح الجلسة ويرجّع شاشة دخول الأدمن.
class AuthGate extends StatefulWidget {
  const AuthGate({
    super.key,
    required this.store,
    required this.apiFactory,
    this.pushServiceFactory,
  });

  final SessionStore store;
  final AdminApi Function(String? token) apiFactory;
  final PushService Function()? pushServiceFactory;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  AdminApi? _api;
  Session? _session;
  bool _busy = true;
  String? _notice;

  /// فشل غير 401 وقت فتح الجلسة: الجلسة المحفوظة تفضل زي ما هي، والشاشة تعرض إعادة محاولة
  /// بدل ما الأدمن يتطرد عشان النت اتقطع لحظة.
  String? _retry;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    if (mounted) setState(() { _busy = true; _retry = null; });
    final saved = await widget.store.read();
    if (saved == null) {
      if (!mounted) return;
      setState(() {
        _api = widget.apiFactory(null);
        _busy = false;
      });
      return;
    }
    final api = widget.apiFactory(saved.token);
    try {
      final me = await api.me();
      final role = '${me['role'] ?? ''}';
      if (!AppConfig.isAdminRole(role)) {
        await widget.store.clear();
        if (!mounted) return;
        setState(() {
          _api = widget.apiFactory(null);
          _busy = false;
          _notice = 'الحساب ده مش حساب إدارة.';
        });
        return;
      }
      final session = saved.copyWith(
        role: role,
        name: '${me['name'] ?? saved.name}',
        phone: '${me['phone'] ?? saved.phone}',
      );
      await widget.store.write(session);
      if (!mounted) return;
      setState(() {
        _session = session;
        _api = api;
        _busy = false;
        _notice = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        // 401 بس هي اللي بتلغي الجلسة
        await widget.store.clear();
        if (!mounted) return;
        setState(() {
          _api = widget.apiFactory(null);
          _busy = false;
          _notice = 'انتهت الجلسة، سجّل الدخول من جديد.';
        });
        return;
      }
      // 500/502/رد مش مفهوم: الجلسة سليمة، ما نمسحهاش
      setState(() {
        _api = api;
        _busy = false;
        _notice = null;
        _retry = e.message;
      });
    } catch (_) {
      // مفيش نت: الجلسة المحفوظة تفضل، والشاشة توري إعادة محاولة بدل شاشة دخول
      if (!mounted) return;
      setState(() {
        _api = api;
        _busy = false;
        _notice = null;
        _retry = 'مفيش اتصال بالسيرفر، اتأكد من النت';
      });
    }
  }

  Future<void> _signedIn(Session session) async {
    await widget.store.write(session);
    if (!mounted) return;
    setState(() {
      _session = session;
      _notice = null;
      _retry = null;
    });
  }

  Future<void> _expire() async {
    await widget.store.clear();
    if (!mounted) return;
    setState(() {
      _session = null;
      _api = widget.apiFactory(null);
      _notice = 'انتهت الجلسة، سجّل الدخول من جديد.';
    });
  }

  Future<void> _signOut() async {
    await widget.store.clear();
    if (!mounted) return;
    setState(() {
      _session = null;
      _api = widget.apiFactory(null);
      _notice = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final api = _api;
    if (_busy || api == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final retry = _retry;
    if (retry != null) {
      return Scaffold(
        key: const ValueKey('admin-retry'),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off, size: 42, color: Color(0xFFB3261E)),
                const SizedBox(height: 10),
                const Text('مقدرناش نتأكد من الجلسة', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(retry, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 8),
                const Text('جلسة الأدمن لسه محفوظة — مش محتاج تسجّل دخول تاني.',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.black45)),
                const SizedBox(height: 14),
                FilledButton(onPressed: _restore, child: const Text('إعادة المحاولة')),
              ],
            ),
          ),
        ),
      );
    }
    final session = _session;
    if (session == null) {
      return LoginScreen(
        key: const ValueKey('admin-login'),
        api: api,
        notice: _notice,
        onSignedIn: _signedIn,
      );
    }
    return HomeScreen(
      key: const ValueKey('admin-home'),
      api: api,
      session: session,
      onSignOut: _signOut,
      onSessionExpired: _expire,
      pushServiceFactory: widget.pushServiceFactory,
    );
  }
}
