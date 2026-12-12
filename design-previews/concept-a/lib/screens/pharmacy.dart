import '../square_image.dart';
import '../rx_cart_flow.dart';
import 'rx_customer.dart';
import 'rx_router.dart';
import '../ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import '../theme.dart';
import 'pharmacy_live.dart';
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
    builder: (ctx) {
      AppLangScope.of(ctx);
      return AlertDialog(
      key: const Key('rx_delivery_dialog'),
      title: Text(trArgs('التوصيل من {0}', [pharmacy])),
      content: TextField(
        key: Key('rx_delivery_address'),
        controller: ctl,
        autofocus: true,
        maxLines: 2,
        decoration: InputDecoration(
            hintText: tr('عنوان التسليم بالتفصيل'),
            helperText: tr('لاقينو لا تحصّل ثمن الدواء، اتفق مع الصيدلية على طريقة الدفع.'),
            helperMaxLines: 2),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text('إلغاء')),
        FilledButton(
          key: Key('rx_delivery_send'),
          onPressed: () => Navigator.of(ctx).pop(ctl.text.trim()),
          child: const Text('اطلب التوصيل'),
        ),
      ],
    );
    },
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

  /// «اختر العرض» في تاب «شوف الرد»: الرد يدخل السلة والسلة بتتفتح (نفس مسار
  /// شاشة الرد) — مش طلب دليفري مستقل. لو فيه طلب توصيل قديم اتعمل على نفس
  /// الرد قبل كده، بنفتح متابعته بدل ما نعمل واحد تاني.
  /// («اطلب المتاح» في كارت الرد رجع للطلب المباشر بقرار المالك — _pharmacyDeliveryTap.)
  Future<void> _orderAvailableFromCart(int rxId, api.RxOffer o) async {
    final existing = o.deliveryOrderId;
    if (existing != null) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DeliveryLiveTrackingPage(orderId: existing)));
      return;
    }
    await rxOrderFromCart(context, rxId: rxId, providerId: o.providerId);
  }

  void _openStorefront(Pharmacy ph) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) =>
            PharmacyStorefrontPage(pharmacy: ph, cart: widget.cart)));
  }

  /// اسم الصيدلية في رد الروشتة بيفتح كتالوجها الحقيقي بالـid اللي السيرفر
  /// رجّعه (منتجاتها + سلة التطبيق). لو الـid مش موجود بنرجع للسلوك القديم
  /// بدل ما نفتح صفحة صيدلية غلط.
  void _openPharmacyCatalog(int providerId, String name) {
    if (providerId > 0) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              LivePharmacyPage(pharmacyId: providerId, name: name)));
      return;
    }
    _openStorefront(_pharmacyOf(name));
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

  /// عدّاد إعادة تحميل: بيزيد مع كل سحب-للتحديث، وبيتبعت للحجوزات عشان تعيد
  /// النداء — الـid لوحده مش كفاية (نفس الروشتة، بس البيانات على السيرفر اتغيرت).
  int _reloadSeq = 0;

  Future<void> _refresh() async {
    if (live.active) {
      try {
        await live.loadPharmacy();
      } catch (_) {}
    } else {
      await Future.delayed(const Duration(milliseconds: 600));
    }
    if (!mounted) return;
    setState(() => _reloadSeq++);
  }

  static const _stageLabels = {
    'review': 'بانتظار مراجعة الإدارة',
    'at_pharmacies': 'عند الصيدليات',
    'quoted': 'وصلت ردود',
    'completed': 'اكتملت',
    'closed': 'مغلقة',
    // السيرفر بيرجّع search_ended لما البحث يخلص من غير أي رد (rx.py:823)
    'search_ended': 'انتهى البحث',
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
                Icon(Icons.receipt_long_outlined,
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
                  color: AppColors.heading,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(trArgs('روشتة #{0}', [rx.id]),
                    style: t(12,
                        weight: FontWeight.w800, color: Colors.white)),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(_stageLabels[rx.stage] ?? rx.stage,
                    style: t(12,
                        weight: FontWeight.w800, color: AppColors.heading)),
              ),
              TextButton(
                key: Key('rx_details_${rx.id}'),
                onPressed: () => openRxReplies(context, rx.id),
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
        RxReservations(rxId: rx.id, reload: _reloadSeq),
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
                                  onTap: () => _openPharmacyCatalog(
                                      o.providerId, o.pharmacy),
                                  borderRadius: BorderRadius.circular(6),
                                  child: Row(
                                    children: [
                                      Text(o.pharmacy, style: titleSm),
                                      const SizedBox(width: 2),
                                      const ForwardChevron(
                                          outlined: true,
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
                      // «أضف للسلة» في تاب «شوف الرد»: نفس مسار «اطلب المتاح» —
                      // الرد يدخل السلة والسلة بتتفتح، مش طلب دليفري مستقل
                      // (نفس عيب البند اللي اتصلح فوق، ما يفضلش مسار قديم
                      // شغال في الواجهة). الاسم القديم كان «اختر العرض».
                      onPressed: o.status == 'available'
                          ? () => _orderAvailableFromCart(rx.id, o)
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.orange,
                        foregroundColor: AppColors.card,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text('أضف للسلة',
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

  // 0 = الجارية (الافتراضي)، 1 = خلصت، 2 = الكل. الروشتات الخلصة بتتنقل
  // لتاب لوحدها فالتاب الافتراضي بيفضل فاضي لما مفيش شغل جاري.
  int _rxFilter = 0;
  bool _rxAll = false;
  static const int _rxPage = 4; // أقصى عدد روشتات في القسم قبل «شوف الكل»

  /// انتهى البحث من غير أي رد من الصيدليات: مش «قيد المراجعة» ولا «بنستنى
  /// الرد» — مفيش حد هيرد، فالروشتة بتتقفل وتنزل تاب «خلصت».
  bool _rxSearchEnded(api.Prescription r) => r.stage == 'search_ended';

  /// روشتة مستنية قرار العميل (D-07/C1-09): السيرفر بيقفل البحث بـ stage=completed
  /// لما يوصل رد كامل معتمد — لكن العميل لسه ما اختارش عرض ولا طلب توصيل. دي روشتة
  /// جارية مش خلصة: لو حطّيناها تحت «خلصت» بتختفي من التاب الافتراضي والعميل
  /// مش بيلاقي الرد اللي مستني قراره.
  bool _rxAwaitingChoice(api.Prescription r) =>
      r.stage == 'completed' &&
      r.status != 'closed' &&
      r.offers.any((o) => o.deliveryOrderId == null);

  bool _rxFinished(api.Prescription r) =>
      r.status == 'closed' ||
      _rxSearchEnded(r) ||
      (r.stage == 'completed' && !_rxAwaitingChoice(r));
  bool _rxHasReply(api.Prescription r) => r.offers.isNotEmpty && !_rxFinished(r);

  /// روشتات منتهية بس فيها رد متسعّر — عشان الرسالة الفاضية ما تقولش «مفيش»
  /// وفيه رد موجود فعلًا؛ بتوجّه العميل لتاب «خلصت» بنقرة.
  int _rxFinishedWithReply(List<api.Prescription> all) => all
      .where((r) =>
          _rxFinished(r) &&
          r.offers.any((o) => o.price != null || o.status == 'available'))
      .length;
  /// بنستنى الرد بس لما مفيش رد فعلًا ولا الطلب خلص: الحالة من السيرفر
  /// (stage) + الردود اللي وصلت، مش من نص مكتوب في الواجهة.
  bool _rxAwaiting(api.Prescription r) =>
      r.offers.isEmpty && const ['review', 'at_pharmacies'].contains(r.stage);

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
          0 => !_rxFinished(r),
          1 => _rxFinished(r),
          _ => true,
        }).toList();
    Widget chip(int i, String label) {
      final sel = _rxFilter == i;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: InkWell(
          key: Key('rx_filter_$i'),
          borderRadius: BorderRadius.circular(99),
          onTap: () => setState(() {
            _rxFilter = i;
            _rxAll = false; // كل فلتر يبدأ مطوي
          }),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: sel ? AppColors.navy2 : AppColors.card,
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
      final wait = _rxAwaiting(r);
      final ended = _rxSearchEnded(r);
      return Container(
        key: Key('rx_tag_${r.id}'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          // لون من الثيم مش لون ثابت: في الوضع الليلي الشيب الأبيض كان
          // بيبان كلوحة فاضية وسط الشاشة الغامقة.
          color: rep ? AppColors.greenSoft : AppColors.blueSoft,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
            rep
                ? 'رد جديد'
                : (ended
                    ? 'انتهى البحث'
                    : (fin ? 'خلصت' : (wait ? 'بنستنى الرد' : 'قيد المراجعة'))),
            style: t(9.5,
                weight: FontWeight.w800,
                color: rep ? AppColors.green : AppColors.onBlueSoft)),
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
        key: Key('rx_open_${r.id}'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.card,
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
              child: Text(
                  o?.pharmacy ??
                      (_rxSearchEnded(r) ? 'مفيش رد من الصيدليات' : trArgs('روشتة #{0}', [r.id])),
                  style: t(12.5, weight: FontWeight.w800)),
            ),
            tag(r),
          ]),
          const SizedBox(height: 6),
          Text(trArgs('روشتة {0}', [num(r)]), style: t(10.5, weight: FontWeight.w700, color: AppColors.muted)),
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
                  // قرار المالك (8 ديسمبر 6:51): «اطلب المتاح» خيار منفصل —
                  // حوار عنوان التسليم + طلب دليفري مستقل، مش السلة.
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
                    side: BorderSide(color: AppColors.line, width: 1.5),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('شوف الرد', style: t(11.5, weight: FontWeight.w800, color: AppColors.heading)),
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
          key: Key('rx_row_${r.id}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showRx(r),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: AppColors.blueSoft, borderRadius: BorderRadius.circular(8)),
                child: Text(trArgs('روشتة {0}', [num(r)]),
                    style: t(10.5, weight: FontWeight.w800, color: AppColors.onBlueSoft)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    o?.pharmacy ??
                        (_rxSearchEnded(r)
                            ? 'مفيش رد من الصيدليات'
                            : (_rxAwaiting(r) ? 'بنستنى الرد' : 'وصل الرد — افتح التفاصيل')),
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
              ForwardChevron(size: 18, color: AppColors.muted),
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
          child: Row(children: [chip(0, 'الجارية'), chip(1, 'خلصت'), chip(2, 'الكل')]),
        ),
      ),
      if (list.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // النص الأصلي بيفضل زي ما هو (تستات موجودة بتقراه بالحرف)،
              // وسطر تاني + زر «شوف الردود» بيزيدوا بس لما فيه روشتات خلصة
              // فيها ردود — عشان «مفيش روشتات شغالة» ما يبقاش آخر كلام
              // والعميل مش عارف إن فيه رد مستني في تاب «خلصت».
              Text(
                  _rxFilter == 0
                      ? 'مفيش روشتات شغالة دلوقتي — اللي خلصت في تاب «خلصت»'
                      : 'مفيش روشتات في الفلتر ده',
                  style: caption),
              if (_rxFilter == 0 && _rxFinishedWithReply(all) > 0) ...[
                const SizedBox(height: 4),
                Text(
                    trArgs('عندك {0} روشتة فيها ردود في تاب «خلصت»',
                        [_rxFinishedWithReply(all)]),
                    style: caption),
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    key: const Key('rx_goto_finished'),
                    onPressed: () => setState(() {
                      _rxFilter = 1;
                      _rxAll = false;
                    }),
                    child: Text(trArgs('شوف الردود ({0})',
                        [_rxFinishedWithReply(all)])),
                  ),
                ),
              ],
            ],
          )),
        )
      else ...[
        openCard(list.first),
        for (final r in (_rxAll ? list.skip(1) : list.skip(1).take(_rxPage - 1))) row(r),
        if (!_rxAll && list.length > _rxPage)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: TextButton(
                key: const Key('rx_show_all'),
                onPressed: () => setState(() => _rxAll = true),
                child: Text(trArgs('شوف كل الروشتات ({0})', [list.length]))),
          ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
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
                              style: t(16, weight: FontWeight.w800, color: AppColors.heading))),
                      TextButton.icon(
                          key: Key('rx_upload_open'),
                          onPressed: () async {
                            final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                                builder: (_) => AppDirectionality(child: RxUploadScreen())));
                            if (ok == true && mounted) setState(() {});
                          },
                          icon: Icon(Icons.add_a_photo_outlined, size: 18),
                          label: const Text('ارفع روشتة')),
                    ]),
                  ),
                  _repliesSection(),
                  const SizedBox(height: 12),
                ])
              : null,
        ),
        // كروت الخدمات اتشالت من تاب الصحة: الخدمات ليها تايل «الخدمات» في الرئيسية (فيها طلبات الخدمات وشغل الخدمات).
        // WhatsApp support row (unchanged widget).
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            onTap: () => launchUrl(Uri.parse('https://wa.me/201017011170'),
                mode: LaunchMode.externalApplication),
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
                      Text('محتاج مساعدة؟ اسألنا', style: caption),
                    ],
                  ),
                ),
                ForwardChevron(outlined: true,
                    color: AppColors.muted, size: 22),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        // Doctors section (demo data: hidden in live mode; no booking in v1).
        if (!live.browsing) ...[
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
                            ? SquareImage.asset(d.avatar!, )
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
                              Text(trArgs('الكشف {0} ج.م', [d.fee]),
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
        if (!live.browsing) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('المعامل', style: titleMd),
                const Spacer(),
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
                                Text(trArgs('يبدأ من {0} ج', [l.fromPrice]),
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
        if (!live.browsing) ...[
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
                          Text(trArgs('{0} • صيدلية معتمدة', [p.region]),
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
                    ForwardChevron(outlined: true,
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
        if (!live.browsing) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Text('المنتجات', style: titleMd),
                const Spacer(),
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
                  backgroundColor: AppColors.card,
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
            padding: const EdgeInsets.symmetric(horizontal: gridPad),
            // نفس كارت/شبكة الرئيسية: غلاف كبير، والاسم والسعر والصيدلية تحته.
            child: LayoutBuilder(builder: (ctx, cs) {
              final w = gridCardWidth(cs.maxWidth);
              return Wrap(spacing: gridGap, runSpacing: gridGap, children: [
                for (final p in _filteredProducts)
                  SizedBox(
                    height: gridCardHeight(),
                    child: PharmacyChip(
                      width: w,
                      name: p.name,
                      addr: p.pharmacy,
                      open: false,
                      showStatus: false,
                      icon: p.icon,
                      category: 'منتجات',
                      meta: trArgs('{0} ج', [p.price]),
                      onTap: () => _openStorefront(_pharmacyOf(p.pharmacy)),
                    ),
                  ),
              ]);
            }),
          ),
        ], // end demo products
        const SizedBox(height: 20),
        // Rx offers (kept from the previous design: pharmacies reply
        // to the uploaded prescription with named prices).
        if (!live.browsing) Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'عروض الصيدليات على روشتتك'),
        ),
        if (!live.browsing) const SizedBox(height: 12),
        if (!live.browsing)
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
                                    const ForwardChevron(
                                        outlined: true,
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
                              context, trArgs('تم اختيار عرض {0}', [p.name]),
                              icon: Icons.check_circle_outlined),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            foregroundColor: AppColors.card,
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
class RxReservations extends StatefulWidget {
  final int rxId;

  /// بيتغير مع كل سحب-للتحديث في الأب: نفس الروشتة بس بيانات جديدة.
  final int reload;
  const RxReservations({super.key, required this.rxId, this.reload = 0});
  @override
  State<RxReservations> createState() => _RxReservationsState();
}

class _RxReservationsState extends State<RxReservations> {
  /// الطلب بيتعمل مرة واحدة — مش جوه build. النداء مش بيعتمد على اللغة،
  /// فتبديل اللغة مايعملش طلب GET زيادة (كان بيحصل قبل كده).
  late Future<Map> _future;

  @override
  void initState() {
    super.initState();
    _future = live.client.prescriptionReservation(widget.rxId);
  }

  @override
  void didUpdateWidget(covariant RxReservations old) {
    super.didUpdateWidget(old);
    if (old.rxId != widget.rxId || old.reload != widget.reload) {
      _future = live.client.prescriptionReservation(widget.rxId);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final rxId = widget.rxId;
    return FutureBuilder<Map>(
      future: _future,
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
                  Text(trArgs('الصنف محجوز لك في {0}', [r['pharmacy']]),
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


