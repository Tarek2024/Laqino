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

String _e(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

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
        builder: (ctx) {
          AppLangScope.of(ctx);
          return AppDirectionality(child: AlertDialog(content: Text('الاعتذار عن هذا الطلب؟ لن يظهر لصيدليتك مرة أخرى.'), actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('إلغاء')),
              FilledButton(key: Key('rx_decline_ok'), onPressed: () => Navigator.pop(ctx, true), child: const Text('موافق')),
            ]));
        });
    if (ok != true) return;
    await _act(() async {
      await live.client.providerRxDecline(id);
      return 'تم الاعتذار عن الطلب';
    });
  }

  Future<void> _send(String mode) => _act(() async {
        // تحقق مبكر: أي بند كميته ≤ 0 أو سعره سالب يوقف الإرسال هنا،
        // والسيرفر ما بيتبعتلهوش أي طلب.
        // بند فيه سعر أو اسم من غير ما يكمل = العميل قصده يبعته، فنوقفه برسالة
        // واضحة بدل ما يتجاهله بصمت ويطلع الإرسال بلا أي رد فعل (العداد يفضل 0).
        for (var i = 0; i < _rows.length; i++) {
          final r = _rows[i];
          final named = r.name.text.trim().isNotEmpty;
          final priced = r.price.text.trim().isNotEmpty;
          if (!named && !priced) continue;  // صف لسه ما اتلمسش (الكمية بتتبدأ 1)
          if (!named) throw api.ApiError(0, trArgs('كمّل بيانات البند {0}: اكتب اسم الصنف', [i + 1]));
          final e = _rowError(i);
          if (e != null) throw api.ApiError(0, trArgs('كمّل بيانات البند {0}: {1}', [i + 1, e]));
        }
        final rows = [
          for (var i = 0; i < _rows.length; i++)
            if (_willSend(i))
              {
                'name': _rows[i].name.text.trim(),
                'qty': _rows[i].qty.text.trim(),
                // السعر المقرّب هو اللي بيتبعت، مش الخام.
                'unit_price': _unitPrice(i)!.toStringAsFixed(2),
              }
        ];
        if (rows.isEmpty) throw api.ApiError(0, 'أضف بندًا واحدًا على الأقل');
        final r = await live.client.providerRxQuoteSend(id, items: rows, sendMode: mode, note: _note.text);
        return trArgs('{0}الإجمالي {1}', [mode == 'partial' ? 'تم إرسال المتاح — سيتم توفير الناقص. ' : 'تم إرسال الروشتة كاملة. ', _money((r['total'] as num?) ?? _grandTotal)]);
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
        Text(trArgs('ردك الحالي: {0}{1}', [_myStatus[st] ?? st, rx['my_price'] != null ? ' — ${_money(rx['my_price'] as num)}' : '']), style: caption),
        if (rx['my_review'] == 'approved')
          Text('✔ ظهر للعميل', style: caption)
        else if (rx['my_review'] == 'rejected')
          Text(trArgs('رفضته الإدارة{0}', ['${rx['my_review_reason'] ?? ''}'.isNotEmpty ? ': ${rx['my_review_reason']}' : '']), style: t(12, color: AppColors.red))
        else
          Text('بانتظار اعتماد الإدارة', style: caption),
      ],
    ]);
  }

  /// سعر الوحدة مقرّب لمنزلتين — هو اللي بيتحسب بيه وبيتبعت للسيرفر حرفيًا،
  /// عشان الرقم اللي على الشاشة يبقى هو نفسه اللي السيرفر بيحسبه.
  num? _unitPrice(int i) {
    final p = num.tryParse(_rows[i].price.text.trim());
    return p == null ? null : _round2(p);
  }

  /// إجمالي البند = الكمية × سعر الوحدة **المقرّب**، والناتج مقرّب لمنزلتين.
  num? _lineTotal(int i) {
    final q = num.tryParse(_rows[i].qty.text.trim());
    final p = _unitPrice(i);
    if (q == null || p == null) return null;
    return _round2(q * p);
  }

  /// الصفوف اللي هتتبعت فعلًا: اللي ليها اسم (نفس شرط _send بالحرف).
  bool _willSend(int i) => _rows[i].name.text.trim().isNotEmpty;

  int get _filledCount =>
      [for (var i = 0; i < _rows.length; i++) if (_willSend(i)) i].length;

  /// الإجمالي على نفس الصفوف اللي هتتبعت — مش كل الصفوف. قبل كده كان سعر
  /// في صف من غير اسم بيتحسب في الملخص وعمره ما بيتبعت.
  num get _grandTotal {
    num t = 0;
    for (var i = 0; i < _rows.length; i++) {
      if (_willSend(i)) t += _lineTotal(i) ?? 0;
    }
    return _round2(t);
  }

  /// تحقق مبكر للبند: الكمية رقم > 0، والسعر رقم ≥ 0. البند يتوقف في الواجهة
  /// قبل ما أي حاجة تتكتب للسيرفر.
  String? _rowError(int i) {
    final q = num.tryParse(_rows[i].qty.text.trim());
    if (q == null || q <= 0) return 'الكمية لازم تكون أكبر من صفر';
    final p = num.tryParse(_rows[i].price.text.trim());
    if (p == null) return 'اكتب سعر الوحدة';
    if (p < 0) return 'السعر لازم يكون صفر أو أكثر';
    return null;
  }

  /// تقريب لمنزلتين عشريتين قبل العرض (40.0000001 → 40، 40.005 → 40.01).
  static num _round2(num v) => (v * 100).roundToDouble() / 100;

  /// كل رقم بيتعرض بمنزلتين (100.00 مش 100) — نفس شكل الرقم المتبعت.
  static String _money(num v) => '${_round2(v).toStringAsFixed(2)}${moneySuffix()}';

  /// الفرق بين «كاملة» و«المتاح فقط» — كان ExpansionTile طويل، بقى خلف أيقونة info.
  Future<void> _showHelp() => showDialog<void>(
      context: context,
      builder: (ctx) {
        AppLangScope.of(ctx);
        return AppDirectionality(
            child: AlertDialog(
              title: const Text('كاملة ولا المتاح فقط؟'),
              content: const Text(
                  '«الروشتة كاملة» تعني إنك وفّرت كل أصناف الروشتة دون استبدال أي صنف ببديل إلا بعد موافقة العميل، وبعدها يتقفل البحث. لو في صنف ناقص اختر «إرسال المتاح» وهيتعرض الباقي على صيدليات تانية.'),
              actions: [
                TextButton(
                    key: Key('rx_q_help_ok_$id'),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('فهمت'))
              ],
            ),
          );
      });

  /// كارت لكل بند: ليبلات واضحة + إجمالي السطر + حذف.
  Widget _rowCard(int i) {
    final total = _lineTotal(i);
    final rawP = num.tryParse(_rows[i].price.text.trim());
    final effP = _unitPrice(i);
    // السعر الخام مختلف عن المقرّب (33.333 → 33.33): بنقول للمستخدم الرقم المحتسب.
    final rounds = rawP != null && effP != null && rawP != effP;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: AppColors.orange.withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(8)),
                child: Text('${i + 1}',
                    style: t(12,
                        weight: FontWeight.w800, color: AppColors.orangeDark))),
            const SizedBox(width: 8),
            Expanded(
                child: Text(trArgs('البند {0}', [i + 1]),
                    style: t(13, weight: FontWeight.w800))),
            if (_rows.length > 1)
              IconButton(
                key: Key('rx_q_del_$id\_$i'),
                tooltip: tr('حذف البند'),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.delete_outline,
                    size: 20, color: AppColors.red),
                onPressed: _busy
                    ? null
                    : () {
                        final gone = _rows.removeAt(i);
                        setState(() {});
                        WidgetsBinding.instance
                            .addPostFrameCallback((_) => gone.dispose());
                      },
              ),
          ]),
          const SizedBox(height: 4),
          TextField(
              key: Key('rx_q_name_$id\_$i'),
              controller: _rows[i].name,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                  labelText: tr('اسم الدواء'),
                  hintText: tr('اسم الدواء المتوفر'),
                  isDense: true)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                flex: 2,
                child: TextField(
                    key: Key('rx_q_qty_$id\_$i'),
                    controller: _rows[i].qty,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                        labelText: tr('الكمية'), hintText: '1', isDense: true))),
            const SizedBox(width: 8),
            Expanded(
                flex: 3,
                child: TextField(
                    key: Key('rx_q_price_$id\_$i'),
                    controller: _rows[i].price,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                        labelText: tr('سعر الوحدة'),
                        hintText: '0',
                        suffixText: tr('ج'),
                        isDense: true))),
          ]),
          if (rounds) ...[
            const SizedBox(height: 4),
            Text(trArgs('يُحتسب {0} للوحدة', [_money(effP)]),
                key: Key('rx_q_priceeff_$id\_$i'),
                style: t(11, color: AppColors.navy)),
          ],
          const SizedBox(height: 8),
          Row(children: [
            Text('إجمالي البند', style: caption),
            const Spacer(),
            Text(total == null ? '—' : _money(total),
                key: Key('rx_q_line_$id\_$i'),
                style: t(13, weight: FontWeight.w800, color: AppColors.navy)),
          ]),
          if (_willSend(i) && _rowError(i) != null) ...[
            const SizedBox(height: 6),
            Text(_rowError(i)!,
                key: Key('rx_q_err_$id\_$i'),
                style: t(11.5, color: AppColors.red, weight: FontWeight.w700)),
          ],
        ]),
      ),
    );
  }

  /// شريط ملخص: عدد الأصناف + الإجمالي (بيتحدّث مع كل كتابة).
  Widget _summaryBar() {
    final total = _grandTotal;
    return Container(
      key: Key('rx_q_summary_$id'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
          color: AppColors.navy, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('عدد الأصناف', style: t(11, color: Colors.white70)),
          Text('$_filledCount',
              key: Key('rx_q_count_$id'),
              style: t(15, weight: FontWeight.w800, color: Colors.white)),
        ])),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('الإجمالي', style: t(11, color: Colors.white70)),
          Text(total == 0 ? '—' : _money(total),
              key: Key('rx_q_total_$id'),
              style: t(17, weight: FontWeight.w800, color: Colors.white)),
        ]),
      ]),
    );
  }

  Widget _form() {
    final req = (rx['requested_items'] as List?) ?? const [];
    final st = rx['my_status'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: SectionHeader(title: 'بنود التسعير')),
        IconButton(
            key: Key('rx_q_info_$id'),
            tooltip: tr('كاملة ولا المتاح فقط؟'),
            icon: const Icon(Icons.info_outline, size: 20),
            onPressed: _showHelp),
      ]),
      Text(
          req.isNotEmpty
              ? trArgs('مطلوب استكمال الأصناف الناقصة فقط: {0}', [
                  req
                      .map((i) => '${(i as Map)['name']} ×${i['qty']}')
                      .join(sep())
                ])
              : 'اكتب الأصناف المتوفرة عندك فقط مع سعر كل صنف. عدد الأصناف هو مقياس أفضل رد لو الروشتة لم تكتمل.',
          style: caption),
      const SizedBox(height: 10),
      for (var i = 0; i < _rows.length; i++) _rowCard(i),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
            key: Key('rx_q_add_$id'),
            onPressed: () => setState(() => _rows.add(_Row())),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('إضافة بند')),
      ),
      const SizedBox(height: 4),
      TextField(
          key: Key('rx_q_note_$id'),
          controller: _note,
          decoration: InputDecoration(
              labelText: tr('ملاحظة (اختياري)'),
              hintText: tr('مثال: البديل المتوفر بنفس المادة الفعالة'),
              isDense: true)),
      const SizedBox(height: 12),
      _summaryBar(),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
            child: SizedBox(
                height: 48,
                child: FilledButton(
                    key: Key('rx_q_full_$id'),
                    onPressed: _busy ? null : () => _send('full'),
                    style: FilledButton.styleFrom(
                        backgroundColor: AppColors.navy,
                        foregroundColor: Colors.white),
                    child: Text(tr('إرسال كاملة'),
                        style: t(13,
                            weight: FontWeight.w800, color: Colors.white))))),
        const SizedBox(width: 8),
        Expanded(
            child: SizedBox(
                height: 48,
                child: OutlinedButton(
                    key: Key('rx_q_partial_$id'),
                    onPressed: _busy ? null : () => _send('partial'),
                    child: Text(tr('إرسال المتاح'),
                        style: t(13,
                            weight: FontWeight.w800,
                            color: AppColors.navy))))),
      ]),
      if (st != null) ...[
        const SizedBox(height: 6),
        Text(
            trArgs('ردك الحالي: {0}{1}', [
              _myStatus[st] ?? st,
              rx['my_price'] != null ? ' — ${_money(rx['my_price'] as num)}' : ''
            ]),
            style: caption),
        Text(
            rx['my_review'] == 'approved'
                ? '✔ اعتمدته الإدارة وظهر للعميل'
                : rx['my_review'] == 'rejected'
                    ? trArgs('رفضته الإدارة{0} — عدّله وأعد الإرسال', [
                        '${rx['my_review_reason'] ?? ''}'.isNotEmpty
                            ? ': ${rx['my_review_reason']}'
                            : ''
                      ])
                    : 'بانتظار اعتماد الإدارة قبل أن يراه العميل',
            style: caption),
      ],
    ]);
  }

  /// صور الروشتة: شريط مصغّرات بحواف دائرية، والضغط بيفتح الصورة كاملة.
  Widget _imageStrip(List<int> images) {
    final h = _replied ? 92.0 : 140.0;
    return SizedBox(
      height: h,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: images.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final f = images[i];
          return GestureDetector(
            key: Key('rx_img_$f'),
            onTap: () => showDialog(
                context: context,
                builder: (_) =>
                    Dialog(child: InteractiveViewer(child: rxAuthImage(f)))),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Container(
                width: h * .8,
                decoration: BoxDecoration(
                    color: AppColors.bg,
                    border: Border.all(color: AppColors.line),
                    borderRadius: BorderRadius.circular(14)),
                child: Stack(fit: StackFit.expand, children: [
                  rxAuthImage(f, fit: BoxFit.cover),
                  PositionedDirectional(
                      bottom: 6,
                      end: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: .45),
                            borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.zoom_in,
                            size: 14, color: Colors.white),
                      )),
                ]),
              ),
            ),
          );
        },
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    // dependency على نطاق اللغة: فيه خاصية نص هنا مش Text (tooltip/labelText)
    // فمش بتترجم وقت الرسم، لازم الـbuild نفسه يتنفذ تاني.
    AppLangScope.of(context);
    final images = ((rx['images'] as List?)?.isNotEmpty == true ? rx['images'] as List : [rx['file_id']]).whereType<num>().map((e) => e.toInt()).toList();
    final children = <Widget>[
      if (_msg.isNotEmpty)
        Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(_msg, key: const Key('rx_p_msg'), style: t(13, weight: FontWeight.w700, color: _err ? AppColors.red : AppColors.green))),
      if (images.isNotEmpty) ...[
        _imageStrip(images),
        const SizedBox(height: 8),
      ],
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
