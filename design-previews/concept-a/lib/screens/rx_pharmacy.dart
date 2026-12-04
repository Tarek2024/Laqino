import 'dart:async';
import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../theme.dart';
import '../live.dart';
import 'rx_customer.dart' show rxAuthImage;

// Pharmacy side of the prescription cycle, ported 1:1 from main's web
// (static/js/pharmacy.js): broadcast offer (accept/decline), claim countdown,
// itemised quote with send_mode full|partial on POST /provider/prescriptions/<id>/quote.
// Replaces the legacy /respond form, which main answers with 409 in claim mode.

const _myStatus = {'available': 'متوفر', 'unavailable': 'غير متوفر', 'needs_confirmation': 'يحتاج تأكيد'};

String _e(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

class RxProviderBody extends StatefulWidget {
  final Map rx; // one element of GET /provider/prescriptions
  final Future<void> Function() onChanged;
  const RxProviderBody({super.key, required this.rx, required this.onChanged});
  @override
  State<RxProviderBody> createState() => _RxProviderBodyState();
}

class _Row {
  final name = TextEditingController(), qty = TextEditingController(), price = TextEditingController();
  _Row([Map? it]) {
    name.text = '${it?['name'] ?? ''}';
    qty.text = it?['qty'] != null ? '${it!['qty']}' : '1';
    price.text = it?['unit_price'] != null ? '${it!['unit_price']}' : '';
  }
  void dispose() {
    name.dispose();
    qty.dispose();
    price.dispose();
  }
}

class _RxProviderBodyState extends State<RxProviderBody> {
  final _rows = <_Row>[];
  final _note = TextEditingController();
  Timer? _tick;
  String _msg = '';
  bool _err = false, _busy = false, _inited = false;

  Map get rx => widget.rx;
  int get id => (rx['id'] as num).toInt();
  bool get _noForm => rx['offer_state'] != null && rx['claim_expires_at'] == null;
  bool get _replied => rx['my_status'] != null && rx['claim_expires_at'] == null && rx['my_review'] != 'rejected';

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (rx['claim_expires_at'] != null && mounted) setState(() {});
    });
    _initRows();
  }

  @override
  void didUpdateWidget(covariant RxProviderBody old) {
    super.didUpdateWidget(old);
    if (!_inited && !_noForm) _initRows();
  }

  Future<void> _initRows() async {
    if (_noForm || _inited) return;
    _inited = true;
    var its = <Map>[];
    try {
      its = [for (final x in ((await live.client.providerRxQuote(id))['items'] as List? ?? const [])) x as Map];
    } catch (_) {}
    if (its.isEmpty) {
      final req = (rx['requested_items'] as List?) ?? const [];
      its = req.isNotEmpty
          ? [for (final i in req) {'name': (i as Map)['name'], 'qty': i['qty']}]
          : [{}, {}, {}];
    }
    if (!mounted) return;
    setState(() => _rows
      ..clear()
      ..addAll(its.map((i) => _Row(i))));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _note.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _act(Future<String?> Function() f) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final m = await f();
      _msg = m ?? '';
      _err = false;
    } catch (e) {
      _msg = _e(e);
      _err = true;
    }
    if (mounted) {
      setState(() => _busy = false);
      // the card can vanish from the list after the action (e.g. redistributed), so the result is also shown as a snack
      if (_msg.isNotEmpty) showAppSnack(context, _msg, icon: _err ? Icons.error_outline : Icons.check_circle_outline);
    }
    await widget.onChanged();
  }

  Future<void> _accept() => _act(() async {
        final r = await live.client.providerRxAccept(id);
        return trArgs('تم الحجز لمدة {0} دقائق — أرسل التسعيرة قبل انتهائها', [r['claim_minutes']]);
      });

  Future<void> _decline() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(content: Text('الاعتذار عن هذا الطلب؟ لن يظهر لصيدليتك مرة أخرى.'), actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('إلغاء')),
              FilledButton(key: Key('rx_decline_ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('موافق')),
            ])));
    if (ok != true) return;
    await _act(() async {
      await live.client.providerRxDecline(id);
      return 'تم الاعتذار عن الطلب';
    });
  }

  Future<void> _send(String mode) => _act(() async {
        final rows = [
          for (final r in _rows)
            if (r.name.text.trim().isNotEmpty) {'name': r.name.text.trim(), 'qty': r.qty.text, 'unit_price': r.price.text}
        ];
        if (rows.isEmpty) throw api.ApiError(0, 'أضف بندًا واحدًا على الأقل');
        final r = await live.client.providerRxQuoteSend(id, items: rows, sendMode: mode, note: _note.text);
        return trArgs('{0}الإجمالي {1} ج', [mode == 'partial' ? 'تم إرسال المتاح — سيتم توفير الناقص. ' : 'تم إرسال الروشتة كاملة. ', r['total']]);
      });

  String _countdown() {
    final s = ((rx['claim_expires_at'] as num).toInt() - DateTime.now().millisecondsSinceEpoch ~/ 1000).clamp(0, 1 << 30);
    return s == 0 ? 'انتهى' : trArgs('{0}:{1} دقيقة', [s ~/ 60, (s % 60).toString().padLeft(2, '0')]);
  }

  Widget _note1(List<Widget> c, {Color? color, Key? key}) => Container(
      key: key,
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color ?? AppColors.bg, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c));

  Widget _doneBox() {
    final st = rx['my_status'];
    return _note1(key: const Key('rx_done_box'), [
      Text(rx['offer_state'] == 'open' ? '' : (st != null ? 'تم إرسال ردك لهذا الطلب.' : 'انتهى حجز هذا الطلب.'), style: caption),
      if (st != null) ...[
        Text(trArgs('ردك الحالي: {0}{1}', [_myStatus[st] ?? st, rx['my_price'] != null ? ' — ${rx['my_price']}${moneySuffix()}' : '']), style: caption),
        if (rx['my_review'] == 'approved')
          Text('✔ ظهر للعميل', style: caption)
        else if (rx['my_review'] == 'rejected')
          Text(trArgs('رفضته الإدارة{0}', ['${rx['my_review_reason'] ?? ''}'.isNotEmpty ? ': ${rx['my_review_reason']}' : '']), style: t(12, color: AppColors.red))
        else
          Text('بانتظار اعتماد الإدارة', style: caption),
      ],
    ]);
  }

  Widget _form() {
    final req = (rx['requested_items'] as List?) ?? const [];
    final st = rx['my_status'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          req.isNotEmpty
              ? trArgs('مطلوب استكمال الأصناف الناقصة فقط: {0}', [req.map((i) => '${(i as Map)['name']} ×${i['qty']}').join(sep())])
              : 'اكتب الأصناف المتوفرة عندك فقط مع سعر كل صنف. عدد الأصناف هو مقياس أفضل رد لو الروشتة لم تكتمل.',
          style: caption),
      for (var i = 0; i < _rows.length; i++)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(flex: 5, child: TextField(key: Key('rx_q_name_$id\_$i'), controller: _rows[i].name, decoration: InputDecoration(hintText: tr('اسم الدواء المتوفر'), isDense: true))),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: TextField(key: Key('rx_q_qty_$id\_$i'), controller: _rows[i].qty, keyboardType: TextInputType.number, decoration: InputDecoration(hintText: tr('الكمية'), isDense: true))),
              SizedBox(width: 6),
              Expanded(flex: 3, child: TextField(key: Key('rx_q_price_$id\_$i'), controller: _rows[i].price, keyboardType: TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(hintText: tr('سعر الوحدة'), isDense: true))),
            ])),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton(key: Key('rx_q_add_$id'), onPressed: () => setState(() => _rows.add(_Row())), child: const Text('+ بند'))),
      ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('ما الفرق بين «كاملة» و«المتاح فقط»؟', style: caption),
          children: [
            Text(
                '«الروشتة كاملة» تعني إنك وفّرت كل أصناف الروشتة دون استبدال أي صنف ببديل إلا بعد موافقة العميل، وبعدها يتقفل البحث. لو في صنف ناقص اختر «تم إرسال المتاح وسيتم توفير الناقص» وهيتعرض الباقي على صيدليات تانية.',
                style: caption)
          ]),
      TextField(key: Key('rx_q_note_$id'), controller: _note, decoration: InputDecoration(hintText: tr('ملاحظة (اختياري)'), isDense: true)),
      SizedBox(height: 8),
      SizedBox(
          height: 44,
          width: double.infinity,
          child: FilledButton(
              key: Key('rx_q_full_$id'),
              onPressed: _busy ? null : () => _send('full'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
              child: Text('الروشتة كاملة ← إرسال'))),
      SizedBox(height: 6),
      SizedBox(
          height: 44,
          width: double.infinity,
          child: OutlinedButton(key: Key('rx_q_partial_$id'), onPressed: _busy ? null : () => _send('partial'), child: const Text('تم إرسال المتاح وسيتم توفير الناقص'))),
      if (st != null) ...[
        const SizedBox(height: 6),
        Text(trArgs('ردك الحالي: {0}{1}', [_myStatus[st] ?? st, rx['my_price'] != null ? ' — ${rx['my_price']} ${tr('ج')}' : '']), style: caption),
        Text(
            rx['my_review'] == 'approved'
                ? '✔ اعتمدته الإدارة وظهر للعميل'
                : rx['my_review'] == 'rejected'
                    ? trArgs('رفضته الإدارة{0} — عدّله وأعد الإرسال', ['${rx['my_review_reason'] ?? ''}'.isNotEmpty ? ': ${rx['my_review_reason']}' : ''])
                    : 'بانتظار اعتماد الإدارة قبل أن يراه العميل',
            style: caption),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final images = ((rx['images'] as List?)?.isNotEmpty == true ? rx['images'] as List : [rx['file_id']]).whereType<num>().map((e) => e.toInt()).toList();
    final children = <Widget>[
      if (_msg.isNotEmpty)
        Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_msg, key: const Key('rx_p_msg'), style: t(13, weight: FontWeight.w700, color: _err ? AppColors.red : AppColors.green))),
      for (final f in images)
        Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: GestureDetector(
                onTap: () => showDialog(context: context, builder: (_) => Dialog(child: InteractiveViewer(child: rxAuthImage(f)))),
                child: SizedBox(height: _replied ? 90 : 220, child: rxAuthImage(f)))),
    ];
    if (rx['offer_state'] == 'open' && rx['claim_expires_at'] == null) {
      children.add(_note1(key: Key('rx_offer_box'), [
        Text('طلب مفتوح لكل صيدليات المنطقة', style: bodyBold),
        Text('أول صيدلية تقبل تحصل على حجز مؤقت للرد، ويختفي الطلب عن الباقين. اقبل فقط إن كنت ستجهّز التسعيرة.', style: caption),
        SizedBox(height: 6),
        Row(children: [
          Expanded(child: FilledButton(key: Key('rx_accept_$id'), onPressed: _busy ? null : _accept, child: Text('قبول الطلب والحجز'))),
          SizedBox(width: 8),
          Expanded(child: OutlinedButton(key: Key('rx_decline_$id'), onPressed: _busy ? null : _decline, child: const Text('اعتذار'))),
        ]),
      ]));
    } else if (_noForm) {
      children.add(_doneBox());
    } else if (_replied) {
      children.add(_doneBox());
      children.add(ExpansionTile(
          key: Key('rx_edit_$id'),
          tilePadding: EdgeInsets.zero,
          title: Text('تعديل ردك', style: caption),
          children: [_form()]));
    } else {
      if (rx['claim_expires_at'] != null) {
        children.add(_note1(key: const Key('rx_claim_box'), [
          Text(trArgs('⏱ تم الحجز لصيدليتك — متبقي {0}', [_countdown()]), style: bodyBold),
          Text('اكتب الأصناف وأرسل التسعيرة قبل انتهاء المهلة.', style: caption),
        ]));
      }
      children.add(const SizedBox(height: 6));
      children.add(_form());
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}
