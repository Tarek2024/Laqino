import 'package:flutter/material.dart';
import '../data.dart';
import '../live.dart';
import '../theme.dart';

/// Screen 5 — Pharmacy & care, rebuilt per the owner's reference:
/// big title, search with orange filter, orange Rx banner, WhatsApp
/// support card, available-doctors section with drawn avatars +
/// status badges, nearby pharmacies, then the Rx offers.
/// v1: doctor cards are DISPLAY ONLY (name, spec, rating, fee, status) —
/// no booking buttons, no booking navigation on tap.
class PharmacyTab extends StatefulWidget {
  const PharmacyTab({super.key});

  @override
  State<PharmacyTab> createState() => _PharmacyTabState();
}

class _PharmacyTabState extends State<PharmacyTab> {
  @override
  void initState() {
    super.initState();
    if (live.active) {
      live.loadPharmacy().then((_) {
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
                            Expanded(child: Text(o.pharmacy, style: titleSm)),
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
              Text('الصيدلية والرعاية',
                  style: t(22,
                      weight: FontWeight.w800, color: AppColors.navy)),
              const SizedBox(height: 4),
              Text('دواءك يوصلك لحد البيت — وصيدليات بترد بعروض',
                  style:
                      t(13, weight: FontWeight.w600, color: AppColors.muted)),
              const SizedBox(height: 14),
              // Drug search is NOT connected yet (demo in both modes):
              // in live mode it carries a visible "ديمو" badge and an
              // honest tap message instead of pretending to search.
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: live.active
                      ? () => showAppSnack(context,
                          'البحث عن دواء لسه مش متوصل — هيتوصل في الدفعة الجاية',
                          icon: Icons.search_outlined)
                      : null,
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
                          child: Text('ابحث عن دواء أو صيدلية...',
                              style: t(13, color: AppColors.muted)),
                        ),
                        if (live.active)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.amber.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text('ديمو',
                                style: t(11,
                                    weight: FontWeight.w800,
                                    color: const Color(0xFFB45309))),
                          ),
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
                Text('ابعت الروشتة',
                    style:
                        t(18, weight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 4),
                Text('صوّر الروشتة وهنجهز لك الدواء ونوصله لباب البيت',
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
                              const Icon(Icons.star_outlined,
                                  size: 13, color: AppColors.amber),
                              Text(' ${d.rating}',
                                  style:
                                      t(12, weight: FontWeight.w800)),
                              const SizedBox(width: 10),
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
        // Nearby pharmacies (demo data: hidden in live mode).
        if (!live.active) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'صيدليات قريبة'),
        ),
        const SizedBox(height: 12),
        ...pharmacyOffers.map((p) => Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              child: AppCard(
                onTap: () => showAppSnack(context, 'تم اختيار ${p.name}',
                    icon: Icons.local_pharmacy_outlined),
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
                          Text('${p.area} • ${p.distance}', style: caption),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Icon(Icons.star_outlined,
                                  size: 13, color: AppColors.amber),
                              Text(' ${p.rating}',
                                  style:
                                      t(12, weight: FontWeight.w800)),
                              const SizedBox(width: 10),
                              Icon(Icons.circle,
                                  size: 8,
                                  color: p.open
                                      ? AppColors.green
                                      : AppColors.muted),
                              const SizedBox(width: 4),
                              Text(p.open ? 'مفتوح الآن' : 'مغلق',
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
        ], // end demo nearby pharmacies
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
                            Row(
                              children: [
                                Expanded(
                                    child: Text(p.name, style: titleSm)),
                                Row(
                                  children: [
                                    const Icon(Icons.star_outlined,
                                        size: 14, color: AppColors.amber),
                                    Text(' ${p.rating}',
                                        style: t(12,
                                            weight: FontWeight.w800)),
                                  ],
                                ),
                              ],
                            ),
                            Text('${p.area} • ${p.time}', style: caption),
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
