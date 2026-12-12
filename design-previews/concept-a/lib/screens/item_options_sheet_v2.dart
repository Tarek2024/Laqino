import 'package:flutter/material.dart' hide Text;

import '../data.dart';
import '../ui.dart';
import '../i18n.dart';
import '../theme.dart';

/// اختيار العميل من شيت الاختيارات — نفس عقد السلة: ids + مجموع الفروق + وصف.
class ItemPick {
  final List<int> ids;
  final int extra; // مجموع فروق الأسعار (حجم + إضافات)
  final String label;
  const ItemPick(this.ids, this.extra, this.label);
}

/// شيت اختيارات الصنف (main: shop_item_options) — التصميم الحالي.
/// يشتغل مع أي صنف عنده `groups` من السيرفر، مهما كان نوع المحل
/// (مطعم/سوبر ماركت/أي محل بمنيو). صنف من غير groups مابيفتحش شيت أصلاً.
Future<ItemPick?> showItemOptionsSheetV2(BuildContext context, MenuItem m) {
  return showModalBottomSheet<ItemPick>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x66000000),
    builder: (_) => SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .9),
          child: ItemOptionsSheetV2(item: m),
        ),
      ),
    ),
  );
}

class ItemOptionsSheetV2 extends StatefulWidget {
  /// اختيارات مبدئية للرندر (group index -> value id).
  final Map<int, int> initialVariant;
  final Map<int, Set<int>> initialAddons;
  final MenuItem item;

  /// لو اتبعتت، الشيت بيناديها بالاختيار بدل ما يقفل بنفسه (للتست/التضمين).
  final void Function(ItemPick)? onAdd;

  const ItemOptionsSheetV2({
    super.key,
    required this.item,
    this.initialVariant = const {},
    this.initialAddons = const {},
    this.onAdd,
  });

  @override
  State<ItemOptionsSheetV2> createState() => _ItemOptionsSheetV2State();
}

class _ItemOptionsSheetV2State extends State<ItemOptionsSheetV2> {
  late final Map<int, int> _variant = Map<int, int>.from(widget.initialVariant);
  late final Map<int, Set<int>> _addons = {
    for (final e in widget.initialAddons.entries) e.key: Set<int>.from(e.value)
  };

  /// مجموع فروق الإضافات بس (مش الأحجام) — بيتعرض في الفوتر كسطر منفصل.
  int get _addonsTotal {
    var d = 0.0;
    for (var gi = 0; gi < widget.item.groups.length; gi++) {
      final g = widget.item.groups[gi];
      if (g.kind == 'variant') continue;
      for (final v in g.values) {
        if (_addons[gi]?.contains(v.id) ?? false) d += v.delta;
      }
    }
    return d.round();
  }

  /// إجمالي الزيادة فوق الأساس (حجم + إضافات).
  int get _extra {
    var d = 0.0;
    for (var gi = 0; gi < widget.item.groups.length; gi++) {
      for (final v in widget.item.groups[gi].values) {
        if (_variant[gi] == v.id || (_addons[gi]?.contains(v.id) ?? false)) d += v.delta;
      }
    }
    return d.round();
  }

  String? get _missingGroup {
    for (var gi = 0; gi < widget.item.groups.length; gi++) {
      final g = widget.item.groups[gi];
      if (g.kind == 'variant' && g.required && _variant[gi] == null) return g.name;
    }
    return null;
  }

  bool get _valid => _missingGroup == null;

  /// اختيار العميل بالعقد اللي السلة بتستناه.
  ItemPick _pick() {
    final ids = <int>[];
    final names = <String>[];
    for (var gi = 0; gi < widget.item.groups.length; gi++) {
      for (final v in widget.item.groups[gi].values) {
        if (_variant[gi] == v.id || (_addons[gi]?.contains(v.id) ?? false)) {
          ids.add(v.id);
          names.add(v.name);
        }
      }
    }
    return ItemPick(ids, _extra, names.join(sep()));
  }

  void _submit() {
    final pick = _pick();
    final cb = widget.onAdd;
    if (cb != null) {
      cb(pick);
      return;
    }
    Navigator.of(context).maybePop(pick);
  }

