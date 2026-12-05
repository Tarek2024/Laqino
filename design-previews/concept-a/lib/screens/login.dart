import '../ui.dart';
import '../theme.dart';
import '../live.dart';
import 'verify_phone.dart';
import 'reset_password.dart';
import '../i18n.dart';
import '../flavor.dart';

/// Screen 1 — Login / signup, rebuilt to the owner's reference:
/// cream background, real logo lockup, navy-pill tabs, outlined fields
/// with floating labels, orange pill CTA, guest link, Google button.
/// No role picker on login — roles live on the signup tab.
class LoginScreen extends StatefulWidget {
  final VoidCallback onLogin;
  const LoginScreen({super.key, required this.onLogin});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _isSignup = false;
  bool _showPass = false;
  bool _showPass2 = false;
  String _role = 'عميل';

  final _phone = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();

  static const roles = [
    ('عميل', Icons.person_outlined),
    ('بائع', Icons.store_outlined),
    ('مقدم طبي', Icons.local_pharmacy_outlined),
    ('دليفري', Icons.delivery_dining_outlined),
  ];

  bool _busy = false;

  /// Real login/registration against the test server. Falls back with an
  /// Arabic message; on success the app enters with live data.
  Future<void> _submit() async {
    if (_busy) return;
    if (_phone.text.trim().isEmpty || _pass.text.isEmpty) {
      showAppSnack(context, 'اكتب رقم الموبايل وكلمة المرور',
          icon: Icons.info_outline);
      return;
    }
    if (_isSignup) {
      // main requires WhatsApp proof of the number before /register (403 otherwise)
      final ph = _phone.text.trim();
      if (!RegExp(r'^01[0125]\d{8}$').hasMatch(ph)) {
        showAppSnack(context, 'رقم الهاتف غير صحيح', icon: Icons.info_outline);
        return;
      }
      if (_pass.text.length < 8) {
        showAppSnack(context, 'كلمة المرور 8 أحرف على الأقل',
            icon: Icons.info_outline);
        return;
      }
      final ok = await Navigator.push<bool>(
          context,
          MaterialPageRoute(
              builder: (_) => AppDirectionality(child: VerifyPhoneScreen(phone: ph, purpose: 'register'))));
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    final err = _isSignup
        ? await live.register(_phone.text, _name.text, _pass.text)
        : await live.login(_phone.text, _pass.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (err == null) {
      widget.onLogin();
    } else {
      showAppSnack(context, err, icon: Icons.error_outline);
    }
  }

  /// Hidden settings: long-press the logo to change the server address.
  Future<void> _serverDialog() async {
    final c = TextEditingController(text: live.baseUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.ltr,
        child: AlertDialog(
          title: const Text('Server URL (test)'),
          content: TextField(
              controller: c,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(hintText: 'https://...')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text('Cancel')),
            TextButton(
                onPressed: () async {
                  // حماية نسخة التجربة: ممنوع تتوجّه لسيرفر الإنتاج.
                  if (AppFlavor.isPreviewOrUnknown &&
                      AppFlavor.isProductionUrl(c.text)) {
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) _productionBlockedDialog();
                    return;
                  }
                  await live.setBase(c.text);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) {
                    showAppSnack(context, 'تم حفظ عنوان السيرفر',
                        icon: Icons.check_circle_outline);
                  }
                },
                child: const Text('Save')),
          ],
        ),
      ),
    );
    c.dispose();
  }

  /// نسخة التجربة مش مسموح لها تسجّل توكنات/مستخدمين على قاعدة الإنتاج.
  Future<void> _productionBlockedDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        key: const Key('production_blocked_dialog'),
        title: Text(tr('مش مسموح')),
        content: Text(tr(
            'نسخة التجربة ممنوعة تتوجّه لسيرفر الإنتاج. غيّر العنوان لسيرفر الاختبار.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('حسنًا'))),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _phone.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  InputDecoration _field(String label,
      {Widget? prefixIcon, Widget? prefix, Widget? suffixIcon}) {
    final navyBorder = BorderSide(color: AppColors.heading, width: 1.5);
    return InputDecoration(
      labelText: tr(label),
      labelStyle: t(14, weight: FontWeight.w600, color: AppColors.muted),
      floatingLabelBehavior: FloatingLabelBehavior.always,
      floatingLabelStyle:
          t(14, weight: FontWeight.w700, color: AppColors.heading),
      prefixIcon: prefixIcon,
      prefix: prefix,
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: AppColors.card,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: navyBorder),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12), borderSide: navyBorder),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.orange, width: 2)),
    );
  }

  Widget _phoneField() {
    return TextField(
      controller: _phone,
      keyboardType: TextInputType.phone,
      textDirection: TextDirection.ltr,
      textAlign: AppSettings.instance.isArabic ? TextAlign.right : TextAlign.left,
      style: t(16, weight: FontWeight.w700),
      decoration: _field('رقم الموبايل',
          prefixIcon: Icon(Icons.phone_android_outlined,
              color: AppColors.heading),
          prefix: Directionality(
            textDirection: TextDirection.ltr,
            child: Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Text('+20',
                  style: t(15,
                      weight: FontWeight.w700, color: AppColors.heading)),
            ),
          )),
    );
  }

  Widget _passwordField({required bool show, required VoidCallback onEye}) {
    return TextField(
      controller: _pass,
      obscureText: !show,
      style: t(16, weight: FontWeight.w700),
      decoration: _field('كلمة المرور',
          prefixIcon:
              Icon(Icons.lock_outlined, color: AppColors.heading),
          suffixIcon: IconButton(
            icon: Icon(
                show
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
                color: AppColors.muted),
            onPressed: onEye,
          )),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Real brand lockup: pin mark + wordmark + tagline.
              GestureDetector(
                  onLongPress: _serverDialog,
                  child: LaqinoLockup(markSize: 112, wordSize: 34)),
              // نسخة التجربة: تحذير ثابت إنها مش نسخة الإنتاج.
              if (AppFlavor.isPreviewKnown)
                Container(
                  key: const Key('preview_banner'),
                  margin: const EdgeInsets.only(top: 12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                      tr('نسخة تجربة — متوصّلة بسيرفر الاختبار بس'),
                      textAlign: TextAlign.center,
                      style: t(12,
                          weight: FontWeight.w700, color: AppColors.heading)),
                ),
              const SizedBox(height: 28),
              // Tabs: active = filled navy pill, inactive = grey text.
              Row(
                children: [
                  Expanded(child: _tabButton('تسجيل الدخول', !_isSignup)),
                  Expanded(child: _tabButton('إنشاء حساب', _isSignup)),
                ],
              ),
              const SizedBox(height: 26),
              if (!_isSignup) ...[
                _phoneField(),
                const SizedBox(height: 16),
                _passwordField(
                    show: _showPass,
                    onEye: () => setState(() => _showPass = !_showPass)),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                            builder: (_) => AppDirectionality(child: ResetPasswordScreen(
                                    initialPhone: _phone.text.trim())))),
                    style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4)),
                    child: Text('نسيت كلمة المرور؟',
                        style: t(13,
                            weight: FontWeight.w700, color: AppColors.heading)),
                  ),
                ),
                const SizedBox(height: 12),
                _primaryButton('تسجيل الدخول'),
              ] else ...[
                TextField(
                  controller: _name,
                  style: t(16, weight: FontWeight.w700),
                  decoration: _field('الاسم الكامل',
                      prefixIcon: Icon(Icons.person_outlined,
                          color: AppColors.heading)),
                ),
                const SizedBox(height: 16),
                _phoneField(),
                const SizedBox(height: 16),
                _passwordField(
                    show: _showPass2,
                    onEye: () => setState(() => _showPass2 = !_showPass2)),
                const SizedBox(height: 16),
                Text('أنت داخل كـ', style: titleSm),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: roles.map((r) {
                    final selected = _role == r.$1;
                    return ChoiceChip(
                      label: Text(r.$1,
                          style: t(14,
                              weight: FontWeight.w700,
                              color:
                                  selected ? Colors.white : AppColors.ink)),
                      avatar: Icon(r.$2,
                          size: 18,
                          color: selected
                              ? Colors.white
                              : AppColors.orange),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: AppColors.navy,
                      backgroundColor: AppColors.card,
                      side: BorderSide(
                          color: selected ? AppColors.navy : AppColors.line,
                          width: 1.5),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      onSelected: (_) => setState(() => _role = r.$1),
                    );
                  }).toList(),
                ),
                if (_role != 'عميل') ...[
                  const SizedBox(height: 8),
                  Text(
                      'التسجيل بيفتح حساب عميل — طلب البائع أو الصيدلية أو المندوب بيتقدّم من «حسابي» بعد الدخول',
                      style: t(12,
                          weight: FontWeight.w600, color: AppColors.muted)),
                ],
                const SizedBox(height: 24),
                _primaryButton('إنشاء الحساب'),
              ],
              const SizedBox(height: 16),
              // Guest entry.
              Center(
                child: TextButton(
                  onPressed: widget.onLogin,
                  child: Text('تصفح كضيف',
                      style: t(14,
                          weight: FontWeight.w800, color: AppColors.heading)),
                ),
              ),
              const SizedBox(height: 8),
              // Continue with Google.
              SizedBox(
                height: 52,
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    showAppSnack(context, 'المتابعة مع Google',
                        icon: Icons.login_outlined);
                    widget.onLogin();
                  },
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppColors.card,
                    side: BorderSide(color: AppColors.heading, width: 1.5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const GoogleGIcon(size: 22),
                      const SizedBox(width: 10),
                      Text('المتابعة مع Google',
                          style: t(15,
                              weight: FontWeight.w800, color: AppColors.ink)),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Center(
                child: Text(
                    'بالدخول أنت توافق على شروط الاستخدام وسياسة الخصوصية',
                    style: t(11, color: AppColors.muted),
                    textAlign: TextAlign.center),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(String label, bool active) {
    final child = Center(
      child: Text(label,
          style: t(15,
              weight: FontWeight.w800,
              color: active ? Colors.white : AppColors.muted)),
    );
    if (active) {
      return Container(
        height: 48,
        decoration: BoxDecoration(
          color: AppColors.navy,
          borderRadius: BorderRadius.circular(999),
        ),
        child: child,
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _isSignup = label == 'إنشاء حساب'),
        borderRadius: BorderRadius.circular(999),
        child: SizedBox(height: 48, child: child),
      ),
    );
  }

  /// Wide filled orange PILL button.
  Widget _primaryButton(String label) {
    return SizedBox(
      height: 54,
      width: double.infinity,
      child: FilledButton(
        onPressed: _busy ? null : _submit,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.orange,
          foregroundColor: AppColors.card,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999)),
        ),
        child: Text(label,
            style: t(17, weight: FontWeight.w800, color: Colors.white)),
      ),
    );
  }
}
