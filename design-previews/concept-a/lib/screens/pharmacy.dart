import 'rx_customer.dart';
import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import 'directory_live.dart';
import 'service_requests_live.dart';
import 'inquiries_live.dart';
import 'medical_products_live.dart';
import '../theme.dart';
import 'pharmacy_storefront.dart';
import 'delivery_live.dart';
import 'navy_hero.dart';
import 'med_sections.dart';
import 'package:laqino_api/laqino_api.dart' as api;

// a18 — heroC copy: the second hero line and the Rx-upload card line live
// in single consts so either can change in one line.
const String _heroSpeedLine =
    'أسرع صيدلية عندها الدوا هي اللي بترد — في ثواني، من غير ما تلف على صيدليات.';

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

/// «اطلب دليفري» من رد صيدلية: لو فيه طلب توصيل متعمل قبل كده يفتح المتابعة على طول؛
/// غير كده يسأل عن عنوان التسليم، ينشئ الطلب من السيرفر (POST /medical/delivery)، ويفتح شاشة المتابعة الحية.
Future<void> _pharmacyDeliveryTap(BuildContext context,
    {required int sourceId, required int providerId, required String pharmacy, int? existingOrderId}) async {
  if (existingOrderId != null) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DeliveryLiveTrackingPage(orderId: existingOrderId)));
    return;
  }
  final ctl = TextEditingController();
  final addr = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('rx_delivery_dialog'),
      title: Text('التوصيل من $pharmacy'),
      content: TextField(
        key: const Key('rx_delivery_address'),
        controller: ctl,
        autofocus: true,
        maxLines: 2,
        decoration: const InputDecoration(
            hintText: 'عنوان التسليم بالتفصيل',
            helperText: 'لاقينو لا تحصّل ثمن الدواء، اتفق مع الصيدلية على طريقة الدفع.',
            helperMaxLines: 2),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('إلغاء')),
        FilledButton(
          key: const Key('rx_delivery_send'),
          onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),
          child: const Text('اطلب التوصيل'),
        ),
      ],
    ),
  );
  if (addr == null || addr.length < 3) {
    if (addr != null) showAppSnack(context, 'اكتب عنوان التسليم بالتفصيل', icon: Icons.info_outline);
    return;
  }
  try {
    final r = await live.client.createMedicalDelivery(
        sourceType: 'prescription', sourceId: sourceId, providerId: providerId, dropoffText: addr);
    if (!context.mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DeliveryLiveTrackingPage(orderId: r['id'] as int)));
  } on api.ApiError catch (e) {
    if (context.mounted) showAppSnack(context, e.message, icon: Icons.error_outline);
  }
}

/// Public entry for the prescription screens (delivery request from a pharmacy reply).
Future<void> rxDeliveryTap(BuildContext context,
        {required int sourceId, required int providerId, required String pharmacy, int? existingOrderId}) =>
    _pharmacyDeliveryTap(context, sourceId: sourceId, providerId: providerId, pharmacy: pharmacy, existingOrderId: existingOrderId);

