import '../ui.dart';
import '../cart.dart';
import '../data.dart';
import 'restaurants.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'inquiries_live.dart';
import 'directory_detail_live.dart';
import '../region_badge.dart';

/// ألقاب/أنواع نشاط زي اللي في السيرفر بالحرف (core/helpers.py:Q_TITLES): «دكتور أحمد قطب» = «أحمد قطب»،
/// واستعلام من كلمة منهم بس («دكتور»، «مطعم»، «صيدلية») معناه «وريني القسم ده» مش «بحث فاشل».
const _qTitles = {'دكتور', 'دكتوره', 'د', 'طبيب', 'صيدليه', 'مطعم', 'محل', 'معمل', 'سوق'};

String _normAr(String s) => s
    .replaceAll(RegExp(r'[\u064B-\u0652\u0670]'), '') // تشكيل
    .replaceAll('ة', 'ه')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .toLowerCase()
    .trim();

/// الاستعلام كله ألقاب/أنواع بس؟ (نفس search_kinds في السيرفر: كل كلمة بعد التطبيع في القائمة)
bool _titleOnlyQuery(String q) {
  final ws = _normAr(q).split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) => w.replaceAll('.', '')).toList();
  return ws.isNotEmpty && ws.every(_qTitles.contains);
}

/// أنواع أقسام تانية (مطعم/محل/سوق): كارت «مش لاقي دواك؟» مالوش معنى عليها —
/// البحث فشل لأن مفيش نتايج في القسم ده، مش لأن الدوا مش موجود.
const _otherKinds = {'مطعم', 'محل', 'سوق'};

bool _otherKindQuery(String q) {
  final ws = _normAr(q)
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) => w.replaceAll('.', ''));
  return ws.any(_otherKinds.contains);
}

/// البحث الشامل (وضع متصل): GET /api/search، أدوية وصيدليات وإعلانات وتخصصات.
class SearchLivePage extends StatefulWidget {
  const SearchLivePage({super.key});
  @override
  State<SearchLivePage> createState() => _SearchLivePageState();
}

class _SearchLivePageState extends State<SearchLivePage> {
  final _q = TextEditingController();
  Map? _r;
  bool _loading = false;
  String? _error;
  bool _sending = false;
  String _lastQ = ''; // آخر استعلام اتبعت فعلًا للسيرفر (نتايج _r بتاعته) — مش النص الحالي في الخانة

