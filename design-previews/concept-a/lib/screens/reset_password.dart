import '../ui.dart';
import '../theme.dart';
import '../live.dart';
import 'verify_phone.dart';
import '../phone_input.dart';

/// Password reset, same two paths as main's web (POST /password/reset):
///  1) via WhatsApp: verify/start purpose=reset, then {phone, wa:true, new_password}
///  2) with the 8-digit admin code: {phone, code, new_password}
class ResetPasswordScreen extends StatefulWidget {
  final String initialPhone;
  const ResetPasswordScreen({super.key, this.initialPhone = ''});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  late final _phone = TextEditingController(text: widget.initialPhone);
  final _code = TextEditingController();
  final _pass = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _pass.dispose();
    super.dispose();
  }

  bool _validate() {
    final ph = _phone.text.trim();
    final phErr = phoneFormatError(ph);
    if (phErr != null) {
      showAppSnack(context, phErr, icon: Icons.info_outline);
      return false;
    }
    if (_pass.text.length < 8) {
      showAppSnack(context, 'كلمة المرور 8 أحرف على الأقل',
          icon: Icons.info_outline);
      return false;
    }
    return true;
  }

  Future<void> _finish(String? err) async {
    if (!mounted) return;
    if (err == null) {
      showAppSnack(context, 'تم تغيير كلمة المرور، سجّل الدخول بها الآن',
          icon: Icons.check_circle_outline);
      Navigator.pop(context, true);
    } else {
      showAppSnack(context, err, icon: Icons.error_outline);
    }
  }

  Future<void> _viaWhatsApp() async {
    if (_busy || !_validate()) return;
    final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
            builder: (ctx) {
              AppLangScope.of(ctx);
              return AppDirectionality(child: VerifyPhoneScreen(
                    phone: _phone.text.trim(), purpose: 'reset'));
            }));
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final err = await live.resetPassword(_phone.text, _pass.text);
    if (mounted) setState(() => _busy = false);
    await _finish(err);
  }

  Future<void> _viaCode() async {
    if (_busy || !_validate()) return;
    if (_code.text.trim().isEmpty) {
      showAppSnack(context, 'اكتب كود الإدارة (8 أرقام)',
          icon: Icons.info_outline);
      return;
    }
    setState(() => _busy = true);
    final err =
        await live.resetPassword(_phone.text, _pass.text, code: _code.text);
    if (mounted) setState(() => _busy = false);
    await _finish(err);
  }

  InputDecoration _d(String l) => InputDecoration(
      labelText: tr(l),
      filled: true,
      fillColor: AppColors.card,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)));

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    AppLangScope.of(context);
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          foregroundColor: AppColors.navy,
          title: Text('استعادة كلمة المرور',
              style: t(17, weight: FontWeight.w800, color: AppColors.heading))),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Text(
            'الأسهل: اكتب رقمك وكلمة المرور الجديدة واضغط «استعادة عبر واتساب»، وابعت الكود من نفس الرقم. أو تواصل مع الإدارة وستعطيك كودًا من 8 أرقام صالحًا 30 دقيقة.',
            style: t(14, weight: FontWeight.w600)),
        const SizedBox(height: 16),
        TextField(
            key: const Key('reset-phone'),
            controller: _phone,
            keyboardType: TextInputType.phone,
            inputFormatters: phoneInputFormatters,
            textDirection: TextDirection.ltr,
            decoration: _d('رقم الهاتف')),
        const SizedBox(height: 12),
        TextField(
            key: const Key('reset-code'),
            controller: _code,
            keyboardType: TextInputType.number,
            maxLength: 8,
            decoration: _d('كود الاستعادة (8 أرقام) — لطريقة الإدارة فقط')),
        TextField(
            key: Key('reset-pass'),
            controller: _pass,
            obscureText: true,
            decoration: _d('كلمة المرور الجديدة (8 أحرف على الأقل)')),
        SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton(
              key: Key('reset-wa'),
              onPressed: _busy ? null : _viaWhatsApp,
              style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
              child: Text('استعادة عبر واتساب')),
        ),
        SizedBox(height: 10),
        SizedBox(
          height: 48,
          child: OutlinedButton(
              key: Key('reset-admin'),
              onPressed: _busy ? null : _viaCode,
              child: const Text('تغيير بكود الإدارة')),
        ),
      ]),
    );
  }
}