class PharmacyTab extends StatefulWidget {
  final CartModel cart;
  final VoidCallback? onBell;
  final VoidCallback? onUnauthorized;
  const PharmacyTab({super.key, required this.cart, this.onBell, this.onUnauthorized});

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
  List<Widget> _liveRxBlocks({List<api.Prescription>? only}) {
    final rxs = only ?? live.prescriptions;
    if (rxs.isEmpty) {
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
                      'مفيش روشتات لسه — ارفع روشتتك من هنا وهتظهر عروض الصيدليات هنا',
                      style: caption),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    return [
      for (final rx in rxs) ...[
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
              TextButton(
                key: Key('rx_details_${rx.id}'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => Directionality(
                        textDirection: TextDirection.rtl, child: RxDetailScreen(id: rx.id)))),
                child: const Text('التفاصيل والبحث'),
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
                          ? () => _pharmacyDeliveryTap(context,
                              sourceId: rx.id,
                              providerId: o.providerId,
                              pharmacy: o.pharmacy,
                              existingOrderId: o.deliveryOrderId)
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

  int _rxFilter = 0; // 0 الكل، 1 فيها رد جديد، 2 انتهى البحث

  bool _rxFinished(api.Prescription r) =>
      r.stage == 'completed' || r.stage == 'closed';
  bool _rxHasReply(api.Prescription r) => r.offers.isNotEmpty && !_rxFinished(r);

  void _showRx(api.Prescription rx) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.bg,
        builder: (_) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .7,
          maxChildSize: .95,
          builder: (_, c) => ListView(
              controller: c, children: [..._liveRxBlocks(only: [rx]), const SizedBox(height: 24)]),
        ),
      );

  /// «ردود على روشتتك»: filter chips, the newest prescription as an open
  /// card, the rest as compact rows. Every number comes from the
  /// prescription offers the server returns.
  Widget _repliesSection() {
    final all = live.prescriptions;
    if (all.isEmpty) return Column(children: _liveRxBlocks());
    final list = all.where((r) => switch (_rxFilter) {
          1 => _rxHasReply(r),
          2 => _rxFinished(r),
          _ => true,
        }).toList();
    Widget chip(int i, String label) {
      final sel = _rxFilter == i;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: InkWell(
          key: Key('rx_filter_$i'),
          borderRadius: BorderRadius.circular(99),
          onTap: () => setState(() => _rxFilter = i),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: sel ? AppColors.navy2 : Colors.white,
              borderRadius: BorderRadius.circular(99),
              border: Border.all(color: sel ? AppColors.navy2 : AppColors.line),
            ),
            child: Text(label,
                style: t(12,
                    weight: FontWeight.w800,
                    color: sel ? Colors.white : AppColors.muted)),
          ),
        ),
      );
    }

    Widget tag(api.Prescription r) {
      final fin = _rxFinished(r);
      final rep = _rxHasReply(r);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: rep ? AppColors.greenSoft : const Color(0xFFF1F4F9),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(rep ? 'رد جديد' : (fin ? 'انتهى البحث' : 'بنستنى ردود'),
            style: t(9.5,
                weight: FontWeight.w800,
                color: rep ? AppColors.green : AppColors.muted)),
      );
    }

    api.RxOffer? best(api.Prescription r) {
      for (final o in r.offers) {
        if (o.status == 'available' && o.price != null) return o;
      }
      return r.offers.isEmpty ? null : r.offers.first;
    }

    int num(api.Prescription r) => all.length - all.indexOf(r);
    Widget openCard(api.Prescription r) {
      final o = best(r);
      return Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.orange, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                  color: AppColors.greenSoft, borderRadius: BorderRadius.circular(11)),
              child: const Icon(Icons.add_box_outlined, color: AppColors.green, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(o?.pharmacy ?? 'روشتة #${r.id}',
                  style: t(12.5, weight: FontWeight.w800)),
            ),
            tag(r),
          ]),
          const SizedBox(height: 6),
          Text('روشتة ${num(r)}', style: t(10.5, weight: FontWeight.w700, color: AppColors.muted)),
          if (o?.price != null) ...[
            const SizedBox(height: 10),
            Row(children: [
              Text('الإجمالي', style: t(9.5, color: AppColors.muted)),
              const SizedBox(width: 6),
              priceText(o!.price!.round(), size: 16, color: AppColors.orangeDark),
            ]),
          ],
          const SizedBox(height: 10),
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 40,
                child: FilledButton(
                  onPressed: (o != null && o.status == 'available')
                      ? () => _pharmacyDeliveryTap(context,
                          sourceId: r.id,
                          providerId: o.providerId,
                          pharmacy: o.pharmacy,
                          existingOrderId: o.deliveryOrderId)
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('اطلب المتاح', style: t(11.5, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SizedBox(
                height: 40,
                child: OutlinedButton(
                  key: Key('rx_view_${r.id}'),
                  onPressed: () => _showRx(r),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.line, width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('شوف الرد', style: t(11.5, weight: FontWeight.w800, color: AppColors.navy)),
                ),
              ),
            ),
          ]),
        ]),
      );
    }

    Widget row(api.Prescription r) {
      final o = best(r);
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showRx(r),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: const Color(0xFFEEF3FF), borderRadius: BorderRadius.circular(8)),
                child: Text('روشتة ${num(r)}',
                    style: t(10.5, weight: FontWeight.w800, color: AppColors.navy2)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(o?.pharmacy ?? 'بنستنى ردود',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t(10.5, weight: FontWeight.w800)),
              ),
              if (o?.price != null) ...[
                priceText(o!.price!.round(), size: 11, color: AppColors.orangeDark),
                const SizedBox(width: 8),
              ],
              tag(r),
              const SizedBox(width: 4),
              const Icon(Icons.chevron_left, size: 18, color: AppColors.muted),
            ]),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [chip(0, 'الكل'), chip(1, 'فيها رد جديد'), chip(2, 'انتهى البحث')]),
        ),
      ),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(child: Text('مفيش روشتات في الفلتر ده', style: caption)),
        )
      else ...[
        openCard(list.first),
        for (final r in list.skip(1)) row(r),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      color: AppColors.orange,
      onRefresh: _refresh,
      child: ListView(
      padding: EdgeInsets.zero,
      children: [
        // a19 — navy hero (greeting, bell, region pill, title, speed line).
        NavyHero(
          title: 'دواك موجود؟ اسأل كل صيدليات منطقتك مرة واحدة',
          subtitle: _heroSpeedLine,
          bottomPad: 38,
          onBell: widget.onBell,
          onUnauthorized: widget.onUnauthorized,
        ),
        MedTopSections(
          cart: widget.cart,
          onUploaded: () { if (mounted) setState(() {}); },
          middle: live.active
              ? Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: Row(children: [
                      Expanded(
                          child: Text('ردود على روشتتك',
                              style: t(16, weight: FontWeight.w800, color: AppColors.navy))),
                      TextButton.icon(
                          key: const Key('rx_upload_open'),
                          onPressed: () async {
                            final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                                builder: (_) => const Directionality(
                                    textDirection: TextDirection.rtl, child: RxUploadScreen())));
                            if (ok == true && mounted) setState(() {});
                          },
                          icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                          label: const Text('ارفع روشتة')),
                    ]),
                  ),
                  _repliesSection(),
                  const SizedBox(height: 12),
                ])
              : null,
        ),
        // Live services kept (nothing removed): same compact cards under
        // doctors / labs.
        if (live.active) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              Expanded(
                child: MedTopSections.smallCard(
                  key: const Key('dir_services'),
                  icon: Icons.handyman_outlined,
                  iconBg: AppColors.cream,
                  iconColor: AppColors.orange,
                  title: 'خدمات',
                  line: 'خدمات صحية ومنزلية',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const DirectoryLivePage(kind: DirectoryKind.services))),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MedTopSections.smallCard(
                  key: const Key('open_inquiries'),
                  icon: Icons.medication_outlined,
                  iconBg: AppColors.greenSoft,
                  iconColor: AppColors.green,
                  title: 'اسأل عن دوا',
                  line: 'استفساراتك للصيدليات',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const MedicineInquiriesPage())),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: MedTopSections.smallCard(
              key: const Key('open_med_products'),
              icon: Icons.shopping_bag_outlined,
              iconBg: AppColors.cream,
              iconColor: AppColors.orange,
              title: 'منتجات الصيدليات',
              line: 'ابحث في عروض المنتجات',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MedicalProductsPage())),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(children: [
              Expanded(
                child: MedTopSections.smallCard(
                  key: const Key('open_svc_requests'),
                  icon: Icons.assignment_outlined,
                  iconBg: const Color(0xFFEEF3FF),
                  iconColor: AppColors.navy2,
                  title: 'طلبات الخدمات',
                  line: 'طلباتك الحالية',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ServiceRequestsPage())),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: MedTopSections.smallCard(
                  key: const Key('open_svc_jobs'),
                  icon: Icons.work_outline,
                  iconBg: AppColors.cream,
                  iconColor: AppColors.orange,
                  title: 'شغل الخدمات',
                  line: 'للمقدّمين',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const ServiceJobsPage())),
                ),
              ),
            ]),
          ),
        ],
        // WhatsApp support row (unchanged widget).
        const SizedBox(height: 12),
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
                      Text('اسأل الصيدلي عن أي دواء', style: caption),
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
        if (!live.active) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'عروض الصيدليات على روشتتك'),
        ),
        if (!live.active) const SizedBox(height: 12),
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


