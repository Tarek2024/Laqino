import 'package:flutter/material.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_home.dart';

/// Circle a9 — invite-code screen (demo only, not wired in yet).
/// Demo data inline; no API calls. The circle endpoints shape has not
/// arrived from Ahmed yet.
///
/// Demo codes (shown on screen): 4821 joins, 7777 already a member,
/// 5555 pending request, anything else is a wrong code.
enum _InviteState { idle, wrong, member, pending, ok }

class CircleInvitePage extends StatefulWidget {
  const CircleInvitePage({super.key});

  @override
  State<CircleInvitePage> createState() => _CircleInvitePageState();
}

class _CircleInvitePageState extends State<CircleInvitePage> {
  final _codeCtl = TextEditingController();
  _InviteState _state = _InviteState.idle;

  @override
  void dispose() {
    _codeCtl.dispose();
    super.dispose();
  }

  void _checkCode() {
    final code = _codeCtl.text.trim();
    setState(() {
      if (code.isEmpty) {
        _state = _InviteState.idle;
      } else if (code == '4821') {
        _state = _InviteState.ok;
      } else if (code == '7777') {
        _state = _InviteState.member;
      } else if (code == '5555') {
        _state = _InviteState.pending;
      } else {
        _state = _InviteState.wrong;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'الدايرة',
            subtitle: 'دعوة للانضمام لدايرة منطقتك',
            action: DemoBadge(),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.group_outlined,
                              color: AppColors.orange),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text('إيه هي الدايرة؟', style: titleSm)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'الدايرة هي جيران منطقتك: تطلب منهم وتساعدهم، من غير وسيط.',
                        style: body,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'القواعد: الطلبات الصغيرة بس، الدفع كاش عند الاستلام، وأي مخالفة بتخصم من نقاط الثقة.',
                        style: body,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'كود الدعوة'),
                const SizedBox(height: 12),
                TextField(
                  controller: _codeCtl,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    hintText: 'اكتب كود الدعوة',
                    hintStyle: t(14, color: AppColors.muted),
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
                Text(
                  'للتجربة: 4821 يقبلك، 7777 عضو بالفعل، 5555 طلب معلّق.',
                  style: caption,
                ),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'ادخل الدايرة',
                  icon: Icons.login_outlined,
                  onTap: _checkCode,
                ),
                const SizedBox(height: 16),
                if (_state == _InviteState.wrong)
                  _stateCard(
                    icon: Icons.error_outlined,
                    color: AppColors.red,
                    title: 'الكود غلط',
                    text:
                        'اتأكد من الكود وحاول تاني، أو اطلب كود جديد من حد من جيرانك.',
                  ),
                if (_state == _InviteState.member) ...[
                  _stateCard(
                    icon: Icons.check_circle_outlined,
                    color: AppColors.green,
                    title: 'إنت عضو بالفعل',
                    text: 'إنت عضو في الدايرة دي بالفعل، ومش محتاج كود تاني.',
                  ),
                  const SizedBox(height: 12),
                  OrangeButton(
                    label: 'افتح الدايرة',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CircleHomePage()),
                    ),
                  ),
                ],
                if (_state == _InviteState.pending)
                  _stateCard(
                    icon: Icons.hourglass_top_outlined,
                    color: const Color(0xFFB45309),
                    title: 'طلبك معلّق',
                    text: 'طلبك مستني موافقة أمين الدايرة، وهيرد عليك قريب.',
                  ),
                if (_state == _InviteState.ok) ...[
                  _stateCard(
                    icon: Icons.celebration_outlined,
                    color: AppColors.green,
                    title: 'أهلًا بيك في الدايرة',
                    text: 'الكود صح، وبقيت عضو في دايرة مركز الرياض.',
                  ),
                  const SizedBox(height: 12),
                  OrangeButton(
                    label: 'افتح الدايرة',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CircleHomePage()),
                    ),
                  ),
                ],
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
