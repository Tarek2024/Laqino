import 'package:flutter/material.dart';
import '../theme.dart';
import '../widgets.dart';

/// Login / sign-up with role selection:
/// عميل / بائع / مقدم طبي / دليفري — roles come from the real app.
class AuthScreen extends StatefulWidget {
  final VoidCallback onEnter;
  const AuthScreen({super.key, required this.onEnter});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isLogin = true;
  String _role = 'عميل';
  final _roles = const ['عميل', 'بائع', 'مقدم طبي', 'دليفري'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                Center(
                  child: Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: const Center(
                      child: Text('ل',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 44,
                              fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Center(
                  child: Text('لاقينو',
                      style: TextStyle(
                          fontSize: 30, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 6),
                const Center(
                  child: Text('كل اللي تحتاجه.. في مكان واحد',
                      style: TextStyle(
                          color: AppColors.muted, fontSize: 14)),
                ),
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: AppTheme.softShadow,
                  ),
                  child: Row(
                    children: [
                      _tab('تسجيل دخول', _isLogin,
                          () => setState(() => _isLogin = true)),
                      _tab('إنشاء حساب', !_isLogin,
                          () => setState(() => _isLogin = false)),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (!_isLogin) ...[
                  const Text('اختر دورك',
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _roles
                        .map((r) => ChoiceChip(
                              label: Text(r),
                              selected: _role == r,
                              onSelected: (_) => setState(() => _role = r),
                              selectedColor: AppColors.orange,
                              labelStyle: TextStyle(
                                color: _role == r
                                    ? Colors.white
                                    : AppColors.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: AppColors.line),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  const TextField(
                    decoration: InputDecoration(
                        hintText: 'الاسم بالكامل',
                        prefixIcon: Icon(Icons.person_outline)),
                  ),
                  const SizedBox(height: 12),
                ],
                const TextField(
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                      hintText: 'رقم الموبايل  01xxxxxxxxx',
                      prefixIcon: Icon(Icons.phone_android_outlined)),
                ),
                const SizedBox(height: 12),
                const TextField(
                  obscureText: true,
                  decoration: InputDecoration(
                      hintText: 'كلمة المرور',
                      prefixIcon: Icon(Icons.lock_outline)),
                ),
                if (_isLogin)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () {},
                      child: const Text('نسيت كلمة المرور؟',
                          style: TextStyle(
                              color: AppColors.orange,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                const SizedBox(height: 8),
                OrangeButton(
                  _isLogin ? 'تسجيل الدخول' : 'إنشاء الحساب',
                  icon: Icons.arrow_back,
                  onPressed: widget.onEnter,
                ),
                const SizedBox(height: 16),
                Row(
                  children: const [
                    Expanded(child: Divider(color: AppColors.line)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('أو',
                          style: TextStyle(color: AppColors.muted)),
                    ),
                    Expanded(child: Divider(color: AppColors.line)),
                  ],
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: widget.onEnter,
                  icon: const Icon(Icons.g_mobiledata, size: 26),
                  label: const Text('المتابعة مع Google'),
                ),
                const SizedBox(height: 12),
                const Center(
                  child: Text(
                    'بالمتابعة أنت توافق على الشروط وسياسة الخصوصية',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(String label, bool active, VoidCallback onTap) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: active ? AppColors.orange : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(label,
                  style: TextStyle(
                      color: active ? Colors.white : AppColors.muted,
                      fontWeight: FontWeight.w800,
                      fontSize: 14)),
            ),
          ),
        ),
      );
}
