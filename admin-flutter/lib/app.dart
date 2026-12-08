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

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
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
      await widget.store.clear();
      if (!mounted) return;
      setState(() {
        _api = widget.apiFactory(null);
        _busy = false;
        _notice = e.isAuthError ? 'انتهت الجلسة، سجّل الدخول من جديد.' : null;
      });
    } catch (_) {
      // مفيش نت فمنقدرش نتأكد من الدور: شاشة دخول الأدمن، مش أي واجهة تانية.
      await widget.store.clear();
      if (!mounted) return;
      setState(() {
        _api = widget.apiFactory(null);
        _busy = false;
        _notice = 'مفيش اتصال بالسيرفر، سجّل الدخول من جديد.';
      });
    }
  }

  Future<void> _signedIn(Session session) async {
    await widget.store.write(session);
    if (!mounted) return;
    setState(() {
      _session = session;
      _notice = null;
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
