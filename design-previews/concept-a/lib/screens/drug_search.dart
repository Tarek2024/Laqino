import '../live.dart';
import 'package:flutter/material.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';

/// Screen a6-3 — «اسأل عن دواء»: real availability search UI.
/// The results list is the complete UI the server binding will mount
/// on: `searchDrugAvailability` in data.dart is the single swap point
/// (replace the demo index with the availability endpoint). Demo data
/// is clearly marked تجريبي. The WhatsApp «اسأل الصيدلي» line stays a
/// separate support action — it does not replace the search.
class DrugSearchPage extends StatefulWidget {
  final String initialQuery;
  const DrugSearchPage({super.key, this.initialQuery = ''});

  @override
  State<DrugSearchPage> createState() => _DrugSearchPageState();
}

class _DrugSearchPageState extends State<DrugSearchPage> {
  late final TextEditingController _q =
      TextEditingController(text: widget.initialQuery);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _setQuery(String v) => setState(() => _q.text = v);

  @override
  Widget build(BuildContext context) {
    final query = _q.text.trim();
    final results = searchDrugAvailability(query);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'اسأل عن دواء',
            subtitle: 'ابحث عن دواء وشوف الصيدليات اللي متوفر فيها',
            action: const DemoBadge(),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: TextField(
                    controller: _q,
                    autofocus: true,
                    style: t(15, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: 'اكتب اسم الدواء... مثال: بانادول',
                      hintStyle: t(13, color: AppColors.muted),
                      prefixIcon: const Icon(Icons.search_outlined,
                          color: AppColors.orange),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.clear_outlined,
                                  color: AppColors.muted, size: 20),
                              onPressed: () => _setQuery(''),
                            ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 16),
                if (query.isEmpty) ...[
                  const SectionHeader(title: 'أدوية شائعة'),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: drugAvailability
                        .map((d) => ChoiceChip(
                              label: Text(d.drug,
                                  style: t(13, weight: FontWeight.w700)),
                              selected: false,
                              showCheckmark: false,
                              backgroundColor: Colors.white,
                              side: const BorderSide(color: AppColors.line),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              onSelected: (_) => _setQuery(d.drug),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.info_outlined,
                            color: AppColors.orange, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              live.active ? 'النتائج حسب المتاح حاليًا' : 'النتائج من قائمة تجريبية لحد ما يتوصل البحث الحقيقي',
                              style: caption),
                        ),
                      ],
                    ),
                  ),
                ] else if (results.isEmpty) ...[
                  AppCard(
                    child: Column(
                      children: [
                        const Icon(Icons.search_off_outlined,
                            size: 44, color: AppColors.muted),
                        const SizedBox(height: 8),
                        Text('مفيش نتيجة مطابقة لـ «$query»',
                            style: titleSm, textAlign: TextAlign.center),
                        const SizedBox(height: 4),
                        Text('جرّب اسم تاني أو اسأل الصيدلي على واتساب',
                            style: caption, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TonalButton(
                    label: 'اسأل الصيدلي على واتساب',
                    icon: Icons.chat_outlined,
                    onTap: () => showAppSnack(
                        context, 'بيتم تحويلك لدعم واتساب...',
                        icon: Icons.chat_outlined),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Text('${results.length} نتيجة',
                          style: t(13,
                              weight: FontWeight.w800, color: AppColors.navy)),
                      const SizedBox(width: 8),
                      const DemoBadge(),
                    ],
                  ),
                  const SizedBox(height: 12),
                  for (final r in results) ...[
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const IconTile(
                                  icon: Icons.medication_outlined,
                                  from: Color(0xFF0EA5E9),
                                  to: Color(0xFF0369A1),
                                  size: 48,
                                  iconSize: 24),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(r.drug, style: titleMd),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: AppColors.greenSoft,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text('متوفر',
                                    style: t(11,
                                        weight: FontWeight.w800,
                                        color: AppColors.green)),
                              ),
                            ],
                          ),
                          const Divider(height: 20),
                          for (final s in r.stocks) ...[
                            Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(s.pharmacy, style: bodyBold),
                                      Text(s.region, style: caption),
                                    ],
                                  ),
                                ),
                                priceText(s.price,
                                    size: 15, color: AppColors.orange),
                              ],
                            ),
                            if (s != r.stocks.last)
                              const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TonalButton(
                    label: 'اسأل الصيدلي على واتساب',
                    icon: Icons.chat_outlined,
                    onTap: () => showAppSnack(
                        context, 'بيتم تحويلك لدعم واتساب...',
                        icon: Icons.chat_outlined),
                  ),
                ],
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
