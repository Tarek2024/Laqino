import '../../ui.dart';
import 'package:flutter/services.dart';
import '../../live.dart';
import '../../page.dart';
import 'circle_live.dart';
import '../../theme.dart';
import 'circle_home.dart';

/// Circle a9 + a11 — invite-code screen.
///
/// a11: the invite code is 8 hex chars (maxLength 8). The code is
/// checked against the server; there are no built-in demo codes or
/// nicknames. Without a live connection the screen says so instead
/// of faking a result.
enum _InviteState {
  idle,
  wrong,
  member,
  pending,
  ok,
  used,
  regionClosed,
  nickTaken,
  nickMember,
}

class CircleInvitePage extends StatefulWidget {
  const CircleInvitePage({super.key});

  @override
  State<CircleInvitePage> createState() => _CircleInvitePageState();
}

class _CircleInvitePageState extends State<CircleInvitePage> {
  final _codeCtl = TextEditingController();
  final _nickCtl = TextEditingController();
  String? _gender;
  _InviteState _state = _InviteState.idle;
  String _formError = '';

  @override
  void dispose() {
    _codeCtl.dispose();
    _nickCtl.dispose();
    super.dispose();
  }

  /// Nickname rules (a11): 2–20 chars; no digits, no links, no «@».
  String? _nickError(String nick) {
    if (nick.length < 2 || nick.length > 20) {
      return 'النِك لازم يكون من حرفين لـ 20 حرف.';
    }
    if (RegExp(r'[0-9٠-٩]').hasMatch(nick)) {
      return 'النِك مينفعش فيه أرقام.';
    }
    if (nick.contains('@') ||
        nick.toLowerCase().contains('http') ||
        nick.toLowerCase().contains('www') ||
        nick.contains('.')) {
      return 'النِك مينفعش فيه روابط أو @.';
    }
    return null;
  }

  void _checkCode() {
    final code = _codeCtl.text.trim().toUpperCase();
    final nick = _nickCtl.text.trim();
    final nickErr = _nickError(nick);
    setState(() {
      _formError = '';
      if (nickErr != null) {
        _state = _InviteState.idle;
        _formError = nickErr;
        return;
      }
      if (_gender == null) {
        _state = _InviteState.idle;
        _formError = 'اختار ذكر أو أنثى.';
        return;
      }
      if (code.isEmpty) {
        _state = _InviteState.idle;
        return;
      }
      if (live.active) {
        _state = _InviteState.idle;
        _joinLive(code, nick);
        return;
      }
      // No live connection: say so instead of faking a join.
      _formError = 'محتاج اتصال بالسيرفر عشان تنضم للدايرة.';
    });
  }

  Future<void> _joinLive(String code, String nick) async {
    try {
      await live.client.circleJoin(code, nick, gender: _gender == 'أنثى' ? 'f' : 'm');
      if (mounted) setState(() => _state = _InviteState.ok);
    } catch (e) {
      if (mounted) setState(() => _formError = circleErr(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'الدايرة',
            subtitle: 'دعوة للانضمام لدايرة منطقتك',
            action: null,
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
                  maxLength: 8,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(
                        RegExp(r'[0-9A-Fa-f]')),
                  ],
                  decoration: InputDecoration(
                    hintText: tr('اكتب كود الدعوة'),
                    hintStyle: t(14, color: AppColors.muted),
                    counterText: '',
                    filled: true,
                    fillColor: AppColors.card,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.orange)),
                  ),
                ),
                const SizedBox(height: 4),
                Text('الكود 8 حروف', style: caption),
                const SizedBox(height: 16),
                const SectionHeader(title: 'النِك نيم'),
                const SizedBox(height: 12),
                TextField(
                  controller: _nickCtl,
                  maxLength: 20,
                  decoration: InputDecoration(
                    hintText: tr('اختار نِك نيم من حرفين لـ 20 حرف'),
                    hintStyle: t(14, color: AppColors.muted),
                    filled: true,
                    fillColor: AppColors.card,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.orange)),
                  ),
                ),
                const SizedBox(height: 4),
                Text('من غير أرقام أو روابط أو @.', style: caption),
                const SizedBox(height: 16),
                const SectionHeader(title: 'الجنس'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _genderChip('ذكر'),
                    const SizedBox(width: 10),
                    _genderChip('أنثى'),
                  ],
                ),
                if (_formError.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    _formError,
                    style: t(13,
                        weight: FontWeight.w700, color: AppColors.red),
                  ),
                ],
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
                if (_state == _InviteState.used)
                  _stateCard(
                    icon: Icons.error_outlined,
                    color: AppColors.red,
                    title: 'الكود مستخدم قبل كده',
                    text:
                        'الكود ده اتستخدم قبل كده ومينفعش يتستخدم تاني. اطلب كود جديد من حد من جيرانك.',
                  ),
                if (_state == _InviteState.regionClosed)
                  _stateCard(
                    icon: Icons.lock_outlined,
                    color: AppColors.red,
                    title: 'المنطقة مقفولة',
                    text:
                        'الدايرة في المنطقة دي مقفولة دلوقتي ومش بتقبل أعضاء جدد. (خطأ 403)',
                  ),
                if (_state == _InviteState.nickTaken)
                  _stateCard(
                    icon: Icons.error_outlined,
                    color: AppColors.red,
                    title: 'النِك محجوز',
                    text:
                        'النِك ده محجوز لجار تاني. جرّب نِك مختلف. (خطأ 409)',
                  ),
                if (_state == _InviteState.nickMember)
                  _stateCard(
                    icon: Icons.check_circle_outlined,
                    color: AppColors.green,
                    title: 'إنت عضو بالفعل',
                    text:
                        'النِك ده مسجّل كعضو في الدايرة دي بالفعل، ومش محتاج كود تاني. (خطأ 409)',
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

  Widget _genderChip(String label) {
    final selected = _gender == label;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _gender = label),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.navy : AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: selected ? AppColors.navy : AppColors.line),
          ),
          child: Text(label,
              style: t(14,
                  weight: FontWeight.w800,
                  color: selected ? Colors.white : AppColors.ink)),
        ),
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
