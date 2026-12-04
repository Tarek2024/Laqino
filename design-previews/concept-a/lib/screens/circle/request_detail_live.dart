import 'dart:async';
import '../../ui.dart';
import '../../live.dart';
import '../../page.dart';
import '../../theme.dart';
import 'circle_live.dart';
import 'delivery_code.dart';

const circleReportReasonsAr = {
  'fraud': 'نصب أو احتيال',
  'harassment': 'مضايقة',
  'fake_request': 'طلب وهمي',
  'off_app_deal': 'اتفاق بره التطبيق',
  'unsafe': 'غير آمن',
  'medical': 'طلب طبي مخالف',
  'other': 'سبب آخر',
};

/// Live request detail: owner and helper views, all from the server.
class CircleRequestLivePage extends StatefulWidget {
  final int requestId;
  const CircleRequestLivePage({super.key, required this.requestId});
  @override
  State<CircleRequestLivePage> createState() => _CircleRequestLivePageState();
}

class _CircleRequestLivePageState extends State<CircleRequestLivePage> {
  Map? _r;
  String? _error;
  bool _busy = false;
  final _msg = TextEditingController();
  Timer? _poll;
  Map<String, String> _labels = {};

  @override
  void initState() {
    super.initState();
    _load();
    live.client.circleTemplates().then((ts) {
      final m = <String, String>{};
      for (final t in ts.whereType<Map>()) {
        for (final f in ((t['fields'] as List?) ?? const []).whereType<Map>()) {
          if (f['key'] != null && f['label'] != null) m['${f['key']}'] = '${f['label']}';
        }
      }
      if (mounted) setState(() => _labels = m);
    }).catchError((_) {});
    _poll = Timer.periodic(const Duration(seconds: 12), (_) { if (mounted && !_busy) _load(); });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _msg.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.circleRequest(widget.requestId);
      if (mounted) setState(() { _r = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = circleErr(e));
    }
  }

  Future<void> _act(Future<dynamic> Function() fn, {String? ok}) async {
    setState(() => _busy = true);
    final r = await circleRun(context, fn);
    if (!mounted) return;
    setState(() => _busy = false);
    if (r != null) {
      if (ok != null) showAppSnack(context, ok);
      await _load();
    }
  }

  Future<void> _report() async {
    String? picked;
    final text = TextEditingController();
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => SafeArea(
          child: Padding(
            padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('بلّغ عن الطلب', style: titleMd),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: picked,
                  onChanged: (v) => set(() => picked = v),
                  child: Column(children: [
                    for (final e in circleReportReasonsAr.entries)
                      RadioListTile<String>(value: e.key, title: Text(e.value, style: t(14)), contentPadding: EdgeInsets.zero),
                  ]),
                ),
                TextField(controller: text, maxLines: 3, decoration: InputDecoration(labelText: tr('تفاصيل البلاغ'))),
                const SizedBox(height: 10),
                OrangeButton(label: 'أرسل البلاغ', onTap: picked == null ? null : () => Navigator.pop(ctx, true)),
              ]),
            ),
          ),
        ),
      ),
    );
    if (go == true && picked != null) {
      await _act(() => live.client.circleReport(widget.requestId, picked!, text.text.trim()), ok: 'تم إرسال البلاغ');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final mine = r?['is_mine'] == true;
    final acceptedByMe = r?['accepted_by_me'] == true;
    final status = '${r?['status'] ?? ''}';
    final msgs = ((r?['messages'] as List?) ?? const []).cast<Map>();
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        PageHeader(title: 'تفاصيل الطلب', subtitle: r == null ? null : (mine ? 'إنت صاحب الطلب ده' : trArgs('طلب من {0}', [r['nickname']]))),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: t(13, color: AppColors.muted))),
        if (r == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (r != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${r['title']}', style: titleMd)),
                    Text(circleStatusAr(status), key: const Key('circle_status'), style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                  ]),
                  const SizedBox(height: 8),
                  for (final e in ((r['data'] as Map?) ?? const {}).entries)
                    Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('${tr(circleFieldAr[e.key] ?? _labels[e.key] ?? '${e.key}')}: ${e.value is Map ? tr('[صورة]') : e.value}', style: body)),
                  const SizedBox(height: 8),
                  Text('${r['nickname']} • ${r['category']} • ${circleAgo(r['created_at'])}', style: t(12, color: AppColors.muted)),
                  if (r['budget'] != null) ...[const SizedBox(height: 8), priceText((num.tryParse('${r['budget']}') ?? 0).toInt())],
                ]),
              ),
              const SizedBox(height: 16),
              const SectionHeader(title: 'أسئلة وردود الجيران'),
              const SizedBox(height: 12),
              if (msgs.isEmpty) Text('مفيش أسئلة لسه', style: t(13, color: AppColors.muted)),
              for (final m in msgs) ...[
                AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('${m['nickname']}', style: titleSm)), Text(circleAgo(m['created_at']), style: caption)]),
                  const SizedBox(height: 6),
                  Text('${m['body']}', style: body),
                ])),
                const SizedBox(height: 10),
              ],
              if (status == 'open' || status == 'accepted') ...[
                TextField(key: const Key('circle_msg'), controller: _msg, decoration: InputDecoration(labelText: tr(mine ? 'اكتب ردك' : 'اسأل صاحب الطلب'))),
                const SizedBox(height: 8),
                TonalButton(
                  label: mine ? 'ابعت الرد' : 'ابعت السؤال',
                  icon: Icons.send_outlined,
                  onTap: _busy ? null : () async {
                    final txt = _msg.text.trim();
                    if (txt.isEmpty) return;
                    await _act(() => mine ? live.client.circleReply(widget.requestId, txt) : live.client.circleAsk(widget.requestId, txt));
                    _msg.clear();
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (!mine && status == 'open')
                OrangeButton(label: 'اقبل الطلب', icon: Icons.check_outlined, onTap: _busy ? null : () => _act(() => live.client.circleAccept(widget.requestId), ok: 'قبلت الطلب')),
              if (mine && status == 'open')
                TonalButton(label: 'إلغاء الطلب', icon: Icons.cancel_outlined, onTap: _busy ? null : () async { if (await circleConfirm(context, 'تلغي الطلب؟')) await _act(() => live.client.circleCancel(widget.requestId), ok: 'الطلب اتلغى'); }),
              if ((mine || acceptedByMe) && (status == 'accepted' || status == 'delivered'))
                TonalButton(
                  label: mine ? 'كود التسليم' : 'سلّم بالكود',
                  icon: Icons.qr_code_outlined,
                  onTap: () async {
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CircleDeliveryCodePage(requestId: widget.requestId, isOwner: mine)));
                    _load();
                  },
                ),
              const SizedBox(height: 12),
              TonalButton(label: 'بلّغ عن الطلب', icon: Icons.flag_outlined, onTap: _busy ? null : _report),
            ]),
          ),
      ]),
    );
  }
}
