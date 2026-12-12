import 'dart:async';
import 'dart:convert';

import 'package:image_picker/image_picker.dart';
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
  /// /community/me: بنستخدم id_status (مستندات الهوية) وarea_status (القبول).
  Map? _me;
  /// توكِنات صور البطاقة المربوطة بالطلب ده (front/back/selfie).
  final Map<String, String> _idToks = {};
  bool _idBusy = false;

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
      Map? me;
      try { me = await live.client.circleMe(); } catch (_) {}
      if (mounted) setState(() { _r = r; _me = me; _error = null; });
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

  String? _reportTok;
  bool _reportUpBusy = false;

  /// رفع صورة البلاغ: picker → base64 → /community/report-upload → token.
  Future<void> _pickReportImage(void Function(void Function()) set) async {
    XFile? f;
    try {
      f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    } catch (_) {
      if (mounted) showAppSnack(context, 'مش عارفين نفتح الصور — اسمح للتطبيق بالصور وجرّب تاني');
      return;
    }
    if (f == null) return;
    setState(() => _reportUpBusy = true);
    set(() {});
    try {
      final bytes = await f.readAsBytes();
      final tok = await live.client.circleUploadReportImage(base64Encode(bytes));
      _reportTok = tok;
      if (mounted) showAppSnack(context, 'الصورة اترفعت');
    } catch (e) {
      if (mounted) showAppSnack(context, circleErr(e));
    } finally {
      if (mounted) { setState(() => _reportUpBusy = false); set(() {}); }
    }
  }

  /// مستندات الهوية مربوطة بالطلب: 3 صور → POST /requests/<id>/id-docs.
  Future<void> _pickIdDoc(String kind) async {
    XFile? f;
    try {
      f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
    } catch (_) {
      if (mounted) showAppSnack(context, 'مش عارفين نفتح الصور — اسمح للتطبيق بالصور وجرّب تاني');
      return;
    }
    if (f == null) return;
    setState(() => _idBusy = true);
    try {
      final bytes = await f.readAsBytes();
      final tok = await live.client.circleUploadIdImage(base64Encode(bytes));
      if (mounted) setState(() => _idToks[kind] = tok);
      if (mounted) showAppSnack(context, 'الصورة اترفعت');
    } catch (e) {
      if (mounted) showAppSnack(context, circleErr(e));
    } finally {
      if (mounted) setState(() => _idBusy = false);
    }
  }

  Future<void> _submitIdDocs() async {
    final ok = await circleConfirm(context, 'تبعت مستندات الهوية مربوطة بالطلب ده؟');
    if (!ok) return;
    await _act(() => live.client.circleRequestIdDocs(widget.requestId,
            front: _idToks['front']!, back: _idToks['back']!, selfie: _idToks['selfie']!),
        ok: 'مستندات الهوية اتبعتت للمراجعة');
    _idToks.clear();
  }

  Future<void> _report() async {
    String? picked;
    final text = TextEditingController();
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          AppLangScope.of(ctx);
          return SafeArea(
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
                const SizedBox(height: 8),
                // صورة البلاغ اختيارية: بتترفع على /community/report-upload
                // وبيرجع توكِن هو اللي بيتبعت مع البلاغ (image_token).
                TonalButton(
                  label: _reportTok == null ? 'أضف صورة (اختياري)' : 'الصورة اتضافت ✓',
                  icon: Icons.image_outlined,
                  onTap: _reportUpBusy ? null : () => _pickReportImage(set),
                ),
                const SizedBox(height: 10),
                OrangeButton(label: 'أرسل البلاغ', onTap: picked == null ? null : () => Navigator.pop(ctx, true)),
              ]),
            ),
          ),
        );
        },
      ),
    );
    if (go == true && picked != null) {
      final tok = _reportTok;
      _reportTok = null;
      await _act(() => live.client.circleReport(widget.requestId, picked!, text.text.trim(), imageToken: tok), ok: 'تم إرسال البلاغ');
    }
  }

  bool get _areaCollecting => live.active && '${_me?['area_status']}' == 'collecting';

  /// مستندات الهوية للطلب بتظهر بس لما يكون مطلوب إعادة رفع (retry/rejected):
  /// السيرفر بيرد 409 لو التوثيق قيد المراجعة أو مقبول.
  bool get _idDocsNeeded {
    if (!live.active) return false;
    final st = '${_me?['id_status'] ?? ''}';
    return st == 'retry' || st == 'rejected';
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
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
              if (!mine && status == 'open' && _areaCollecting)
                AppCard(
                  key: const Key('circle_accept_blocked'),
                  child: Text('منطقتك لسه بتتجمع — القبول بيفتح لما المنطقة تتفعّل.',
                      style: caption, textAlign: TextAlign.center),
                ),
              if (!mine && status == 'open' && !_areaCollecting)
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
              if (_idDocsNeeded) ...[
                const SizedBox(height: 12),
                AppCard(
                  key: const Key('circle_id_docs_for_request'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('مستندات الهوية للطلب ده', style: titleSm),
                    const SizedBox(height: 4),
                    Text('التوثيق محتاج إعادة رفع — الصور دي هتتربط بالطلب نفسه.',
                        style: caption),
                    const SizedBox(height: 8),
                    for (final k in const ['front', 'back', 'selfie'])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: TonalButton(
                          label: switch (k) {
                            'front' => 'وش البطاقة',
                            'back' => 'ضهر البطاقة',
                            _ => 'سيلفي',
                          },
                          icon: _idToks[k] == null
                              ? Icons.upload_outlined
                              : Icons.check_circle_outline,
                          onTap: _idBusy ? null : () => _pickIdDoc(k),
                        ),
                      ),
                    const SizedBox(height: 4),
                    OrangeButton(
                      label: _idBusy ? 'بيتحفظ...' : 'ابعت المستندات',
                      onTap: (_idBusy || _idToks.length < 3) ? null : _submitIdDocs,
                    ),
                  ]),
                ),
              ],
              const SizedBox(height: 12),
              TonalButton(label: 'بلّغ عن الطلب', icon: Icons.flag_outlined, onTap: _busy ? null : _report),
            ]),
          ),
      ]),
    );
  }
}
