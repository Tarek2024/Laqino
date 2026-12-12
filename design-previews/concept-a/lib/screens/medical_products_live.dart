import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'med_sections.dart' show PharmacyChip, gridCardWidth, gridCardHeight, gridGap, gridPad;

String _err(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// منتجات الصيدليات (main: GET /medical/products + /medical/product-categories):
/// بحث + تصنيفات + عدّاد + عرض المزيد، زي تبويب المنتجات في الويب.
class MedicalProductsPage extends StatefulWidget {
  const MedicalProductsPage({super.key});
  @override
  State<MedicalProductsPage> createState() => _MedicalProductsPageState();
}

class _MedicalProductsPageState extends State<MedicalProductsPage> {
  final _q = TextEditingController();
  List _cats = const [];
  List _items = const [];
  int _total = 0, _limit = 20;
  int? _cat;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(cats: true);
  }

  Future<void> _load({bool cats = false}) async {
    setState(() => _loading = true);
    try {
      if (cats) _cats = await live.client.productCategories(regionId: live.listRegionId);
      final r = await live.client.medicalProducts(q: _q.text.trim(), categoryId: _cat, regionId: live.listRegionId, limit: _limit);
      _items = (r['items'] as List?) ?? const [];
      _total = ((r['total'] as num?) ?? _items.length).toInt();
      _error = null;
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  /// كارت المنتج: صورة المنتج كغلاف مالي لو موجودة، ونفس البديل بتاع باقي الكروت لو مفيش.
  Widget _productCard(Map x, double width) {
    final id = (x['id'] as num).toInt();
    final imgs = (x['images'] as List?) ?? const [];
    final url = imgs.isEmpty
        ? null
        : live.client.productImageUrl(id, (imgs.first as num).toInt());
    final brand = '${x['brand'] ?? ''}';
    final ph = '${x['pharmacy'] ?? ''}';
    return SizedBox(
      height: gridCardHeight(),
      child: PharmacyChip(
        key: Key('prod_$id'),
        width: width,
        name: entityTitle(x),
        addr: ph,
        open: false,
        showStatus: false,
        icon: Icons.medication_outlined,
        imageUrl: url,
        category: brand.isEmpty ? 'منتجات' : brand,
        meta: x['price'] == null ? null : trArgs('{0} ج', [x['price']]),
        onTap: null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'منتجات الصيدليات', subtitle: 'ابحث في عروض الصيدليات'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            Expanded(child: TextField(key: const Key('prod_search'), controller: _q, textInputAction: TextInputAction.search, onSubmitted: (_) { _limit = 20; _load(); }, decoration: InputDecoration(hintText: tr('اسم المنتج أو الماركة')))),
            IconButton(key: Key('prod_search_btn'), icon: Icon(Icons.search), onPressed: () { _limit = 20; _load(); }),
          ]),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: EdgeInsets.symmetric(horizontal: 12), children: [
            Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(key: Key('prod_cat_all'), label: const Text('الكل'), selected: _cat == null, onSelected: (_) { _cat = null; _limit = 20; _load(); })),
            for (final c in _cats.whereType<Map>())
              Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(key: Key('prod_cat_${c['id']}'), label: Text('${c['name']}'), selected: _cat == (c['id'] as num).toInt(), onSelected: (_) { _cat = (c['id'] as num).toInt(); _limit = 20; _load(); })),
          ]),
        ),
        if (_loading && _items.isEmpty)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, key: const Key('prod_error'), style: caption)),
          if (_error == null && _items.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text('مفيش منتجات دلوقتي. جرّب كلمة تانية.', key: const Key('prod_empty'), style: caption)),
          if (_items.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6), child: Text(trArgs('{0} منتج', [_total]), key: const Key('prod_count'), style: caption)),
          // نفس كارت/شبكة الرئيسية: غلاف مالي بصورة المنتج، والاسم والسعر والشركة تحته.
          if (_items.isNotEmpty)
            LayoutBuilder(builder: (ctx, cs) {
              final w = gridCardWidth(cs.maxWidth);
              return Padding(
                padding: EdgeInsets.symmetric(horizontal: gridPad),
                child: Wrap(spacing: gridGap, runSpacing: gridGap, children: [
                  for (final x in _items.whereType<Map>()) _productCard(x, w),
                ]),
              );
            }),
          if (_items.length < _total)
            Padding(padding: EdgeInsets.all(16), child: OutlinedButton(key: Key('prod_more'), onPressed: () { _limit += 20; _load(); }, child: const Text('عرض المزيد'))),
        ],
      ]),
    );
  }
}
