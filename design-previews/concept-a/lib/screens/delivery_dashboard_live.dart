import '../ui.dart';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// توقيت القاهرة صراحة (مش توقيت الجهاز): UTC+2، وUTC+3 في التوقيت الصيفي
/// (من آخر جمعة في أبريل لحد آخر خميس في أكتوبر، زي قواعد مصر الحالية).
DateTime cairoTime(num t) {
  final u = DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000, isUtc: true);
  DateTime last(int month, int weekday) {
    var d = DateTime.utc(u.year, month + 1, 0);
    while (d.weekday != weekday) { d = d.subtract(const Duration(days: 1)); }
    return d;
  }
  final start = last(4, DateTime.friday).subtract(const Duration(hours: 2)); // 00:00 بتوقيت القاهرة (UTC+2)
  final end = last(10, DateTime.thursday).add(const Duration(hours: 22)); // 24:00 بتوقيت القاهرة الصيفي (UTC+3)
  final dst = !u.isBefore(start) && u.isBefore(end);
  return u.add(Duration(hours: dst ? 3 : 2));
}


/// بيستبدل نافذة المشاركة في الاختبار فقط.
Future<void> Function(String path, String csv)? deliveryExportSink;

String _err(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// لوحة الدليفري (نسخة من static/pdelivery-dash.js و shop-dash.js في main).
/// للصيدلية: base='/provider'. للمحل: base='/owner/shops/<id>'. قراءة فقط.
class DeliveryDashboardPage extends StatefulWidget {
  final String base;
  final bool shop;
  /// دليفري معيّن نفتح عليه اللوحة (من إشعار/من مسار الروشتة): بنستناه لو لسه
  /// مش في أول رد، وبنعمل scroll ونبرزه.
  final int? focusOrderId;
  const DeliveryDashboardPage(
      {super.key, required this.base, this.shop = false, this.focusOrderId});
  @override
  State<DeliveryDashboardPage> createState() => _DeliveryDashboardPageState();
}

class _DeliveryDashboardPageState extends State<DeliveryDashboardPage> {
  String _range = 'today';
  DateTime? _from, _to;
  List _items = const [];
  Map? _d; // dashboard (or search) payload
  bool _search = false, _loading = true;
  String? _error;
  String _kind = 'phone';
  final _q = TextEditingController();
  final Map<int, Map?> _open = {};
  final GlobalKey _focusKey = GlobalKey();
  bool _focusLit = false;
  bool _focusDone = false;

  Map<String, String> get _rangeQs => (_from != null || _to != null)
      ? {if (_from != null) 'from': _ymd(_from!), if (_to != null) 'to': _ymd(_to!)}
      : {'range': _range};
  static String _ymd(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, String> get _st => {
        'searching': 'بانتظار مندوب',
        'assigned': 'تم القبول',
        'heading_pickup': widget.shop ? 'في الطريق للمحل' : 'في الطريق للصيدلية',
        'picked_up': 'تم الاستلام',
        'heading_customer': 'في الطريق للعميل',
        'completed': 'تم التسليم',
        'cancelled': 'ملغي',
        'disputed': 'قيد المراجعة',
      };
  Map<String, String> get _ev => {(widget.shop ? 'shop' : 'pharmacy'): widget.shop ? 'المحل' : 'الصيدلية', 'courier': 'المندوب', 'system': 'النظام'};

  @override
  void initState() {
    super.initState();
    _load().then((_) => _ensureFocus());
  }

  bool get _focusPresent => widget.focusOrderId != null &&
      _items.whereType<Map>().any((m) => (m['id'] as num?)?.toInt() == widget.focusOrderId);

  /// الدليفري اللي جيت من إشعاره: 4 محاولات كل ثانية بدل ما نستنى المستخدم يعمل refresh.
  Future<void> _ensureFocus() async {
    if (widget.focusOrderId == null || _focusDone) return;
    for (var i = 0; i < 4; i++) {
      if (!mounted) return;
      if (_focusPresent) {
        _focusDone = true;
        setState(() => _focusLit = true);
        BuildContext? ctx = _focusKey.currentContext;
        for (var k = 0; k < 6 && ctx == null; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          if (!mounted) return;
          ctx = _focusKey.currentContext;
        }
        if (ctx != null && ctx.mounted) {
          await Scrollable.ensureVisible(ctx,
              duration: const Duration(milliseconds: 300), alignment: 0.2);
        }
        await Future<void>.delayed(const Duration(milliseconds: 2500));
        if (mounted) setState(() => _focusLit = false);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      await _load();
    }
    if (mounted) _focusDone = true;
  }

  Future<void> _load({bool more = false}) async {
    setState(() { _loading = true; _search = false; if (!more) _d = null; });
    try {
      final qs = {..._rangeQs, if (more && _items.isNotEmpty) 'before': '${(_items.last as Map)['id']}'};
      final d = await live.client.deliveryDashGet(widget.base, 'delivery-dashboard', qs);
      _d = d;
      final it = (d['items'] as List?) ?? const [];
      _items = more ? [..._items, ...it] : it;
      _error = null;
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _doSearch([String? kind, String? v]) async {
    final k = kind ?? _kind;
    final val = (v ?? _q.text).trim();
    if (val.isEmpty) return;
    if (kind != null) _kind = kind;
    if (v != null) _q.text = v;
    setState(() { _loading = true; _search = true; _d = null; });
    try {
      final qs = k == 'phone' ? {'phone': val} : {'courier': val, ..._rangeQs};
      _d = await live.client.deliveryDashGet(widget.base, 'delivery-search', qs);
      _items = (_d!['items'] as List?) ?? const [];
      _search = true;
      _error = null;
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  /// تصدير CSV كملف حقيقي (زي main: delivery-<الفترة>.csv) وفتح قائمة المشاركة/الحفظ.
  Future<void> _export() async {
    try {
      final d = await live.client.deliveryDashGet(widget.base, 'delivery-export', _rangeQs);
      final name = 'delivery-${_from != null || _to != null ? '${_from != null ? _ymd(_from!) : 'start'}_${_to != null ? _ymd(_to!) : 'today'}' : _range}.csv';
      final csv = '${d['csv']}';
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/$name');
      await f.writeAsString(csv);
      if (deliveryExportSink != null) {
        await deliveryExportSink!(f.path, csv);
      } else {
        await Share.shareXFiles([XFile(f.path, mimeType: 'text/csv')], subject: name);
      }
      if (mounted) showAppSnack(context, trArgs('اتجهّز الملف {0} ({1} أوردر)', [name, d['count']]));
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e));
    }
  }

  Future<void> _pickDate(bool from) async {
    final now = DateTime.now();
    final r = await showDatePicker(context: context, initialDate: (from ? _from : _to) ?? now, firstDate: DateTime(2024), lastDate: now.add(const Duration(days: 1)));
    if (r != null) setState(() => from ? _from = r : _to = r);
  }

  Future<void> _toggle(int id) async {
    if (_open.containsKey(id)) { setState(() => _open.remove(id)); return; }
    setState(() => _open[id] = null);
    try {
      final x = await live.client.deliveryDashGet(widget.base, 'delivery-order', {'id': '$id'});
      if (mounted) setState(() => _open[id] = x);
    } catch (e) {
      if (mounted) { setState(() => _open.remove(id)); showAppSnack(context, _err(e)); }
    }
  }

  String _mn(dynamic s) => s == null ? '—' : (s as num) < 60 ? 'أقل من دقيقة' : trArgs('{0} د', [(s / 60).round()]);
  String _tm(num t) {
    if (t <= 0) return ''; // مفيش وقت معروف: مبنطبعش 1970
    final d = cairoTime(t);
    return '${d.day}/${d.month} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Widget _stat(String v, String l) => Container(
        width: 100,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(10)),
        child: Column(children: [Text(v, style: titleSm), Text(l, style: caption, textAlign: TextAlign.center)]),
      );

  Widget _summary(Map s) => Wrap(spacing: 8, runSpacing: 8, children: [
        _stat('${s['total']}', 'أوردر'),
        _stat('${s['completed']}', 'مكتمل'),
        _stat('${s['cancelled']}', 'ملغي'),
        _stat('${s['abandoned']}', 'تخلّي مندوب'),
        _stat('${s['price_sum']}', 'إجمالي القيم (ج)'),
        _stat(_mn(s['avg_accept_secs']), 'متوسط القبول'),
        _stat(_mn(s['avg_pickup_secs']), 'متوسط الاستلام'),
        _stat(_mn(s['avg_leg_secs']), 'متوسط التوصيل'),
        _stat(_mn(s['avg_total_secs']), 'متوسط الإجمالي'),
        _stat(s['late_pct'] == null ? '—' : '${s['late_pct']}%', 'نسبة التأخير'),
      ]);

  Widget _repeat(String title, List? a) {
    if (a == null || a.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(title, style: titleSm),
        for (final x in a.whereType<Map>())
          InkWell(key: Key('dd_rep_${x['phone']}'), onTap: () => _doSearch('phone', '${x['phone']}'), child: Text('${x['phone']} (${x['count']})', style: t(13, weight: FontWeight.w800, color: AppColors.orange))),
      ]),
    );
  }

  Widget _row(Map x) {
    final id = (x['id'] as num).toInt();
    final late = x['late'] == true, fast = x['fast'] == true;
    final ab = (x['abandons'] as num?)?.toInt() ?? 0;
    final det = _open[id];
    final focus = widget.focusOrderId == id;
    return Padding(
      key: focus ? _focusKey : null,
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        key: Key('dd_row_$id'),
        borderColor: focus && _focusLit ? AppColors.orange : null,
        child: InkWell(
          onTap: () => _toggle(id),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('#$id  ${tr(_st['${x['status']}'] ?? '${x['status']}')}${late ? '  ${tr('⚠ متأخر')}' : ''}${fast ? '  ${tr('سريع جدًا')}' : ''}${ab > 0 ? '  ${trArgs('تخلّى {0}×', [ab])}' : ''}', style: titleSm),
            Text([
              if ((x['created_at'] as num? ?? 0) > 0) _tm(x['created_at'] as num),
              if (x['pd_cust_phone'] != null) '${x['pd_cust_phone']}',
              if (x['pd_price'] != null) trArgs('{0} ج', [x['pd_price']]),
              if (x['courier_name'] != null) '${x['courier_name']}',
            ].join(' · '), style: caption),
            if (_open.containsKey(id) && det == null) const Padding(padding: EdgeInsets.all(6), child: LinearProgressIndicator()),
            if (det != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(key: Key('dd_detail_$id'), crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (det['pd_cust_phone'] != null) Text(trArgs('العميل: {0}', [det['pd_cust_phone']]), style: caption),
                  if (det['pd_price'] != null) Text(trArgs('السعر: {0} ج', [det['pd_price']]), style: caption),
                  if ('${det['pd_note'] ?? ''}'.isNotEmpty) Text(trArgs('التفاصيل: {0}', [det['pd_note']]), style: caption),
                  if ('${det['dropoff_text'] ?? ''}'.isNotEmpty) Text(trArgs('العنوان: {0}', [det['dropoff_text']]), style: caption),
                  if (det['courier_name'] != null) Text(trArgs('المندوب: {0}{1}', [det['courier_name'], det['courier_phone'] != null ? ' — ${det['courier_phone']}' : '']), style: caption),
                  Text(trArgs('قبول {0} · استلام {1} · توصيل {2} · إجمالي {3}', [_mn(det['accept_secs']), _mn(det['pickup_secs']), _mn(det['leg_secs']), _mn(det['total_secs'])]), style: caption),
                  for (final v in ((det['events'] as List?) ?? const []).whereType<Map>())
                    Text([
                      if (_tm(v['at'] as num).isNotEmpty) _tm(v['at'] as num),
                      '${_st['${v['to']}'] ?? v['to']} (${_ev['${v['by']}'] ?? v['by']})',
                    ].join(' — '), style: caption),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final d = _d;
    final custom = _from != null || _to != null;
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        PageHeader(title: 'لوحة الدليفري', subtitle: widget.shop ? 'أوردرات المحل' : 'أوردرات الصيدلية'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, children: [
              for (final r in const [['today', 'اليوم'], ['week', 'أسبوع'], ['month', 'الشهر'], ['all', 'الكل']])
                ChoiceChip(key: Key('dd_range_${r[0]}'), label: Text(r[1]), selected: _range == r[0] && !custom, onSelected: (_) { _range = r[0]; _from = _to = null; _load(); }),
            ]),
            Row(children: [
              TextButton(key: Key('dd_from'), onPressed: () => _pickDate(true), child: Text(_from == null ? 'من' : _ymd(_from!))),
              TextButton(key: Key('dd_to'), onPressed: () => _pickDate(false), child: Text(_to == null ? 'إلى' : _ymd(_to!))),
              TextButton(key: Key('dd_apply'), onPressed: custom ? _load : null, child: const Text('تطبيق')),
              const Spacer(),
              TextButton.icon(key: Key('dd_export'), onPressed: _export, icon: Icon(Icons.download, size: 18), label: Text('CSV')),
            ]),
            Row(children: [
              DropdownButton<String>(key: Key('dd_kind'), value: _kind, items: [DropdownMenuItem(value: 'phone', child: Text('رقم عميل')), DropdownMenuItem(value: 'courier', child: Text('مندوب'))], onChanged: (v) => setState(() => _kind = v ?? 'phone')),
              SizedBox(width: 8),
              Expanded(child: TextField(key: Key('dd_q'), controller: _q, maxLength: 40, decoration: InputDecoration(hintText: tr('ابحث…'), counterText: ''), onSubmitted: (_) => _doSearch())),
              IconButton(key: Key('dd_search'), icon: Icon(Icons.search), onPressed: () => _doSearch()),
            ]),
            if (_search) TextButton(key: Key('dd_back'), onPressed: _load, child: const Text('رجوع للوحة')),
          ]),
        ),
        if (_loading && d == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (_error != null) Text(_error!, key: const Key('dd_error'), style: caption),
              if (d != null && !_search) ...[
                _summary(d['summary'] as Map),
                if (d['truncated'] == true) Text(trArgs('تم عرض أحدث {0} أوردر فقط', [(d['summary'] as Map)['total']]), style: caption),
                Text(trArgs('حد التأخير: {0}', [(d['late_minutes'] ?? 0) != 0 ? '${d['late_minutes']}${tr(' د (من الاستلام للتسليم)')}' : 'غير مفعّل']), key: const Key('dd_late'), style: caption),
                _repeat('عملاء متكررون اليوم', d['repeat_today'] as List?),
                _repeat('عملاء دائمون هذا الشهر', d['regular_month'] as List?),
              ],
              if (d != null && _search) ...[
                if (d.containsKey('phone')) ...[
                  Wrap(spacing: 8, children: [_stat('${d['today']}', 'اليوم'), _stat('${d['month']}', 'هذا الشهر'), _stat('${d['total']}', 'الإجمالي')]),
                  Text(trArgs('العميل {0} — بدون الملغي', [d['phone']]), key: const Key('dd_phone_res'), style: caption),
                ] else if (((d['couriers'] as List?) ?? const []).isNotEmpty) ...[
                  Text(joinList(d['couriers'] as List), style: caption),
                  _summary(d['summary'] as Map),
                ] else
                  Text('لا مندوب بهذا الاسم/الرقم تعامل معك', key: Key('dd_no_courier'), style: caption),
              ],
              SizedBox(height: 10),
              for (final x in _items.whereType<Map>()) _row(x),
              if (_items.isEmpty && !_loading && _error == null && !_search) Text('لا أوردرات في هذه الفترة', key: Key('dd_empty'), style: caption),
              if (!_search && d != null && d['has_more'] == true)
                OutlinedButton(key: Key('dd_more'), onPressed: _loading ? null : () => _load(more: true), child: const Text('المزيد')),
            ]),
          ),
      ]),
    );
  }
}