  String _money(int v) => trArgs('{0} ج', [v]);

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final m = widget.item;
    final total = m.price + _extra;
    return AppDirectionality(
      child: Container(
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: const [
            BoxShadow(color: Color(0x14000000), blurRadius: 28, offset: Offset(0, -8)),
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 44,
              height: 4,
              decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(99)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0x1AFF6B00),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  tr(m.groups.any((g) => g.kind == 'variant' && g.required) ? 'مطلوب' : 'اختياري'),
                  style: t(11, weight: FontWeight.w800, color: AppColors.orange),
                ),
              ),
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(m.name, style: t(19, weight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(
                      m.description.isEmpty ? tr('اختار التفاصيل عشان نكمّل طلبك') : m.description,
                      style: t(12.5, color: AppColors.muted, height: 1.5),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(_money(total), style: t(20, weight: FontWeight.w900, color: AppColors.orange)),
                  Text(tr('الإجمالي'), style: t(10.5, weight: FontWeight.w700, color: AppColors.muted)),
                ]),
              ]),
            ]),
          ),
          const SizedBox(height: 14),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              children: [
                for (var gi = 0; gi < m.groups.length; gi++) _groupCard(gi, m.groups[gi]),
              ],
            ),
          ),
          _footer(total),
        ]),
      ),
    );
  }

  Widget _groupCard(int gi, dynamic g) {
    final isVariant = g.kind == 'variant';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.line),
        boxShadow: const [BoxShadow(color: Color(0x0A000000), blurRadius: 18, offset: Offset(0, 6))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(g.name, style: t(14.5, weight: FontWeight.w900)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: (isVariant && g.required) ? const Color(0x1AFF6B00) : const Color(0x11000000),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text(
              tr(isVariant ? (g.required ? 'إلزامي' : 'اختياري') : 'اختياري'),
              style: t(10.5, weight: FontWeight.w800,
                  color: (isVariant && g.required) ? AppColors.orange : AppColors.muted),
            ),
          ),
          const Spacer(),
          if (isVariant && g.required && _variant[gi] == null)
            Text(tr('اختار واحد'), style: t(10.5, weight: FontWeight.w700, color: AppColors.orange)),
        ]),
        const SizedBox(height: 10),
        for (final v in g.values) _optionRow(gi, g, v, isVariant),
      ]),
    );
  }

  Widget _optionRow(int gi, dynamic g, dynamic v, bool isVariant) {
    final selected = isVariant ? _variant[gi] == v.id : (_addons[gi]?.contains(v.id) ?? false);
    final delta = (v.delta as double);
    // الحجم: السعر النهائي = أساس الصنف + فرق الحجم (من غير أي علامة زائد).
    final sizePrice = (widget.item.price + delta).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        key: Key('opt_v2_value_${v.id}'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          if (isVariant) {
            _variant[gi] = v.id;
          } else {
            final s = _addons.putIfAbsent(gi, () => <int>{});
            selected ? s.remove(v.id) : s.add(v.id);
          }
        }),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? const Color(0x0FFF6B00) : AppColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? AppColors.orange : const Color(0xFFD7DEE9), width: selected ? 1.6 : 1),
          ),
          child: Row(children: [
            Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: isVariant ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: isVariant ? null : BorderRadius.circular(7),
                color: selected ? AppColors.orange : Colors.transparent,
                border: Border.all(color: selected ? AppColors.orange : const Color(0xFFC3CCDA), width: 1.6),
              ),
              child: selected ? const Icon(Icons.check, size: 15, color: Colors.white) : null,
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(v.name, style: t(14, weight: selected ? FontWeight.w900 : FontWeight.w700))),
            if (isVariant)
              // سعر الحجم نفسه — رقم صريح، مش فرق.
              Text(
                _money(sizePrice),
                style: t(14, weight: FontWeight.w900, color: selected ? AppColors.orange : AppColors.navy),
              )
            else if (delta != 0)
              // الإضافة: صياغة «بتزوّد» عشان متتقريش كسعر منتج.
              Row(children: [
                Text(tr('تزوّد'), style: t(10.5, color: AppColors.muted)),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: selected ? const Color(0x1AFF6B00) : const Color(0x0F000000),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(_money(delta.round()),
                      style: t(11.5, weight: FontWeight.w800, color: selected ? AppColors.orange : AppColors.muted)),
                ),
              ]),
          ]),
        ),
      ),
    );
  }

  Widget _footer(int total) {
    final missing = _missingGroup;
    final addons = _addonsTotal;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        // تفصيل من غير علامة زائد: الأساس، الإضافات (لو فيه)، ثم الإجمالي
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Text(trArgs('الأساس {0}', [_money(widget.item.price)]), style: t(11.5, color: AppColors.muted)),
            if (addons != 0) ...[
              Text('  ·  ', style: t(11.5, color: AppColors.muted)),
              Text(trArgs('الإضافات {0}', [_money(addons)]), style: t(11.5, weight: FontWeight.w700, color: AppColors.muted)),
            ],
            const Spacer(),
            Text('${tr('الإجمالي')} ', style: t(11.5, color: AppColors.muted)),
            Text(_money(total), style: t(13, weight: FontWeight.w900)),
          ]),
        ),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            key: const Key('item_options_add'),
            onPressed: _valid ? _submit : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.orange,
              disabledBackgroundColor: const Color(0x1FFF6B00),
              disabledForegroundColor: AppColors.orange,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: Text(
              _valid ? trArgs('أضف للسلة · {0}', [_money(total)]) : (missing == null ? 'أضف للسلة' : trArgs('اختار {0} الأول', [missing])),
              style: t(15, weight: FontWeight.w900),
            ),
          ),
        ),
      ]),
    );
  }
}
