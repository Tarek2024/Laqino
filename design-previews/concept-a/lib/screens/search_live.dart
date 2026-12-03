import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// البحث الشامل (وضع متصل): GET /api/search، أدوية وصيدليات وإعلانات وتخصصات وأنواع خدمات.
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

  Future<void> _go() async {
    final q = _q.text.trim();
    if (q.length < 2) {
      setState(() => _error = 'اكتب حرفين على الأقل');
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final r = await live.client.globalSearch(q, regionId: live.currentRegion?.id ?? live.userRegionId);
      if (mounted) setState(() { _r = r; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر'; });
    }
  }

  List<Widget> _section(String title, String key, String Function(Map) line) {
    final items = ((_r?[key] as List?) ?? const []).whereType<Map>().toList();
    if (items.isEmpty) return const [];
    return [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6), child: Text(title, style: titleSm)),
      for (final m in items)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: AppCard(child: Text(line(m), style: body)),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final empty = _r != null && const ['medicines', 'pharmacies', 'listings', 'specialties', 'service_types', 'products'].every((k) => ((_r![k] as List?) ?? const []).isEmpty);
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
            decoration: InputDecoration(hintText: 'دوا، صيدلية، إعلان، تخصص...', suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _go)),
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: t(13, color: AppColors.muted))),
        if (_r?['needs_region'] == true) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('اختار منطقتك عشان نتائج الأدوية والصيدليات تبقى دقيقة', style: t(12, color: AppColors.muted))),
        if (empty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('مفيش نتايج', style: t(13, color: AppColors.muted)))),
        ..._section('أدوية', 'medicines', (m) => '${m['medicine_name']} • ${m['price']} ج • ${m['pharmacy']}'),
        ..._section('صيدليات', 'pharmacies', (m) => '${m['name_ar']} • ${m['region_name'] ?? ''} • ${m['address'] ?? ''}'),
        ..._section('إعلانات', 'listings', (m) => '${m['title']} • ${m['price'] ?? ''} ج • ${m['category'] ?? ''}'),
        ..._section('تخصصات', 'specialties', (m) => '${m['name_ar'] ?? m}'),
        ..._section('أنواع خدمات', 'service_types', (m) => '${m['name_ar'] ?? m}'),
      ]),
    );
  }
}
