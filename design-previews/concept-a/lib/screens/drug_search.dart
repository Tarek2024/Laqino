import 'dart:async';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../ui.dart';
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
    _deb?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _setQuery(String v) {
    setState(() => _q.text = v);
    _onChanged();
  }

  // الوضع المتصل: بحث حقيقي على السيرفر (GET /api/medical/search) زي main.
  Timer? _deb;
  List? _found;
  bool _searching = false;
  String? _searchErr;
  String _searchedQ = '';
  bool _inqBusy = false, _inqSent = false;

  void _onChanged() {
    setState(() {});
    if (!live.active) return;
    _deb?.cancel();
    final q = _q.text.trim();
    if (q.length < 2) {
      setState(() { _found = null; _searchErr = null; _searching = false; _inqSent = false; });
      return;
    }
    _deb = Timer(const Duration(milliseconds: 450), () => _search(q));
  }

  Future<void> _search(String q) async {
    setState(() { _searching = true; _searchErr = null; _inqSent = false; });
    try {
      final r = await live.client.medicalSearch(q, regionId: live.currentRegion?.id ?? live.userRegionId);
      if (!mounted || _q.text.trim() != q) return;
      setState(() { _found = r; _searchedQ = q; _searching = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _found = null;
        _searchErr = e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';
      });
    }
  }

  Future<void> _askPharmacies(String q) async {
    final rid = live.currentRegion?.id ?? live.userRegionId;
    if (rid == null) { showAppSnack(context, 'اختار منطقتك الأول'); return; }
    setState(() => _inqBusy = true);
    try {
      await live.client.createMedicineInquiry(q, rid);
      if (mounted) setState(() => _inqSent = true);
    } catch (e) {
      if (mounted) showAppSnack(context, e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر');
    }
    if (mounted) setState(() => _inqBusy = false);
  }

  String _ago(dynamic ts) {
    final t = (ts is num) ? ts.toInt() : int.tryParse('$ts') ?? 0;
    if (t == 0) return '';
    final m = ((DateTime.now().millisecondsSinceEpoch ~/ 1000) - t) ~/ 60;
    if (m < 1) return 'دلوقتي';
    if (m < 60) return trArgs('من {0} دقيقة', [m]);
    if (m < 1440) return trArgs('من {0} ساعة', [m ~/ 60]);
    return trArgs('من {0} يوم', [m ~/ 1440]);
  }

  List<Widget> _liveBody(String query) {
    if (query.length < 2) {
      return [AppCard(child: Text('اكتب حرفين على الأقل من اسم الدوا', style: caption))];
    }
    if (_searching && _found == null) {
      return [const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: AppColors.orange)))];
    }
    if (_searchErr != null) {
      return [
        AppCard(child: Column(children: [
          Icon(Icons.cloud_off_outlined, size: 40, color: AppColors.muted),
          const SizedBox(height: 8),
          Text(_searchErr!, style: titleSm, textAlign: TextAlign.center),
        ])),
        const SizedBox(height: 12),
        TonalButton(label: 'إعادة المحاولة', icon: Icons.refresh, onTap: () => _search(query)),
      ];
    }
    final r = _found;
    if (r == null) return [];
    if (r.isEmpty) {
      return [
        AppCard(child: Column(children: [
          Icon(Icons.search_off_outlined, size: 44, color: AppColors.muted),
          const SizedBox(height: 8),
          Text(trArgs('لا يوجد تأكيد حديث لتوافر «{0}»', [_searchedQ]), style: titleSm, textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text('ده لا يعني إنه مش متوفر. تقدر تبعت استعلام للصيدليات المشاركة.', style: caption, textAlign: TextAlign.center),
        ])),
        const SizedBox(height: 12),
        if (live.userPhone == null)
          Text('سجّل الدخول لإرسال استعلام.', style: caption)
        else if (_inqSent)
          AppCard(child: Text('اتبعت الاستعلام للصيدليات. هتشوف الردود في «استعلاماتي».', style: bodyBold))
        else
          TonalButton(
            label: _inqBusy ? 'بنبعت...' : 'ابعت استعلام للصيدليات المشاركة',
            icon: Icons.send_outlined,
            onTap: _inqBusy ? () {} : () => _askPharmacies(_searchedQ),
          ),
      ];
    }
    return [
      Text(trArgs('{0} نتيجة', [r.length]), style: t(13, weight: FontWeight.w800, color: AppColors.heading)),
      const SizedBox(height: 12),
      for (final x in r) ...[
        AppCard(
          child: Row(children: [
            const IconTile(icon: Icons.medication_outlined, from: Color(0xFF0EA5E9), to: Color(0xFF0369A1), size: 48, iconSize: 24),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${x['medicine_name'] ?? ''}', style: titleMd),
              Text('${x['pharmacy'] ?? ''}', style: bodyBold),
              if ('${x['address'] ?? ''}'.isNotEmpty) Text('${x['address']}', style: caption),
              Text(trArgs('آخر تأكيد من الصيدلية: {0}', [_ago(x['confirmed_at'])]), style: caption),
            ])),
            priceText((x['price'] as num?) ?? 0, size: 15, color: AppColors.orange),
          ]),
        ),
        const SizedBox(height: 10),
      ],
      Text('لاقينو لا تقدّم نصائح طبية ولا تقترح بدائل أو جرعات. اسأل الصيدلي أو الطبيب.', style: caption),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final query = _q.text.trim();
    final results = live.active ? const <DrugAvailability>[] : searchDrugAvailability(query);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'اسأل عن دواء',
            subtitle: 'ابحث عن دواء وشوف الصيدليات اللي متوفر فيها',
            action: live.active ? null : const DemoBadge(),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: TextField(
                    controller: _q,
                    autofocus: true,
                    style: t(15, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: tr('اسم الدوا وبس'),
                      hintStyle: t(13, color: AppColors.muted),
                      prefixIcon: const Icon(Icons.search_outlined,
                          color: AppColors.orange),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              icon: Icon(Icons.clear_outlined,
                                  color: AppColors.muted, size: 20),
                              onPressed: () => _setQuery(''),
                            ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onChanged: (_) => _onChanged(),
                  ),
                ),
                const SizedBox(height: 16),
                if (query.isEmpty) ...[
                  if (!live.active) ...[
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
                              backgroundColor: AppColors.card,
                              side: BorderSide(color: AppColors.line),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12)),
                              onSelected: (_) => _setQuery(d.drug),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  ],
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.info_outlined,
                            color: AppColors.orange, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              live.active ? 'اكتب اسم الدوا ونعرضلك الصيدليات اللي أكدت توافره حديثًا' : 'النتائج من قائمة تجريبية لحد ما يتوصل البحث الحقيقي',
                              style: caption),
                        ),
                      ],
                    ),
                  ),
                ] else if (live.active) ...[
                  ..._liveBody(query),
                ] else if (results.isEmpty) ...[
                  AppCard(
                    child: Column(
                      children: [
                        Icon(Icons.search_off_outlined,
                            size: 44, color: AppColors.muted),
                        const SizedBox(height: 8),
                        Text(trArgs('مفيش نتيجة مطابقة لـ «{0}»', [query]),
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
                      Text(trArgs('{0} نتيجة', [results.length]),
                          style: t(13,
                              weight: FontWeight.w800, color: AppColors.heading)),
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
