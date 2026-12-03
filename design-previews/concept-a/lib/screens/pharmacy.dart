import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import 'directory_live.dart';
import 'service_requests_live.dart';
import 'inquiries_live.dart';
import '../theme.dart';
import 'drug_search.dart';
import 'pharmacy_storefront.dart';

// a18 — heroC copy: the second hero line and the Rx-upload card line live
// in single consts so either can change in one line.
const String _heroSpeedLine =
    'أسرع صيدلية عندها الدوا هي اللي بترد — في ثواني، من غير ما تلف على صيدليات.';
const String _uploadCardLine = 'صوّرها مرة واحدة — والردود توصلك';

/// Screen 5 — Pharmacy & care, rebuilt per the owner's reference:
/// big title, search with orange filter, orange Rx banner, WhatsApp
/// support card, available-doctors section with drawn avatars +
/// status badges, pharmacies in your area, products catalog, labs,
/// then the Rx offers.
/// v1: doctor cards are DISPLAY ONLY (name, spec, fee, status) —
/// no booking buttons, no booking navigation on tap.
/// a6: no ratings or distances anywhere on this screen — the server
/// does not return them (pharmacy lines use the region or
/// «صيدلية معتمدة»); the doctor rating star was removed too.
class PharmacyTab extends StatefulWidget {
  final CartModel cart;
  const PharmacyTab({super.key, required this.cart});

  @override
  State<PharmacyTab> createState() => _PharmacyTabState();
}

class _PharmacyTabState extends State<PharmacyTab> {
  // a6: selected products-catalog section chip.
  String _productSection = 'الكل';

  List<PharmacyProduct> get _filteredProducts => _productSection == 'الكل'
      ? pharmacyProducts
      : pharmacyProducts
          .where((p) => p.section == _productSection)
          .toList(growable: false);

  /// Look a pharmacy up by name for the storefront (region + status
  /// come from the approved list; unknown names keep what we have).
  Pharmacy _pharmacyOf(String name, {String region = '', bool open = true}) =>
      approvedPharmacies.firstWhere(
        (a) => a.name == name,
        orElse: () => Pharmacy(name, region, open: open),
      );