  /// مفيش دوا بالاسم ده: ابعت استفسار للصيدليات (POST /medical/inquiries) بالاسم اللي اتكتب، بزرار مش تلقائي.
  Future<void> _sendInquiry() async {
    final q = _lastQ;
    final rid = live.listRegionId;
    if (rid == null) { showAppSnack(context, 'اختار منطقتك الأول'); return; }
    setState(() => _sending = true);
    try {
      await live.client.createMedicineInquiry(q, rid);
      if (!mounted) return;
      showAppSnack(context, 'الاستفسار اتبعت للصيدليات');
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AppDirectionality(child: MedicineInquiriesPage())));
    } catch (e) {
      if (mounted) showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'));
    }
    if (mounted) setState(() => _sending = false);
  }

  Future<void> _go() async {
    final q = _q.text.trim();
    if (q.length < 2) {
      setState(() {
        _error = 'اكتب حرفين على الأقل';
        _r = null;
        _lastQ = '';
      });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final r = await live.client.globalSearch(q, regionId: live.listRegionId);
      if (mounted) setState(() { _r = r; _lastQ = q; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'); });
    }
  }

  List<Widget> _section(String title, String key, String Function(Map) line, {void Function(Map)? onTap}) {
    final items = ((_r?[key] as List?) ?? const []).whereType<Map>().toList();
    if (items.isEmpty) return const [];
    return [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6), child: Text(title, style: titleSm)),
      for (final m in items)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: onTap == null
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(line(m), style: body))
              : AppCard(
            onTap: () => onTap(m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line(m), style: body),
                if (outOfRegionBadge(m, compact: true) != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: outOfRegionBadge(m, compact: true)!,
                    ),
                  ),
              ],
            ),
          ),
        ),
    ];
  }

  /// الضغط على طبيب/معمل في نتايج البحث بيفتح صفحة التفاصيل الموجودة
  /// (نفس صفحة دليل الأطباء/المعامل: GET /api/<kind>/<id>).
  void _openDirectory(String kind, Map m) {
    final id = (m['id'] as num?)?.toInt() ?? 0;
    if (id <= 0) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DirectoryDetailPage(kind: kind, id: id, name: entityName(m), row: Map<String, dynamic>.from(m as Map))));
  }

  /// الضغط على صنف محل/مطعم في نتايج البحث بيفتح المحل نفسه.
  void _openShop(Map m) {
    final sid = (m['shop_id'] as num?)?.toInt() ?? 0;
    if (sid <= 0) return;
    final name = entityName({'name_ar': m['shop_name'], 'name_en': m['shop_name_en']});
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AppDirectionality(
            child: RestaurantPage(
                cart: CartModel.shared,
                restaurant: Restaurant(name, '', '', (m['address'] ?? '').toString(), 0,
                    Icons.storefront_outlined, AppColors.orange, AppColors.orange,
                    open: m['is_open'] != 0 && m['is_open'] != false, id: sid)))));
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final empty = _error == null && _r != null && const ['medicines', 'pharmacies', 'doctors', 'labs', 'shop_items', 'listings', 'specialties', 'products'].every((k) => ((_r![k] as List?) ?? const []).isEmpty);
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'بحث'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: TextField(
            key: const Key('global_search'),
            controller: _q,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _go(),
            decoration: InputDecoration(hintText: tr('دوا، صيدلية، دكتور، معمل، إعلان، تخصص...'), suffixIcon: IconButton(icon: Icon(Icons.search), onPressed: _go)),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: Key('search_my_inquiries'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AppDirectionality(child: MedicineInquiriesPage()))),
              icon: Icon(Icons.forum_outlined, size: 18),
              label: const Text('استفساراتي وردود الصيدليات'),
            ),
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: t(13, color: AppColors.muted))),
        if (_r?['needs_region'] == true) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('اختار منطقتك عشان نتائج الأدوية والصيدليات تبقى دقيقة', style: t(12, color: AppColors.muted))),
        if (empty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('مفيش نتايج', style: t(13, color: AppColors.muted)))),
        // كارت «مش لاقي دواك؟» (بيبعت استفسار للصيدليات فعلًا) يظهر بس لما البحث
        // ما لقيش حاجة في أي قسم والاستعلام مش لقب/نوع لوحده. مطابقة أطباء/معامل/
        // محلات/إعلانات/تخصصات معناها البحث نجح، فالكارت يختفي خالص.
        if (_r != null && empty && _error == null && _lastQ.trim().length >= 2 && _r!['needs_region'] != true && !_titleOnlyQuery(_lastQ) && !_otherKindQuery(_lastQ))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('مش لاقي دواك؟', style: titleSm),
                const SizedBox(height: 4),
                Text('ابعت استفسار للصيدليات في منطقتك وهيردوا عليك', style: caption),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('search_send_inquiry'),
                    style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                    onPressed: _sending ? null : _sendInquiry,
                    child: Text(_sending ? 'بنبعت...' : trArgs('ابعت استفسار للصيدليات: {0}', [_lastQ])),
                  ),
                ),
              ]),
            ),
          ),
        ..._section('أدوية', 'medicines', (m) => trArgs('{0} • {1} ج • {2}', [m['medicine_name'], m['price'], m['pharmacy']])),
        ..._section('صيدليات', 'pharmacies', (m) => '${entityName(m)} • ${m['region_name'] ?? ''} • ${m['address'] ?? ''}'),
        ..._section('أطباء', 'doctors', (m) => '${entityName(m)} • ${pickName(m, 'specialty')} • ${pickName(m, 'clinic_name')}',
            onTap: (m) => _openDirectory('doctors', m)),
        ..._section('معامل تحاليل', 'labs', (m) => '${entityName(m)} • ${m['region_name'] ?? ''} • ${m['address'] ?? ''}',
            onTap: (m) => _openDirectory('labs', m)),
        ..._section('أصناف المحلات والمطاعم', 'shop_items',
            (m) => trArgs('{0} • {1} ج • {2}', [entityName(m), m['price'] ?? '', entityName({'name_ar': m['shop_name'], 'name_en': m['shop_name_en']})]),
            onTap: _openShop),
        ..._section('إعلانات', 'listings', (m) => trArgs('{0} • {1} ج • {2}', [entityTitle(m), m['price'] ?? '', m['category'] ?? ''])),
        ..._section('منتجات', 'products', (m) => trArgs('{0} • {1} ج • {2}', [entityTitle(m), m['price'] ?? '', m['pharmacy'] ?? ''])),  // كان الرد بيرجّع المنتجات ويحسبها في «فاضي» من غير ما يعرضها
        ..._section('تخصصات', 'specialties', (m) => entityName(m).isEmpty ? '$m' : entityName(m)),
      ]),
    );
  }
}
