import '../../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../../live.dart';
import '../../theme.dart';

/// Shared helpers for the live (connected) circle screens.

String circleErr(Object e) =>
    apiErrorText(e, fallback: 'اتأكد من الاتصال وحاول تاني');

/// Runs [fn]; on failure shows the server's Arabic message and returns null.
Future<T?> circleRun<T>(BuildContext context, Future<T> Function() fn) async {
  try {
    return await fn();
  } catch (e) {
    if (context.mounted) showAppSnack(context, circleErr(e));
    return null;
  }
}

String circleStatusAr(String s) => switch (s) {
      'open' => 'جديد',
      'accepted' => 'جاري',
      'delivered' => 'اتسلّم، مستني تأكيد صاحب الطلب',
      'confirmed' => 'تم',
      'cancelled' || 'canceled' => 'اتلغى',
      _ => s,
    };

String circleAgo(dynamic v) {
  if (v == null) return '';
  int? ts;
  if (v is num) {
    ts = v.toInt();
  } else {
    final p = DateTime.tryParse('$v'.contains('Z') || '$v'.contains('+') ? '$v' : '${'$v'.replaceFirst(' ', 'T')}Z');
    if (p != null) ts = p.millisecondsSinceEpoch ~/ 1000;
  }
  if (ts == null || ts <= 0) return '';
  final d = (DateTime.now().millisecondsSinceEpoch ~/ 1000 - ts).clamp(0, 1 << 40);
  if (d < 60) return 'دلوقتي';
  if (d < 3600) return trArgs('من {0} دقيقة', [(d / 60).ceil().clamp(1, 59)]);
  if (d < 86400) return trArgs('من {0} ساعة', [d ~/ 3600]);
  return trArgs('من {0} يوم', [d ~/ 86400]);
}

/// Join form shown when the signed-in user is not yet a circle member.
class CircleJoinForm extends StatefulWidget {
  final VoidCallback onJoined;
  const CircleJoinForm({super.key, required this.onJoined});
  @override
  State<CircleJoinForm> createState() => _CircleJoinFormState();
}

class _CircleJoinFormState extends State<CircleJoinForm> {
  final _code = TextEditingController();
  final _nick = TextEditingController();
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('انضم للدايرة', style: titleSm),
          const SizedBox(height: 4),
          Text('محتاج كود دعوة من واحد من أعضاء الدايرة.',
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 10),
          TextField(
              key: const Key('circle_join_code'),
              controller: _code,
              decoration: InputDecoration(labelText: tr('كود الدعوة'))),
          const SizedBox(height: 8),
          TextField(
              key: const Key('circle_join_nick'),
              controller: _nick,
              decoration: InputDecoration(labelText: tr('الكنية (اسم الشهرة)'))),
          const SizedBox(height: 12),
          OrangeButton(
            label: _busy ? 'ثواني...' : 'انضم',
            onTap: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final r = await circleRun(context,
                        () => live.client.circleJoin(_code.text.trim(), _nick.text.trim()));
                    if (!mounted) return;
                    setState(() => _busy = false);
                    if (r != null) widget.onJoined();
                  },
          ),
        ],
      ),
    );
  }
}

/// تأكيد قبل إجراء لا رجعة فيه (إلغاء...).
Future<bool> circleConfirm(BuildContext context, String message, {String yes = 'أيوه'}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
        TextButton(key: const Key('confirm_yes'), onPressed: () => Navigator.pop(c, true), child: Text(yes)),
      ],
    ),
  );
  return r == true;
}

const circleFieldAr = {'where': 'فين', 'note': 'ملاحظة', 'what': 'إيه', 'when': 'إمتى'};
