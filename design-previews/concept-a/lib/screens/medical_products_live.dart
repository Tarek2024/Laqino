import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

String _err(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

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
      if (cats) _cats = await live.client.productCategories(regionId: live.userRegionId);
      final r = await live.client.medicalProducts(q: _q.text.trim(), categoryId: _cat, regionId: live.userRegionId, limit: _limit);
      _items = (r['items'] as List?) ?? const [];
      _total = ((r['total'] as num?) ?? _items.length).toInt();
      _error = null;
    } catch (e) {
      _error = _err(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'منتجات الصيدليات', subtitle: 'ابحث في عروض الصيدليات'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            Expanded(child: TextField(key: const Key('prod_search'), controller: _q, textInputAction: TextInputAction.search, onSubmitted: (_) { _limit = 20; _load(); }, decoration: const InputDecoration(hintText: 'اسم المنتج أو الماركة'))),
            IconButton(key: const Key('prod_search_btn'), icon: const Icon(Icons.search), onPressed: () { _limit = 20; _load(); }),
          ]),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(key: const Key('prod_cat_all'), label: const Text('الكل'), selected: _cat == null, onSelected: (_) { _cat = null; _limit = 20; _load(); })),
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
          if (_items.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6), child: Text('$_total منتج', key: const Key('prod_count'), style: caption)),
          for (final x in _items.whereType<Map>())
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: AppCard(
                key: Key('prod_${x['id']}'),
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${x['title']}', style: titleSm),
                    if ('${x['brand'] ?? ''}'.isNotEmpty) Text('${x['brand']}', style: caption),
                    if ('${x['pharmacy'] ?? ''}'.isNotEmpty) Text('${x['pharmacy']}', style: caption),
                  ])),
                  Text('${x['price']} ج', style: t(14, weight: FontWeight.w800, color: AppColors.orange)),
                ]),
              ),
            ),
          if (_items.length < _total)
            Padding(padding: const EdgeInsets.all(16), child: OutlinedButton(key: const Key('prod_more'), onPressed: () { _limit += 20; _load(); }, child: const Text('عرض المزيد'))),
        ],
      ]),
    );
  }
}
