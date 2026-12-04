import '../ui.dart';
import '../data.dart';
import '../theme.dart';

/// اختيارات صنف محل (main: shop_item_options).
/// variant = إلزامي، اختيار واحد (مقاس...). addon = إضافات اختيارية، أكتر من واحد.
class ItemPick {
  final List<int> ids;
  final int extra; // مجموع فروق الأسعار
  final String label;
  const ItemPick(this.ids, this.extra, this.label);
}

Future<ItemPick?> showItemOptionsSheet(BuildContext context, MenuItem m) {
  return showModalBottomSheet<ItemPick>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (_) => Directionality(textDirection: TextDirection.rtl, child: _ItemOptionsSheet(m)),
  );
}

class _ItemOptionsSheet extends StatefulWidget {
  final MenuItem m;
  const _ItemOptionsSheet(this.m);
  @override
  State<_ItemOptionsSheet> createState() => _ItemOptionsSheetState();
}

class _ItemOptionsSheetState extends State<_ItemOptionsSheet> {
  final Map<int, int> _variant = {}; // group index -> value id
  final Map<int, Set<int>> _addons = {}; // group index -> value ids

  int get _extra {
    var d = 0.0;
    for (var gi = 0; gi < widget.m.groups.length; gi++) {
      for (final v in widget.m.groups[gi].values) {
        if (_variant[gi] == v.id || (_addons[gi]?.contains(v.id) ?? false)) d += v.delta;
      }
    }
    return d.round();
  }

  bool get _valid {
    for (var gi = 0; gi < widget.m.groups.length; gi++) {
      final g = widget.m.groups[gi];
      if (g.kind == 'variant' && g.required && _variant[gi] == null) return false;
    }
    return true;
  }

  ItemPick _pick() {
    final ids = <int>[];
    final names = <String>[];
    for (var gi = 0; gi < widget.m.groups.length; gi++) {
      for (final v in widget.m.groups[gi].values) {
        if (_variant[gi] == v.id || (_addons[gi]?.contains(v.id) ?? false)) {
          ids.add(v.id);
          names.add(v.name);
        }
      }
    }
    return ItemPick(ids, _extra, names.join(sep()));
  }

  String _delta(double d) => d == 0 ? '' : (d > 0 ? trArgs('+{0} ج', [d.round()]) : trArgs('{0} ج', [d.round()]));

  @override
  Widget build(BuildContext context) {
    final m = widget.m;
    final total = m.price + _extra;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .85),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Text(m.name, style: titleMd),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                children: [
                  for (var gi = 0; gi < m.groups.length; gi++) ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      Text(m.groups[gi].name, style: bodyBold),
                      const SizedBox(width: 8),
                      Text(m.groups[gi].kind == 'variant' ? (m.groups[gi].required ? 'اختيار إلزامي' : 'اختيار') : 'إضافات اختيارية',
                          style: caption),
                    ]),
                    for (final v in m.groups[gi].values)
                      if (m.groups[gi].kind == 'variant')
                        RadioListTile<int>(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: AppColors.orange,
                          value: v.id,
                          groupValue: _variant[gi],
                          onChanged: (x) => setState(() => _variant[gi] = x!),
                          title: Text(v.name, style: t(14, weight: FontWeight.w700)),
                          secondary: Text(_delta(v.delta), style: caption),
                        )
                      else
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          activeColor: AppColors.orange,
                          value: _addons[gi]?.contains(v.id) ?? false,
                          onChanged: (x) => setState(() {
                            final s = _addons.putIfAbsent(gi, () => <int>{});
                            x == true ? s.add(v.id) : s.remove(v.id);
                          }),
                          title: Text(v.name, style: t(14, weight: FontWeight.w700)),
                          secondary: Text(_delta(v.delta), style: caption),
                        ),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('item_options_add'),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: _valid ? () => Navigator.of(context).pop(_pick()) : null,
                  child: Text(_valid ? trArgs('أضف للسلة · {0} ج', [total]) : 'اختار الاختيارات الإلزامية',
                      style: t(14, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
