import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../page.dart';
import '../../theme.dart';

/// Circle a9 — delivery code (demo only, not wired in yet).
/// Demo data inline; no API calls.
///
/// The owner's code is 483920 (shown on screen for the demo).
/// The recipient enters the code: correct → success, wrong → error
/// with attempts left, 3 wrong tries → locked.
class CircleDeliveryCodePage extends StatefulWidget {
  const CircleDeliveryCodePage({super.key});

  @override
  State<CircleDeliveryCodePage> createState() =>
      _CircleDeliveryCodePageState();
}

class _CircleDeliveryCodePageState extends State<CircleDeliveryCodePage> {
  final _codeCtl = TextEditingController();
  int _attemptsLeft = 3;
  bool _success = false;
  bool _wrong = false;

  bool get _locked => _attemptsLeft <= 0;

  @override
  void dispose() {
    _codeCtl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_locked || _success) return;
    final code = _codeCtl.text.trim();
    if (code == '483920') {
      setState(() {
        _success = true;
        _wrong = false;
      });
    } else {
      setState(() {
        _attemptsLeft -= 1;
        _wrong = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'كود التسليم',
            subtitle: 'تأكيد استلام الطلب',
            action: DemoBadge(),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(title: 'كود طلبك'),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.navy,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text('قول الكود ده للمستلم لما يسلمك الطلب',
                          style: t(13,
                              weight: FontWeight.w600,
                              color: Colors.white70)),
                      const SizedBox(height: 10),
                      Text('483920',
                          style: t(34,
                              weight: FontWeight.w900,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      TonalButton(
                        label: 'انسخ الكود',
                        icon: Icons.copy_outlined,
                        onTap: () async {
                          await Clipboard.setData(
                              const ClipboardData(text: '483920'));
                          if (context.mounted) {
                            showAppSnack(context, 'الكود اتنسخ');
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: 'إدخال الكود'),
                const SizedBox(height: 12),
                TextField(
                  controller: _codeCtl,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  enabled: !_locked && !_success,
                  decoration: InputDecoration(
                    hintText: 'اكتب كود التسليم (6 أرقام)',
                    hintStyle: t(14, color: AppColors.muted),
                    counterText: '',
                    filled: true,
                    fillColor: Colors.white,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.orange)),
                  ),
                ),
                const SizedBox(height: 8),
                Text('للتجربة: الكود الصح 483920.', style: caption),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'تأكيد الاستلام',
                  icon: Icons.check_outlined,
                  onTap: (_locked || _success) ? null : _confirm,
                ),
                const SizedBox(height: 16),
                if (_wrong && !_success && !_locked)
                  _stateCard(
                    icon: Icons.error_outlined,
                    color: AppColors.red,
                    title: 'الكود غلط',
                    text:
                        'اتأكد من الكود وحاول تاني. محاولات متبقية: $_attemptsLeft.',
                  ),
                if (_locked)
                  _stateCard(
                    icon: Icons.lock_outlined,
                    color: AppColors.red,
                    title: 'خلصت المحاولات',
                    text:
                        'حاولت 3 مرات بكود غلط. كلم أمين الدايرة عشان يساعدك.',
                  ),
                if (_success)
                  _stateCard(
                    icon: Icons.check_circle_outlined,
                    color: AppColors.green,
                    title: 'تم التسليم بنجاح',
                    text: 'الطلب اتقفل، ونقاط الثقة اتضافت للطرفين.',
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stateCard({
    required IconData icon,
    required Color color,
    required String title,
    required String text,
  }) {
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleSm),
                const SizedBox(height: 4),
                Text(text, style: t(13, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
