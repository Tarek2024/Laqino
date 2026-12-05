import '../../ui.dart';
import '../../live.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_live.dart';

/// إعدادات إشعارات الدايرة — GET/POST /community/notif-prefs.
/// نفس مفاتيح السيرفر العشرة (community.py NOTIF_DEFAULTS) وبترجمتها العربية.
const circleNotifLabels = <String, (String, String)>{
  'replies': ('الردود', 'لما حد يرد على طلبك أو يسأل'),
  'accepts': ('القبول', 'لما حد يقبل طلبك'),
  'code': ('كود التسليم', 'لما الكود يتولّد أو يتغيّر'),
  'id_result': ('نتيجة التوثيق', 'قبول أو رفض البطاقة'),
  'area_new': ('منطقة جديدة', 'لما منطقتك تتفعّل أو تفتح'),
  'appeals': ('الاستئنافات', 'قرار الاستئناف اللي قدمته'),
  'admin_news': ('أخبار الإدارة', 'رسايل وإعلانات من فريق الدايرة'),
  'joins': ('أعضاء جدد', 'لما جار جديد ينضم'),
  'req_status': ('حالة الطلبات', 'تغييرات حالة الطلب اللي انت طرف فيه'),
  'moderation': ('الإشراف', 'قرارات الإشراف والبلاغات'),
};

class CircleNotifPrefsScreen extends StatefulWidget {
  const CircleNotifPrefsScreen({super.key});
  @override
  State<CircleNotifPrefsScreen> createState() => _CircleNotifPrefsScreenState();
}

class _CircleNotifPrefsScreenState extends State<CircleNotifPrefsScreen> {
  bool _loading = true;
  bool _saving = false;
  String? _error;
  final Map<String, int> _prefs = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final m = await live.client.circleNotifPrefs();
      if (!mounted) return;
      setState(() {
        _prefs.clear();
        for (final k in circleNotifLabels.keys) {
          _prefs[k] = (m[k] == 0 || m[k] == false) ? 0 : 1;
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        _loading = false;
        _error = circleErr(e);
      });
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final r = await circleRun(context, () => live.client.circleSetNotifPrefs(_prefs));
    if (!mounted) return;
    setState(() => _saving = false);
    if (r != null) {
      final m = r as Map;
      setState(() {
        for (final k in circleNotifLabels.keys) {
          _prefs[k] = (m[k] == 0 || m[k] == false) ? 0 : 1;
        }
      });
      showAppSnack(context, 'الإعدادات اتحفظت');
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(title: 'إشعارات الدايرة', subtitle: 'اختار اللي يوصلك منه إشعار'),
          if (_loading)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
          else if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Text(_error!, style: t(13, color: AppColors.muted)),
                const SizedBox(height: 8),
                TonalButton(label: 'جرّب تاني', onTap: _load),
              ]),
            )
          else ...[
            for (final e in circleNotifLabels.entries)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: AppCard(
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(e.value.$1, style: titleSm),
                        const SizedBox(height: 2),
                        Text(e.value.$2, style: t(12, color: AppColors.muted)),
                      ]),
                    ),
                    Switch(
                      key: Key('notif_pref_${e.key}'),
                      value: (_prefs[e.key] ?? 1) == 1,
                      onChanged: _saving
                          ? null
                          : (v) => setState(() => _prefs[e.key] = v ? 1 : 0),
                    ),
                  ]),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: OrangeButton(
                label: _saving ? 'بيتحفظ...' : 'احفظ الإعدادات',
                onTap: _saving ? null : _save,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
