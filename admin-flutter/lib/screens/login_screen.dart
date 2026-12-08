import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../config.dart';
import '../models.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.api,
    required this.onSignedIn,
    this.notice,
  });

  final AdminApi api;
  final ValueChanged<Session> onSignedIn;

  /// رسالة تظهر فوق الفورم (جلسة انتهت / حساب مش إدارة).
  final String? notice;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.login(_phone.text.trim(), _password.text);
      final me = await widget.api.me();
      final role = '${me['role'] ?? ''}';
      if (!AppConfig.isAdminRole(role)) {
        try {
          await widget.api.logout();
        } catch (_) {
          // تسجيل خروج أفضل جهد — القرار نفسه مش متوقف عليه.
        }
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = 'الحساب ده مش حساب إدارة. التطبيق ده للأدمن فقط.';
        });
        return;
      }
      if (!mounted) return;
      widget.onSignedIn(Session(
        token: widget.api.token ?? '',
        role: role,
        name: '${me['name'] ?? ''}',
        phone: '${me['phone'] ?? _phone.text.trim()}',
      ));
    } on ApiException catch (e) {
      if (!mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final notice = widget.notice;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    width: 84,
                    height: 84,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: kNavy,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(Icons.admin_panel_settings, color: Colors.white, size: 44),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    AppConfig.appName,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: kNavy),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'طلبات الدليفري والروشتات — للأدمن فقط',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Color(0xFF5B6B84)),
                  ),
                  const SizedBox(height: 26),
                  if (notice != null && notice.isNotEmpty) ...[
                    _Banner(text: notice, color: const Color(0xFF1565C0)),
                    const SizedBox(height: 12),
                  ],
                  if (_error != null && _error!.isNotEmpty) ...[
                    _Banner(text: _error!, color: const Color(0xFFB3261E)),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textDirection: TextDirection.ltr,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(15),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'رقم الموبايل',
                      prefixIcon: Icon(Icons.phone_android),
                    ),
                    validator: (v) =>
                        (v == null || v.trim().length < 8) ? 'اكتب رقم الموبايل' : null,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _password,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'كلمة المرور',
                      prefixIcon: Icon(Icons.lock_outline),
                    ),
                    onFieldSubmitted: (_) => _submit(),
                    validator: (v) =>
                        (v == null || v.isEmpty) ? 'اكتب كلمة المرور' : null,
                  ),
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : const Text('دخول'),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'الحسابات العادية (عميل/مندوب/صيدلية) مش بتدخل التطبيق ده.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF7A8699)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 13.5, fontWeight: FontWeight.w700),
      ),
    );
  }
}