  void _openStorefront(Pharmacy ph) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            PharmacyStorefrontPage(pharmacy: ph, cart: widget.cart)));
  }

  @override
  void initState() {
    super.initState();
    if (live.active) {
      live.loadPharmacy().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
      live.loadNearbyPharmacies().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  Future<void> _refresh() async {
    if (live.active) {
      try {
        await live.loadPharmacy();
      } catch (_) {}
    } else {
      await Future.delayed(const Duration(milliseconds: 600));
    }
    if (!mounted) return;
    setState(() {});
  }

  static const _stageLabels = {
    'review': 'بانتظار مراجعة الإدارة',
    'at_pharmacies': 'عند الصيدليات',
    'quoted': 'وصلت ردود',
    'completed': 'اكتملت',
    'closed': 'مغلقة',
  };

  static const _statusLabels = {
    'available': 'متوفر',
    'unavailable': 'غير متوفر',
    'needs_confirmation': 'محتاج تأكيد',
  };

  /// Live prescriptions + their approved offers, one block per prescription.
  List<Widget> _liveRxBlocks() {
    if (live.prescriptions.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
          child: AppCard(
            child: Row(
              children: [
                const Icon(Icons.receipt_long_outlined,
                    color: AppColors.muted, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                      'مفيش روشتات لسه — ارفع روشتتك من موقع لقينو وهتظهر عروض الصيدليات هنا',
                      style: caption),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      for (final rx in live.prescriptions) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.navy,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text('روشتة #${rx.id}',
                    style: t(12,
                        weight: FontWeight.w800, color: Colors.white)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(_stageLabels[rx.stage] ?? rx.stage,
                    style: t(12,
                        weight: FontWeight.w800, color: AppColors.navy)),
              ),
            ],
          ),
        ),
        if (rx.note.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
            child: Text(rx.note, style: caption),
          ),
        _RxReservations(rxId: rx.id),
        if (rx.offers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            child: AppCard(
              child: Text('لسه مفيش ردود معتمدة على الروشتة دي',
                  style: caption),
            ),
          ),
        for (final o in rx.offers)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            child: AppCard(
              child: Row(
                children: [
                  const IconTile(
                      icon: Icons.local_pharmacy_outlined,
                      from: Color(0xFF0EA5E9),
                      to: Color(0xFF0369A1),
                      size: 56),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: () => _openStorefront(
                                      _pharmacyOf(o.pharmacy)),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Row(
                                    children: [
                                      Text(o.pharmacy, style: titleSm),
                                      const SizedBox(width: 2),
                                      const Icon(
                                          Icons.chevron_right_outlined,
                                          size: 16,
                                          color: AppColors.orange),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: o.status == 'available'
                                    ? AppColors.greenSoft
                                    : AppColors.line,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                  _statusLabels[o.status] ?? o.status,
                                  style: t(11,
                                      weight: FontWeight.w800,
                                      color: o.status == 'available'
                                          ? AppColors.green
                                          : AppColors.muted)),
                            ),
                          ],
                        ),
                        if (o.note.isNotEmpty) Text(o.note, style: caption),
                        const SizedBox(height: 4),
                        if (o.price != null)
                          Row(
                            children: [
                              priceText(o.price!.round(),
                                  size: 15, color: AppColors.orange),
                              const SizedBox(width: 6),
                              Text('سعر الدواء', style: caption),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 38,
                    child: FilledButton(
                      onPressed: o.status == 'available'
                          ? () => showAppSnack(context,
                              'طلب التوصيل من الصيدلية هيتوصل في الدفعة الجاية',
                              icon: Icons.local_shipping_outlined)
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.orange,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text('اختر العرض',
                          style: t(12,
                              weight: FontWeight.w800, color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.orange,
      onRefresh: _refresh,
      child: ListView(
      padding: EdgeInsets.zero,
      children: [
        // Light header (per the owner's 4th reference): navy title on the
        // light background + white search field with a light border.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 52, 16, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('دواك موجود؟ اسأل كل صيدليات منطقتك مرة واحدة',
                  style: t(22,
                      weight: FontWeight.w800, color: AppColors.navy)),
              const SizedBox(height: 4),
              Text(_heroSpeedLine,
                  style:
                      t(13, weight: FontWeight.w600, color: AppColors.muted)),
              const SizedBox(height: 14),
              // Drug search: a6 opens the availability results page
              // in demo mode; in live mode it keeps the honest "not
              // connected yet" snackbar + تجريبي badge from a5.
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () {
                    if (live.active) {
                      showAppSnack(context,
                          'البحث عن دواء لسه مش متوصل — هيتوصل في الدفعة الجاية',
                          icon: Icons.search_outlined);
                    } else {
                      Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const DrugSearchPage()));
                    }
                  },
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    height: 46,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        const Icon(Icons.search_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text('دوّر على دواك',
                              style: t(13, color: AppColors.muted)),
                        ),
                        if (live.active) const DemoBadge(),
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => showAppSnack(
                                context, 'فلاتر البحث — قريبًا',
                                icon: Icons.tune_outlined),
                            borderRadius: BorderRadius.circular(10),
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Icon(Icons.tune_outlined,
                                  color: AppColors.orange, size: 22),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Orange Rx banner.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(
                colors: [AppColors.orange, AppColors.orangeDark],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ارفع روشتتك',
                    style:
                        t(18, weight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                Text(_uploadCardLine,
                    style:
                        t(13, weight: FontWeight.w600, color: Colors.white)),
                const SizedBox(height: 14),
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: () => showAppSnack(
                        context,
                        live.active
                            ? 'رفع الروشتة بالكاميرا لسه مش متوصل — ارفعها من موقع لقينو وهتظهر عروضها هنا'
                            : 'تم اختيار الروشتة',
                        icon: Icons.check_circle_outlined),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.orange,
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.camera_alt_outlined, size: 20),
                        const SizedBox(width: 8),
                        Text('ارفع صورة',
                            style: t(14,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        // WhatsApp support card.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            onTap: () => showAppSnack(context, 'بيتم تحويلك لدعم واتساب...',
                icon: Icons.chat_outlined),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppColors.greenSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.chat_outlined,
                      color: AppColors.green, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('دعم واتساب', style: titleSm),
                      const SizedBox(height: 2),
                      Text('اسأل الصيدلي عن أي دواء - رد سريع',
                          style: caption),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_outlined,
                    color: AppColors.muted, size: 22),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        if (live.active)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(children: [
              for (final e in const [
                ('دكاترة', Icons.medical_services_outlined, DirectoryKind.doctors),
                ('معامل', Icons.science_outlined, DirectoryKind.labs),
                ('خدمات', Icons.handyman_outlined, DirectoryKind.services),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: AppCard(
                      key: Key('dir_${e.$3.name}'),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => DirectoryLivePage(kind: e.$3))),
                      child: Column(children: [
                        Icon(e.$2, color: AppColors.orange),
                        const SizedBox(height: 6),
                        Text(e.$1, style: t(13, weight: FontWeight.w800)),
                      ]),
                    ),
                  ),
                ),
            ]),
          ),
        if (live.active)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(children: [
              Expanded(child: TonalButton(key: const Key('open_svc_requests'), label: 'طلبات الخدمات', icon: Icons.assignment_outlined, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ServiceRequestsPage())))),
              const SizedBox(width: 8),
              Expanded(child: TonalButton(key: const Key('open_inquiries'), label: 'اسأل عن دوا', icon: Icons.medication_outlined, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MedicineInquiriesPage())))),
              const SizedBox(width: 8),
              Expanded(child: TonalButton(key: const Key('open_svc_jobs'), label: 'شغل الخدمات', icon: Icons.work_outline, onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ServiceJobsPage())))),
            ]),
          ),
        // Doctors section (demo data: hidden in live mode; no booking in v1).
        if (!live.active) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(
            title: 'دكاترة متاحين دلوقتي',
            action: 'كل الدكاترة',
            onAction: () => showAppSnack(context, 'كل الدكاترة — قريبًا',
                icon: Icons.medical_services_outlined),
          ),
        ),
        const SizedBox(height: 12),
        ...doctors.map((d) => Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: AppCard(
                // Display only in v1 — no booking action on tap.
                child: Row(
                  children: [
                    // Drawn avatar (DiceBear) or warm initial fallback.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: SizedBox(
                        width: 56,
                        height: 56,
                        child: d.avatar != null
                            ? Image.asset(d.avatar!, fit: BoxFit.cover)
                            : Container(
                                color: AppColors.cream,
                                child: Center(
                                  child: Text(
                                      d.name
                                          .replaceFirst('د. ', '')
                                          .characters
                                          .first,
                                      style: t(20,
                                          weight: FontWeight.w900,
                                          color: AppColors.orange)),
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                  child: Text(d.name, style: titleSm)),
                              _statusBadge(d.available),
                            ],
                          ),
                          Text(d.spec, style: caption),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text('الكشف ${d.fee} ج.م',
                                  style: t(12,
                                      weight: FontWeight.w700,
                                      color: AppColors.orange)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            )),
        ], // end demo doctors
        const SizedBox(height: 20),
        // Labs (a6, display only, demo data — hidden in live mode
        // like the doctors section, with the same تجريبي badge).
        if (!live.active) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('المعامل', style: titleMd),
                const Spacer(),
                const DemoBadge(),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ...labs.map((l) => Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                child: AppCard(
                  // Display only in v1 — no booking action on tap.
                  child: Row(
                    children: [
                      const IconTile(
                          icon: Icons.science_outlined,
                          from: AppColors.navy,
                          to: AppColors.navy2,
                          size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.name, style: titleSm),
                            Text('${l.tests} • ${l.region}', style: caption),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                if (l.homeSampling)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: AppColors.greenSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text('سحب منزلي',
                                        style: t(11,
                                            weight: FontWeight.w800,
                                            color: AppColors.green)),
                                  ),
                                if (l.homeSampling) const SizedBox(width: 8),
                                Text('يبدأ من ${l.fromPrice} ج',
                                    style: t(12,
                                        weight: FontWeight.w700,
                                        color: AppColors.orange)),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              )),
        ], // end demo labs
        const SizedBox(height: 20),
        // Pharmacies in your area (a6 discovery — replaces the old
        // "nearby" list: name + region + open/closed + «صيدلية
        // معتمدة» only, NO distance, NO stars; tap opens the
        // storefront. Demo data: hidden in live mode).
        if (!live.active) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'صيدليات في منطقتك'),
        ),
        const SizedBox(height: 12),
        ...approvedPharmacies.map((p) => Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: AppCard(
                onTap: () => _openStorefront(p),
                child: Row(
                  children: [
                    const IconTile(
                        icon: Icons.local_pharmacy_outlined,
                        from: Color(0xFF0EA5E9),
                        to: Color(0xFF0369A1),
                        size: 56),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(p.name, style: titleSm),
                          Text('${p.region} • صيدلية معتمدة',
                              style: caption),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Icon(Icons.circle,
                                  size: 8,
                                  color: p.open
                                      ? AppColors.green
                                      : AppColors.muted),
                              const SizedBox(width: 4),
                              Text(p.open ? 'مفتوح • رد سريع' : 'مغلق',
                                  style: t(12,
                                      weight: FontWeight.w700,
                                      color: p.open
                                          ? AppColors.green
                                          : AppColors.muted)),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right_outlined,
                        color: AppColors.muted, size: 22),
                  ],
                ),
              ),
            )),
        ], // end demo pharmacies in your area
        const SizedBox(height: 20),
        // a15 — connected mode: real approved pharmacies from
        // GET /api/medical/pharmacies, nearest first (GPS fix from
        // first open / OS last-known). Registered + approved only.
        // Storefront tap is NOT wired in live mode yet — the list is
        // display-only for now.
        if (live.active) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(title: 'صيدليات في منطقتك'),
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: live,
            builder: (_, __) {
              if (live.nearbyLoading && live.nearbyPharmacies.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (live.nearbyPharmacies.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: AppCard(
                    child: Text('مفيش صيدليات معتمدة في منطقتك لسه',
                        style: caption, textAlign: TextAlign.center),
                  ),
                );
              }
              return Column(
                children: [
                  for (final ph in live.nearbyPharmacies)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 5),
                      child: AppCard(
                        child: Row(
                          children: [
                            const IconTile(
                                icon: Icons.local_pharmacy_outlined,
                                from: Color(0xFF0EA5E9),
                                to: Color(0xFF0369A1),
                                size: 56),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text('${ph['name_ar'] ?? ''}',
                                      style: titleSm),
                                  Text(
                                      '${ph['region_name'] ?? ''} • صيدلية معتمدة',
                                      style: caption),
                                  const SizedBox(height: 4),
                                  Row(
                                    children: [
                                      Icon(Icons.circle,
                                          size: 8,
                                          color: ph['is_open'] == true
                                              ? AppColors.green
                                              : AppColors.muted),
                                      const SizedBox(width: 4),
                                      Text(
                                          ph['is_open'] == true
                                              ? 'مفتوح الآن'
                                              : 'مغلق',
                                          style: t(12,
                                              weight: FontWeight.w700,
                                              color:
                                                  ph['is_open'] == true
                                                      ? AppColors.green
                                                      : AppColors.muted)),
                                      if (ph['distance_km'] != null) ...[
                                        const SizedBox(width: 8),
                                        Text('• ${ph['distance_km']} كم',
                                            style: caption),
                                      ],
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ], // end live nearby pharmacies
        const SizedBox(height: 20),
        // Products catalog (a6, demo data until the server exposes
        // products — hidden in live mode like the doctors section).
        if (!live.active) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('المنتجات', style: titleMd),
                const Spacer(),
                const DemoBadge(),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: pharmacyProductSections.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final s = pharmacyProductSections[i];
                final selected = _productSection == s;
                return ChoiceChip(
                  label: Text(s,
                      style: t(13,
                          weight: FontWeight.w700,
                          color:
                              selected ? Colors.white : AppColors.ink)),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: AppColors.navy,
                  backgroundColor: Colors.white,
                  side: BorderSide(
                      color: selected ? AppColors.navy : AppColors.line,
                      width: 1.5),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  onSelected: (_) => setState(() => _productSection = s),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                childAspectRatio: 0.85,
              ),
              itemCount: _filteredProducts.length,
              itemBuilder: (_, i) {
                final p = _filteredProducts[i];
                return AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Clean icon tile (no food/market photos for
                      // medicines): cream tile, navy pill icon.
                      Container(
                        height: 84,
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: AppColors.cream,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(p.icon,
                            size: 40, color: AppColors.navy),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Text(p.name,
                            style: t(13, weight: FontWeight.w800),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(height: 4),
                      priceText(p.price, size: 15, color: AppColors.orange),
                      const SizedBox(height: 2),
                      // Pharmacy name opens its storefront (a6).
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () =>
                              _openStorefront(_pharmacyOf(p.pharmacy)),
                          borderRadius: BorderRadius.circular(6),
                          child: Row(
                            children: [
                              Text(p.pharmacy,
                                  style: t(12,
                                      weight: FontWeight.w700,
                                      color: AppColors.navy)),
                              const Icon(Icons.chevron_right_outlined,
                                  size: 16, color: AppColors.orange),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ], // end demo products
        const SizedBox(height: 20),
        // Rx offers (kept from the previous design: pharmacies reply
        // to the uploaded prescription with named prices).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'عروض الصيدليات على روشتتك'),
        ),
        const SizedBox(height: 12),
        if (live.active) ..._liveRxBlocks(),
        if (!live.active)
          ...pharmacyOffers.map((p) => Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                child: AppCard(
                  child: Row(
                    children: [
                      const IconTile(
                          icon: Icons.local_pharmacy_outlined,
                          from: Color(0xFF0EA5E9),
                          to: Color(0xFF0369A1),
                          size: 56),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Pharmacy name opens its storefront (a6);
                            // no stars — the server does not return ratings.
                            Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _openStorefront(
                                    _pharmacyOf(p.name,
                                        region: p.area, open: p.open)),
                                borderRadius: BorderRadius.circular(6),
                                child: Row(
                                  children: [
                                    Text(p.name, style: titleSm),
                                    const SizedBox(width: 2),
                                    const Icon(Icons.chevron_right_outlined,
                                        size: 18,
                                        color: AppColors.orange),
                                  ],
                                ),
                              ),
                            ),
                            Text(p.area, style: caption),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                priceText(p.price,
                                    size: 15, color: AppColors.orange),
                                const SizedBox(width: 6),
                                Text('شامل التوصيل', style: caption),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        height: 38,
                        child: FilledButton(
                          onPressed: () => showAppSnack(
                              context, 'تم اختيار عرض ${p.name}',
                              icon: Icons.check_circle_outlined),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            foregroundColor: Colors.white,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('اختر العرض',
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
              )),
        const SizedBox(height: 110),
      ],
    ),
    );
  }

  /// Status badge: "متاح" light green, "مشغول" grey.
  static Widget _statusBadge(bool available) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: available ? AppColors.greenSoft : AppColors.line,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(available ? 'متاح' : 'مشغول',
          style: t(11,
              weight: FontWeight.w800,
              color: available ? AppColors.green : AppColors.muted)),
    );
  }
}


/// Shows pharmacies that reserved the medicine for the customer on this
/// prescription (GET /api/medical/prescriptions/<id>/reservations).
class _RxReservations extends StatelessWidget {
  final int rxId;
  const _RxReservations({required this.rxId});
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map>(
      future: live.client.prescriptionReservation(rxId),
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
            child: Text('تعذّر تحميل حجوزات الروشتة', key: Key('rx_reserved_err_$rxId'), style: t(12, color: AppColors.muted)),
          );
        }
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final items = ((snap.data?['items'] as List?) ?? const [])
            .cast<Map>()
            .where((r) => r['expires_at'] is! num || (r['expires_at'] as num) > now) // الحجز المنتهي ميتعرضش
            .toList();
        if (items.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
          child: AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final r in items)
                  Text('الصنف محجوز لك في ${r['pharmacy']}',
                      key: Key('rx_reserved_$rxId'),
                      style: t(13, weight: FontWeight.w800, color: AppColors.green)),
              ],
            ),
          ),
        );
      },
    );
  }
}
