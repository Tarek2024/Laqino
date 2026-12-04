import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// محرر خيارات صنف المحل — نفس مسار main:
/// GET/POST /owner/shops/<id>/items/<iid>/options
/// variant = إلزامي/اختياري باختيار واحد، addon = إضافات (مش إلزامية).
class ShopItemOptionsScreen extends StatefulWidget {
  final int shopId;
  final int itemId;
  final String itemName;
  const ShopItemOptionsScreen(
      {super.key, required this.shopId, required this.itemId, required this.itemName});
  @override
  State<ShopItemOptionsScreen> createState() => _ShopItemOptionsScreenState();
}

class _Group {
  TextEditingController name;
  String kind;
  bool required;
  List<_Value> values;
  _Group(this.name, this.kind, this.required, this.values);
}

class _Value {
  TextEditingController name;
  TextEditingController delta;
  _Value(this.name, this.delta);
}

class _ShopItemOptionsScreenState extends State<ShopItemOptionsScreen> {
  List<_Group> _groups = [];
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final g in _groups) {
      g.name.dispose();
      for (final v in g.values) {
        v.name.dispose();
        v.delta.dispose();
      }
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.ownerShopItemOptions(widget.shopId, widget.itemId);
      final groups = <_Group>[];
      for (final g in r) {
        final m = g as Map;
        groups.add(_Group(
          TextEditingController(text: '${m['name_ar'] ?? ''}'),
          '${m['kind'] ?? 'variant'}',
          m['required'] == true,
          [
            for (final v in ((m['values'] as List?) ?? const []))
              _Value(TextEditingController(text: '${(v as Map)['name_ar'] ?? ''}'),
                  TextEditingController(text: '${(v['price_delta'] as num?)?.round() ?? 0}'))
          ],
        ));
      }
      if (!mounted) return;
      setState(() { _groups = groups; _loading = false; _error = null; });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';
      });
    }
  }

  Future<void> _save() async {
    final payload = <Map<String, dynamic>>[];
    for (final g in _groups) {
      final name = g.name.text.trim();
      if (name.length < 2) { setState(() => _error = 'اسم المجموعة لازم يكون حرفين على الأقل'); return; }
      final values = <Map<String, dynamic>>[];
      for (final v in g.values) {
        final vn = v.name.text.trim();
        if (vn.isEmpty) { setState(() => _error = 'في اختيار من غير اسم'); return; }
        values.add({'name_ar': vn, 'price_delta': int.tryParse(v.delta.text.trim()) ?? 0});
      }
      if (values.isEmpty) { setState(() => _error = 'كل مجموعة تحتاج اختيار واحد على الأقل'); return; }
      payload.add({'name_ar': name, 'kind': g.kind, 'required': g.kind == 'variant' ? g.required : false, 'values': values});
    }
    setState(() { _busy = true; _error = null; });
    try {
      await live.client.ownerShopSetItemOptions(widget.shopId, widget.itemId, payload);
      if (!mounted) return;
      showAppSnack(context, 'اتحفظت الخيارات');
      Navigator.of(context).maybePop();
    } catch (e) {
      if (mounted) setState(() => _error = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر');
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(title: 'خيارات الصنف', subtitle: widget.itemName),
          Padding(
            padding: const EdgeInsets.all(16),
            child: _loading
                ? const Center(child: Padding(padding: EdgeInsets.all(30), child: CircularProgressIndicator(color: AppColors.orange)))
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_error != null) ...[
                      AppCard(child: Text(_error!, style: t(13, color: AppColors.red, weight: FontWeight.w700))),
                      const SizedBox(height: 12),
                    ],
                    for (var gi = 0; gi < _groups.length; gi++) ...[
                      AppCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          TextField(
                            controller: _groups[gi].name,
                            style: t(15, weight: FontWeight.w800),
                            decoration: const InputDecoration(labelText: 'اسم المجموعة (مثال: المقاس)'),
                          ),
                          const SizedBox(height: 6),
                          Row(children: [
                            ChoiceChip(
                              label: const Text('اختيار واحد'),
                              selected: _groups[gi].kind == 'variant',
                              onSelected: (_) => setState(() => _groups[gi].kind = 'variant'),
                            ),
                            const SizedBox(width: 8),
                            ChoiceChip(
                              label: const Text('إضافات'),
                              selected: _groups[gi].kind == 'addon',
                              onSelected: (_) => setState(() => _groups[gi].kind = 'addon'),
                            ),
                          ]),
                          if (_groups[gi].kind == 'variant')
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              activeColor: AppColors.orange,
                              value: _groups[gi].required,
                              onChanged: (x) => setState(() => _groups[gi].required = x),
                              title: Text('إلزامي', style: t(13, weight: FontWeight.w700)),
                            ),
                          for (var vi = 0; vi < _groups[gi].values.length; vi++)
                            Row(children: [
                              Expanded(
                                child: TextField(
                                  controller: _groups[gi].values[vi].name,
                                  style: t(14, weight: FontWeight.w700),
                                  decoration: const InputDecoration(labelText: 'الاختيار'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 90,
                                child: TextField(
                                  controller: _groups[gi].values[vi].delta,
                                  keyboardType: TextInputType.number,
                                  style: t(14, weight: FontWeight.w700),
                                  decoration: const InputDecoration(labelText: 'فرق السعر'),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.close, size: 18, color: AppColors.red),
                                onPressed: () => setState(() => _groups[gi].values.removeAt(vi)),
                              ),
                            ]),
                          TextButton.icon(
                            onPressed: () => setState(() =>
                                _groups[gi].values.add(_Value(TextEditingController(), TextEditingController(text: '0')))),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('اختيار تاني'),
                          ),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: TextButton(
                              onPressed: () => setState(() => _groups.removeAt(gi)),
                              child: Text('حذف المجموعة', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                            ),
                          ),
                        ]),
                      ),
                      const SizedBox(height: 10),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _groups.add(_Group(TextEditingController(), 'variant', true,
                          [_Value(TextEditingController(), TextEditingController(text: '0'))]))),
                      icon: const Icon(Icons.add_outlined, size: 18),
                      label: const Text('أضف مجموعة اختيارات'),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : _save,
                        style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                        child: Text(_busy ? 'بنحفظ...' : 'حفظ الخيارات',
                            style: t(14, weight: FontWeight.w800, color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text('لو مسحت كل المجموعات وحفظت، الصنف يرجع من غير خيارات.', style: caption),
                  ]),
          ),
        ],
      ),
    );
  }
}
