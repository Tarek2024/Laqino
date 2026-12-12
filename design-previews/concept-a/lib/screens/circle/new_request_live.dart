import 'dart:math';
import '../../ui.dart';
import '../../live.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_live.dart';
import '../../drafts.dart';

/// Live new-request form: templates and their fields come from the server.
class NewCircleRequestLive extends StatefulWidget {
  const NewCircleRequestLive({super.key});
  @override
  State<NewCircleRequestLive> createState() => _NewCircleRequestLiveState();
}

class _NewCircleRequestLiveState extends State<NewCircleRequestLive> {
  List<Map> _templates = [];
  Map? _tpl;
  final Map<String, TextEditingController> _ctl = {};
  final Map<String, String> _sel = {};
  final _budget = TextEditingController();
  /// الحقول اللي اتربطت بمسودة (عشان ما نكررش الـlistener مع كل تبديل نوع).
  final Set<String> _bound = {};
  final _key = 'r${Random().nextInt(1 << 30)}${DateTime.now().millisecondsSinceEpoch}';
  String? _error;
  bool _busy = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    Draft.bind('circle_budget', _budget);
    _load();
  }

  Future<void> _load() async {
    try {
      _templates = (await live.client.circleTemplates()).cast<Map>().where((t) => t['active'] != false).toList();
      if (_templates.isNotEmpty) _pick(_templates.first);
    } catch (e) {
      _error = circleErr(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _pick(Map tpl) {
    _tpl = tpl;
    // الإجابات اللي بنفس المفتاح (where/note...) بتفضل لما نغيّر النوع؛ باقي الحقول بتبدأ فاضية.
    final old = Map<String, TextEditingController>.from(_ctl);
    _ctl.clear();
    for (final f in (tpl['fields'] as List).cast<Map>()) {
      final k = '${f['key']}';
      _ctl[k] = old.remove(k) ?? TextEditingController();
    }
    for (final c in old.values) { c.dispose(); }
    _sel.removeWhere((k, _) => !_ctl.containsKey(k));
    // مسودة الطلب: كل حقل بيرجع اللي اتكتب فيه.
    for (final k in _ctl.keys) {
      if (_bound.add(k)) Draft.bind('circle_req_$k', _ctl[k]!);
    }
  }

  Future<void> _publish() async {
    final tpl = _tpl;
    if (tpl == null) return;
    final data = <String, dynamic>{};
    for (final f in (tpl['fields'] as List).cast<Map>()) {
      final k = '${f['key']}';
      final v = f['type'] == 'select' ? (_sel[k] ?? '') : _ctl[k]!.text.trim();
      if (v.isNotEmpty) data[k] = v;
      if (f['required'] == true && v.isEmpty) {
        showAppSnack(context, trArgs('املا الحقل ده: {0}', [f['label']]));
        return;
      }
    }
    if (_budget.text.trim().isNotEmpty && num.tryParse(_budget.text.trim()) == null) {
      showAppSnack(context, 'الميزانية لازم تكون رقم');
      return;
    }
    final body = <String, dynamic>{
      'template_id': tpl['id'],
      'data': data,
      'request_key': _key,
      if (_budget.text.trim().isNotEmpty) 'budget': _budget.text.trim(),
    };
    setState(() => _busy = true);
    final r = await circleRun(context, () => live.client.circleCreateRequest(body));
    if (!mounted) return;
    setState(() => _busy = false);
    if (r != null) {
      await Draft.clear([
        'circle_budget',
        for (final k in _ctl.keys) 'circle_req_$k',
      ]);
      if (!mounted) return;
      showAppSnack(context, 'طلبك اتنشر');
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // dependency على نطاق اللغة: فيه خاصية نص هنا مش Text (tooltip/labelText)
    // فمش بتترجم وقت الرسم، لازم الـbuild نفسه يتنفذ تاني.
    AppLangScope.of(context);
    final tpl = _tpl;
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'طلب جديد', subtitle: 'اطلب من جيرانك في الدايرة'),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_loading) const Center(child: CircularProgressIndicator()),
            if (_error != null) Text(_error!, style: t(13, color: AppColors.muted)),
            if (!_loading && _error == null && _templates.isEmpty)
              Text('مفيش أنواع طلبات متاحة دلوقتي', style: t(13, color: AppColors.muted)),
            if (_templates.isNotEmpty) ...[
              const SectionHeader(title: 'النوع'),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final x in _templates)
                  ChoiceChip(
                    key: Key('circle_tpl_${x['id']}'),
                    label: Text('${x['name']}'),
                    selected: identical(_tpl, x),
                    onSelected: (_) => setState(() => _pick(x)),
                  ),
              ]),
              const SizedBox(height: 16),
            ],
            if (tpl != null) ...[
              for (final f in (tpl['fields'] as List).cast<Map>()) ...[
                if (f['type'] == 'select')
                  DropdownButtonFormField<String>(
                    key: Key('circle_f_${f['key']}'),
                    initialValue: _sel['${f['key']}'],
                    decoration: InputDecoration(labelText: '${tr('${f['label']}')}${f['required'] == true ? ' *' : ''}'),
                    items: [for (final o in ((f['options'] as List?) ?? const [])) DropdownMenuItem(value: '$o', child: Text('$o'))],
                    onChanged: (v) => setState(() => _sel['${f['key']}'] = v ?? ''),
                  )
                else
                  TextField(
                    key: Key('circle_f_${f['key']}'),
                    controller: _ctl['${f['key']}'],
                    keyboardType: f['type'] == 'number' ? TextInputType.number : TextInputType.text,
                    maxLines: f['type'] == 'textarea' ? 4 : 1,
                    decoration: InputDecoration(labelText: '${tr('${f['label']}')}${f['required'] == true ? ' *' : ''}'),
                  ),
                const SizedBox(height: 12),
              ],
              TextField(key: const Key('circle_budget'), controller: _budget, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: tr('الميزانية (ج)'))),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(16)),
                child: Text('الطلب الصغير بس، الدفع كاش عند الاستلام، وممنوع الأدوية والفلوس. المخالفة بتخصم من نقاط الثقة. فيه حد أقصى للنشر كل يوم.', style: t(13, color: AppColors.ink)),
              ),
              const SizedBox(height: 16),
              OrangeButton(label: _busy ? 'ثواني...' : 'انشر الطلب', icon: Icons.send_outlined, onTap: _busy ? null : _publish),
            ],
          ]),
        ),
      ]),
    );
  }
}
