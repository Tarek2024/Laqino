import '../square_image.dart';
import '../ui.dart';
import 'region.dart';
import 'pharmacy_live.dart';
import '../cart.dart';
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import '../theme.dart';
import 'directory_live.dart';
import 'directory_detail_live.dart';
import 'drug_search.dart';
import 'pharmacy_storefront.dart';
import 'search_live.dart';
import 'rx_customer.dart';
import '../net_image.dart';
import '../photo_viewer.dart';
import '../region_badge.dart';

/// a19 medical top sections shared by the home tab and the health tab
/// (home_final): two cards overlapping the hero edge, an optional
/// middle slot (the replies section on the health tab), the nearby
/// pharmacies strip, and the doctors / labs cards.
// a18 heroC copy: the Rx-upload card line lives in one const.
const String uploadCardLine = 'صوّرها مرة واحدة — والردود توصلك';

class MedTopSections extends StatelessWidget {
  final CartModel cart;
  final Widget? middle;
  final String? uploadLine;
  /// بعد رفع روشتة من الكارت الكبير (نفس مسار زرار «ارفع روشتة» الصغير).
  final VoidCallback? onUploaded;
  const MedTopSections(
      {super.key, required this.cart, this.middle, this.uploadLine, this.onUploaded});

  void _openStorefront(BuildContext context, Pharmacy ph) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => PharmacyStorefrontPage(pharmacy: ph, cart: cart)));

  /// One nearby-pharmacy record for the strip (live server list or the
  /// demo approved list). Server fields only: name, address, open flag,
  /// logo/cover (task/pharmacy-image — نفس حقول المحلات).
  List<({String name, String addr, bool open, Pharmacy? ph, int id, String? img})> _stripItems() => nearbyPharmacyItems();


  static Widget _entryCard({
    Key? key,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String line,
    required VoidCallback onTap,
  }) =>
      Material(
        key: key,
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.line),
              boxShadow: [
                BoxShadow(
                    color: AppColors.heading.withValues(alpha: .07),
                    blurRadius: 20,
                    offset: const Offset(0, 8)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 38,
                  height: 38,
                  margin: const EdgeInsets.only(bottom: 7),
                  decoration: BoxDecoration(
                      color: iconBg, borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: iconColor, size: 20),
                ),
                Text(title, style: t(13, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(line,
                    style: t(10.5, color: AppColors.muted, height: 1.4)),
              ],
            ),
          ),
        ),
      );

  static Widget smallCard({
    Key? key,
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String title,
    required String line,
    required VoidCallback onTap,
  }) =>
      Material(
        key: key,
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: iconBg, borderRadius: BorderRadius.circular(12)),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: t(13, weight: FontWeight.w800),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(line,
                        style: t(10.5, color: AppColors.muted),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Column(children: [
        // a19 — two cards overlapping the hero edge (margin-top -14).
        Transform.translate(
          offset: const Offset(0, -14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: _entryCard(
                  key: const Key('rx_upload_card'),
                  icon: Icons.camera_alt_outlined,
                  iconBg: AppColors.cream,
                  iconColor: AppColors.orange,
                  title: 'ارفع روشتتك',
                  line: uploadLine ?? uploadCardLine,
                  onTap: () async {
                    // رفع الروشتة فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء.
                    if (!requireLogin(context, action: tr('رفع روشتة'))) return;
                    // نفس مسار «ارفع روشتة» الصغير (RxUploadScreen على main).
                    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(
                        builder: (_) => const AppDirectionality(child: RxUploadScreen())));
                    if (ok == true) onUploaded?.call();
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _entryCard(
                  key: const Key('drug_search_card'),
                  icon: Icons.search_outlined,
                  iconBg: AppColors.blueSoft,
                  iconColor: AppColors.onBlueSoft,
                  title: 'دوّر على دواك',
                  line: 'اسم الدوا وبس',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => live.browsing
                          ? const SearchLivePage()
                          : const DrugSearchPage())),
                ),
              ),
            ]),
          ),
        ),
      if (middle != null) middle!,
        // Nearby pharmacies: horizontal strip.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SectionHeader(
            title: 'صيدليات قريبة',
            action: 'كل الصيدليات',
            onAction: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => AllPharmaciesPage(items: _stripItems()))),
          ),
        ),
        ListenableBuilder(
          listenable: live,
          builder: (_, __) {
            final items = _stripItems();
            if (live.browsing && live.nearbyLoading && items.isEmpty) {
              return const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (items.isEmpty) {
              // مفيش منطقة نعرض بيها: نقول للعميل يختار منطقته بدل ما نعرض
              // كل الصيدليات أو نسبته في سبينر.
              if (live.browsing && live.pharmaciesNeedRegion) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: AppCard(
                    key: const Key('pharmacies_need_region'),
                    child: Column(children: [
                      Text('محتاجين منطقتك عشان نعرض صيدليات قريبة منك',
                          style: caption, textAlign: TextAlign.center),
                      const SizedBox(height: 6),
                      TextButton(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) => RegionScreen(
                                      changeMode: true,
                                      onSaved: () {
                                        Navigator.of(context).maybePop();
                                        live.loadNearbyPharmacies();
                                      },
                                      onUnauthorized: () =>
                                          Navigator.of(context).maybePop(),
                                    ))),
                        child: Text('اختار منطقتك',
                            style: t(12,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ),
                    ]),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: AppCard(
                  child: Text('مفيش صيدليات معتمدة في منطقتك لسه',
                      style: caption, textAlign: TextAlign.center),
                ),
              );
            }
            return SizedBox(
              height: 196,
              child: ListView.separated(
                key: const Key('nearby_strip'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => _chip(context, items[i]),
              ),
            );
          },
        ),
        // متصل: طلبات المنتجات من الصيدليات (main: /api/my/product-orders)
        if (live.active)
          Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: Key('my_product_orders_btn'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => MyProductOrdersPage())),
                icon: Icon(Icons.receipt_long_outlined, size: 18),
                label: const Text('طلباتي من الصيدليات'),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: AppColors.line),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ),
        // متصل: دكاترة ومعامل كشريط أفقي بنفس كارت «صيدليات قريبة» (PharmacyChip).
        if (live.browsing) ...[
          const _DirStrip(kind: DirectoryKind.doctors, title: 'دكاترة', all: 'كل الدكاترة', pathKey: 'doctors'),
          const _DirStrip(kind: DirectoryKind.labs, title: 'معامل', all: 'كل المعامل', pathKey: 'labs'),
        ] else
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(children: [
            Expanded(
              child: smallCard(
                key: const Key('dir_doctors'),
                icon: Icons.medical_services_outlined,
                iconBg: AppColors.blueSoft,
                iconColor: AppColors.onBlueSoft,
                title: 'دكاترة',
                line: 'أطباء في منطقتك',
                onTap: () => live.browsing
                    ? Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const DirectoryLivePage(kind: DirectoryKind.doctors)))
                    : showAppSnack(context, 'الدكاترة — قريبًا', icon: Icons.medical_services_outlined),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: smallCard(
                key: const Key('dir_labs'),
                icon: Icons.science_outlined,
                iconBg: AppColors.cream,
                iconColor: AppColors.orange,
                title: 'معامل',
                line: 'تحاليل وزيارات منزلية',
                onTap: () => live.browsing
                    ? Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const DirectoryLivePage(kind: DirectoryKind.labs)))
                    : showAppSnack(context, 'المعامل — قريبًا', icon: Icons.science_outlined),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _chip(BuildContext context,
          ({String name, String addr, bool open, Pharmacy? ph, int id, String? img}) it) =>
      PharmacyChip(
          name: it.name,
          addr: it.addr,
          open: it.open,
          logoMode: true,
          imageUrl: it.img,
          category: 'صيدليات',
          // متصل: صفحة الصيدلية الحقيقية من السيرفر (عروضها + الطلب منها).
          onTap: it.id > 0
              ? () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LivePharmacyPage(pharmacyId: it.id, name: it.name)))
              : it.ph == null
                  ? null
                  : () => _openStorefront(context, it.ph!));
}

/// Nearby pharmacy card (spec: width 124, white, border line, radius 16,
/// 34x34 logo square on greenSoft with a green cross, name 12.5 w800,
/// address 10.5 muted, status pill). Status text is «مفتوح»/«مغلق» only:
/// the server sends no response-time field, so no «رد سريع» claim.
// شبكة قوائم الصحة: نفس هوامش الرئيسية (16) ونفس المسافة بين الكروت (10)،
// وعرض الكارت محسوب عشان عمودين يملوا السطر بالظبط.
const double gridPad = 16, gridGap = 10;
double gridCardWidth(double maxWidth) => (maxWidth - gridPad * 2 - gridGap) / 2;

/// ارتفاع كارت الشبكة: 184 بيكفي الاسم + النوع + سطر الصيدلية/السعر بخط Cairo،
/// وبيكبر مع تكبير خط النظام عشان مفيش overflow ولا قص لأي نص.
double gridCardHeight() => 184 + (gTextScale - 1) * 84;

class PharmacyChip extends StatelessWidget {
  final String name, addr;
  final bool open;
  final VoidCallback? onTap;
  final IconData icon;
  final bool showStatus; // للدكاترة والمعامل: مفيش حالة مفتوح/مغلق من السيرفر
  // صورة الكارت (لوجو/غلاف/صورة إعلان). null أو فشل التحميل → نفس مربع الأيقونة.
  final String? imageUrl;
  // تحت الاسم: نوع المحل (مطاعم/صيدليات...) وعلى اليمين عدد الأصناف أو السعر.
  final String? category, meta;
  // شارة «من <منطقة>» للعناصر الجاية من محافظة تانية (out_of_region).
  final Widget? badge;
  // عرض الكارت: 150 في الشرائط الأفقية، ومحسوب في الشبكة عشان عمودين يملوا السطر.
  final double? width;
  // صور الكارت للعارض ملء الشاشة. فاضية => بنستخدم imageUrl كصورة واحدة.
  // أكتر من صورة => العارض بيقلّب بينهم بالسحب (نفس عارض السوق والمطاعم).
  final List<String> photos;
  // true = الضغط على صورة الكارت يفتح العارض (المعامل والدكاترة). الكارت
  // نفسه بيفضل بيروح لصفحة التفاصيل، ولو مفيش صورة الضغط بيروح للتفاصيل.
  final bool photoViewer;
  // لوجو صيدلية/مكان (مش صورة غلاف): بيتحط جوه مربّع بحواف مدوّرة بـcontain
  // وpadding، بنفس مقاس مربّع الأيقونة الافتراضي، ومتقصّش منه حاجة — بدل ما
  // يتمدّد fill على رأس الكارت ويتقص من الجناب.
  final bool logoMode;
  final bool directoryMode;
  const PharmacyChip(
      {super.key, required this.name, required this.addr, required this.open, this.onTap, this.icon = Icons.add_box_outlined, this.showStatus = true, this.imageUrl, this.category, this.meta, this.width, this.badge, this.photos = const [], this.photoViewer = false, this.logoMode = false, this.directoryMode = false});

  /// الصور اللي العارض هيفتحها: photos لو موجودة، وإلا الصورة الواحدة.
  List<String> get cardPhotos {
    if (photos.isNotEmpty) return photos;
    final u = imageUrl;
    return (u == null || u.isEmpty) ? const [] : [u];
  }

  // رأس كارت اللوجو: مربّع واحد بنفس المقاس سواء فيه لوجو أو الأيقونة
  // الافتراضية (48 + padding 6)، حواف مدوّرة، وcontain عشان الصورة تبان
  // كاملة من غير قص.
  static const double _logoBandH = 72;
  static const double _logoTile = 48;

  Widget _logoTileWidget() {
    final u = imageUrl;
    final fallbackIcon =
        Icon(icon, color: AppColors.green, size: 26);
    return Container(
      key: const Key('chip_logo_tile'),
      width: _logoTile,
      height: _logoTile,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.line)),
      child: (u == null || u.isEmpty)
          ? Center(child: fallbackIcon)
          : ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SquareImage(
                  image: netImage(u, cacheWidth: 192),
                  key: const Key('chip_image'),
                  errorBuilder: (_, __, ___) => Center(child: fallbackIcon)),
            ),
    );
  }

  Widget _logoBand() => Container(
        height: _logoBandH,
        color: AppColors.greenSoft,
        alignment: Alignment.center,
        child: _logoTileWidget(),
      );

  Widget _directoryBody(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(height: 38 * gTextScale, child: Text(name, maxLines: 2,
        overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
        style: t(12, height: 1.5, weight: FontWeight.w800))),
      const SizedBox(height: 6),
      SizedBox(height: 36 * gTextScale, child: WordBoundText(category ?? '',
        style: t(11, height: 1.5, weight: FontWeight.w600, color: AppColors.muted))),
      const SizedBox(height: 8),
      SizedBox(height: 36 * gTextScale, child: WordBoundText(addr,
        style: t(11, height: 1.5, color: AppColors.muted))),
      if (badge != null) badge!,
    ]);

  Widget _thumb() {
    final fallback = Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
          color: AppColors.greenSoft,
          borderRadius: BorderRadius.circular(11)),
      child: Icon(icon, color: AppColors.green, size: 20),
    );
    final u = imageUrl;
    if (u == null || u.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(11),
      child: SquareImage(
          image: netImage(u, cacheWidth: 136),
          key: const Key('chip_image'),
          width: 34,
          height: 34,
          errorBuilder: (_, __, ___) => fallback),
    );
  }
  /// غلاف بعرض الكارت كله (زي كروت طلبات/أمازون): الصورة تملأ المساحة
  /// بدل مربّع صغير في الركن وفراغ حواليه.
  Widget _cover() {
    final fallback = Container(
      color: AppColors.greenSoft,
      alignment: Alignment.center,
      child: Icon(icon, color: AppColors.green, size: 30),
    );
    final u = imageUrl;
    if (u == null || u.isEmpty) return fallback;
    return SquareImage(
        image: netImage(u, cacheWidth: 720),
        key: const Key('chip_image'),
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, __, ___) => fallback);
  }
  @override
  Widget build(BuildContext context) => SizedBox(
        width: width ?? 150,
        child: Material(
          key: const Key('pharmacy_chip_card'),
          color: AppColors.card,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ClipRRect(
                    borderRadius:
                        const BorderRadius.vertical(top: Radius.circular(15)),
                    // صورة الكارت: ضغطة تفتح العارض ملء الشاشة (لو فيه صورة)،
                    // وإلا بتروح لصفحة التفاصيل زي الكارت كله.
                    child: GestureDetector(
                      key: const Key('chip_photo'),
                      behavior: HitTestBehavior.opaque,
                      onTap: photoViewer && cardPhotos.isNotEmpty
                          ? () => Navigator.of(context).push(MaterialPageRoute(
                              fullscreenDialog: true,
                              builder: (_) => PhotoViewerPage(
                                  photos: cardPhotos, seed: name, icon: icon)))
                          : onTap,
                      child: SizedBox(
                      height: logoMode ? _logoBandH : 92,
                      child: Stack(fit: StackFit.expand, children: [
                        logoMode ? _logoBand() : _cover(),
                        if (showStatus)
                          Positioned(
                            top: 8,
                            right: 8,
                            child: Container(
                              key: const Key('chip_status_badge'),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: open
                                    ? AppColors.green
                                    : Colors.black.withValues(alpha: 0.45),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(open ? 'مفتوح' : 'مغلق',
                                  style: t(9.5,
                                      weight: FontWeight.w800,
                                      color: Colors.white)),
                            ),
                          ),
                      ]),
                    ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                      child: directoryMode ? _directoryBody(context) : Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        // spaceBetween كان بيوزّع الفراغ على كل سطر، فالمسافة
                        // بين الاسم والنوع بتتغير مع طول الاسم وبتلزق فيه.
                        // دلوقتي المسافة ثابتة (6) والفراغ كله تحت عند العنوان.
                        mainAxisAlignment: MainAxisAlignment.start,
                        children: [
                          // اسم الصيدلية لازم يبان كامل: سطرين بخط 12 بدل سطر
                          // واحد مقصوص بـ«...» (كان بيفضل نص الاسم في شريط
                          // «صيدليات قريبة» جوه قسم الصحة).
                          Flexible(
                            child: Text(name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: t(12, weight: FontWeight.w800, height: 1.25)),
                          ),
                          const SizedBox(height: 6),
                          if (badge != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: badge!,
                            ),
                          if (category != null && category!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 2),
                              child: Text(category!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t(logoMode ? 12 : 11,
                                      height: 1.6,
                                      weight: FontWeight.w700,
                                      color: logoMode ? AppColors.heading : AppColors.muted)),
                            ),
                          const Spacer(),
                          Row(
                            children: [
                              Expanded(
                                child: Row(children: [
                                  Icon(Icons.place_outlined,
                                      size: 12, color: AppColors.muted),
                                  const SizedBox(width: 2),
                                  Expanded(
                                    child: Text(addr,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: t(9.5, color: AppColors.muted)),
                                  ),
                                ]),
                              ),
                              if (meta != null && meta!.isNotEmpty)
                                Text(meta!,
                                    style: t(9.5,
                                        weight: FontWeight.w700,
                                        color: AppColors.heading)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// الصيدليات القريبة: من الحالة الحية لو متصل، وإلا من الصيدليات المعتمدة التجريبية.
List<({String name, String addr, bool open, Pharmacy? ph, int id, String? img})> nearbyPharmacyItems() {
  if (live.browsing) {
    return [
      for (final p in live.pharmaciesForRegion)
        () {
          final id = (p['id'] as num?)?.toInt() ?? 0;
          final fid = (p['logo_file_id'] as num?)?.toInt() ??
              (p['cover_file_id'] as num?)?.toInt();
          return (
            name: entityName(p),
            addr: '${p['region_name'] ?? ''}',
            open: p['is_open'] == true,
            ph: null,
            id: id,
            img: (id > 0 && fid != null)
                ? live.client.pharmacyImageUrl(id, fid)
                : null,
          );
        }()
    ];
  }
  return [
    for (final a in approvedPharmacies)
      (name: a.name, addr: a.region, open: a.open, ph: a, id: 0, img: null)
  ];
}

class AllPharmaciesPage extends StatefulWidget {
  /// مستخدم في الوضع التجريبي (من غير سيرفر) بس؛ المتصل بيحمّل لنفسه.
  final List<({String name, String addr, bool open, Pharmacy? ph, int id, String? img})> items;
  const AllPharmaciesPage({required this.items});
  @override
  State<AllPharmaciesPage> createState() => _AllPharmaciesPageState();
}

class _AllPharmaciesPageState extends State<AllPharmaciesPage> {
  int? _loadedRegion;

  // الصفحة بتحمّل بنفسها: مبتفترضش إن تاب «صحة» اتفتح قبلها.
  @override
  void initState() {
    super.initState();
    live.addListener(_onLiveChanged);
    if (live.browsing) _load();
  }

  /// الحالة بقت جاهزة بعد ما الصفحة فتحت (العميل اشتغل أو المنطقة اتحلّت):
  /// نطلب تاني بدل ما نقعد على «مفيش صيدليات» لحد ما المستخدم يخرج ويرجع.
  void _onLiveChanged() {
    if (!mounted || live.nearbyLoading || !live.browsing) return;
    if (!live.nearbyLoaded || live.listRegionId != _loadedRegion) _load();
  }

  @override
  void dispose() {
    live.removeListener(_onLiveChanged);
    super.dispose();
  }

  Future<void> _load() async {
    // بنسجّل المنطقة قبل النداء: التحميل نفسه بيبعت notify في الآخر، ومن غير
    // كده الليسنر كان بيعتبر الحالة لسه مش محمّلة ويطلب تاني (نداء مكرر).
    _loadedRegion = live.listRegionId;
    try {
      await live.loadNearbyPharmacies();
    } catch (_) {}
  }

  /// من غير منطقة مفيش قايمة: بنسيب المستخدم يختارها من هنا بدل ما نقول «مفيش صيدليات».
  void _pickRegion() => Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => RegionScreen(
            changeMode: true,
            onSaved: () {
              Navigator.of(context).maybePop();
              _load();
            },
            onUnauthorized: () => Navigator.of(context).maybePop(),
          )));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: live,
        builder: (context, _) {
          final items = live.browsing ? nearbyPharmacyItems() : widget.items;
          return Scaffold(
        appBar: AppBar(
            title: Text('كل الصيدليات',
                style: t(16, weight: FontWeight.w800, color: AppColors.heading)),
            backgroundColor: AppColors.bg,
            elevation: 0),
        // أول ما الصفحة تفتح: تحميل لحد ما أول محاولة تخلص — مش «مفيش» من أول لحظة.
        body: (live.browsing && items.isEmpty && (live.nearbyLoading || !live.nearbyLoaded))
            ? const Center(
                key: Key('pharmacies_loading'),
                child: CircularProgressIndicator())
            : (live.browsing && items.isEmpty && live.pharmaciesNeedRegion)
            ? Center(
                key: const Key('pharmacies_need_region'),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('محتاجين منطقتك عشان نعرض الصيدليات القريبة منك', style: caption),
                  const SizedBox(height: 8),
                  TextButton(
                      key: const Key('pharmacies_need_region_btn'),
                      onPressed: _pickRegion,
                      child: Text('اختار منطقتك',
                          style: t(13, weight: FontWeight.w800, color: AppColors.orange))),
                ]))
            : (live.browsing && live.nearbyFailed && items.isEmpty)
            ? Center(
                key: const Key('pharmacies_error'),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text('تعذّر تحميل الصيدليات', style: caption),
                  const SizedBox(height: 8),
                  TextButton(
                      key: const Key('pharmacies_retry'),
                      onPressed: _load,
                      child: Text('إعادة المحاولة',
                          style: t(13,
                              weight: FontWeight.w800,
                              color: AppColors.orange))),
                ]))
            : items.isEmpty
            ? Center(child: Text('مفيش صيدليات معتمدة في منطقتك لسه', style: caption))
            // عمودين بنفس العرض ونفس المسافات، وبيبدأوا من اليمين (RTL) وبيملوا السطر.
            : LayoutBuilder(builder: (ctx, cs) {
                final w = gridCardWidth(cs.maxWidth);
                return ListView(
                  padding: const EdgeInsets.all(gridPad),
                  children: [
                    Wrap(spacing: gridGap, runSpacing: gridGap, children: [
                      for (final it in items)
                        SizedBox(
                            height: 196,
                            child: PharmacyChip(
                                width: w,
                                name: it.name,
                                addr: it.addr,
                                open: it.open,
                                logoMode: true,
                                imageUrl: it.img,
                                category: 'صيدليات',
                                onTap: it.id > 0
                                    ? () => Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => LivePharmacyPage(pharmacyId: it.id, name: it.name)))
                                    : null)),
                    ]),
                  ],
                );
              }),
      );
        },
      );
}


/// شريط أفقي للدكاترة أو المعامل (وضع متصل) بنفس شكل شريط «صيدليات قريبة»:
/// رأس + «كل ...» على الشمال بيفتح القايمة الكاملة، وكروت PharmacyChip.
class _DirStrip extends StatefulWidget {
  final DirectoryKind kind;
  final String title, all, pathKey;
  const _DirStrip({required this.kind, required this.title, required this.all, required this.pathKey});
  @override
  State<_DirStrip> createState() => _DirStripState();
}

class _DirStripState extends State<_DirStrip> {
  List _items = const [];
  bool _loading = true;
  /// مفيش منطقة: حالة اختيار منطقة، مش قايمة كل الدولة.
  bool _needRegion = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await live.ensureGpsRegion();
      final rid = live.listRegionId;
      if (live.browsing && rid == null) {
        if (mounted) {
          setState(() { _items = const []; _loading = false; _needRegion = true; });
        }
        return;
      }
      final r = widget.kind == DirectoryKind.doctors
          ? await live.client.doctors(regionId: rid)
          : await live.client.labs(regionId: rid);
      if (!mounted) return;
      setState(() { _items = r; _loading = false; _needRegion = false; });
    } catch (_) {
      // مسار الخطأ بيصفّر «مفيش منطقة»: رسالة الخطأ هي اللي تظهر،
      // مش حالة المنطقة القديمة.
      if (mounted) {
        setState(() {
          _loading = false;
          _needRegion = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDoc = widget.kind == DirectoryKind.doctors;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: SectionHeader(
          title: widget.title,
          action: widget.all,
          onAction: () => Navigator.of(context).push(MaterialPageRoute(builder: (ctx) => DirectoryLivePage(kind: widget.kind))),
        ),
      ),
      if (_loading)
        const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
      else if (_items.isEmpty && _needRegion)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            key: const Key('dir_strip_need_region'),
            child: Column(children: [
              Text(
                  isDoc
                      ? 'محتاجين منطقتك عشان نعرض الدكاترة القريبين منك'
                      : 'محتاجين منطقتك عشان نعرض المعامل القريبة منك',
                  style: caption,
                  textAlign: TextAlign.center),
              const SizedBox(height: 6),
              TextButton(
                key: const Key('dir_strip_need_region_btn'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (ctx) => RegionScreen(
                          changeMode: true,
                          onSaved: () {
                            Navigator.of(context).maybePop();
                            _load();
                          },
                          onUnauthorized: () => Navigator.of(context).maybePop(),
                        ))),
                child: Text('اختار منطقتك',
                    style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ]),
          ),
        )
      else if (_items.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(child: Text(isDoc ? 'مفيش دكاترة في منطقتك لسه' : 'مفيش معامل في منطقتك لسه', style: caption, textAlign: TextAlign.center)),
        )
      else
        SizedBox(
          height: 196,
          child: ListView.separated(
            key: Key('${widget.pathKey}_strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: _items.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (ctx, i) {
              AppLangScope.of(ctx);
              final m = _items[i] as Map;
              final name = entityName(m);
              final sub = isDoc
                  ? [if (pickName(m, 'specialty').isNotEmpty) pickName(m, 'specialty'), if (pickName(m, 'clinic_name').isNotEmpty) pickName(m, 'clinic_name')].join(' — ')
                  : [if ((m['address'] ?? '').toString().isNotEmpty) '${m['address']}', if (m['region_name'] != null) '${m['region_name']}'].join(sep());
              final pu = '${m['photo_url'] ?? ''}';
              return PharmacyChip(
                name: name,
                addr: sub,
                open: true,
                showStatus: false,
                icon: isDoc ? Icons.medical_services_outlined : Icons.science_outlined,
                imageUrl: pu.isEmpty
                    ? null
                    : live.client.directoryPhotoUrl(
                        widget.pathKey, (m['id'] as num).toInt(), pu),
                category: isDoc
                    ? (pickName(m, 'specialty').isEmpty ? 'دكاترة' : pickName(m, 'specialty'))
                    : 'معامل',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => DirectoryDetailPage(kind: widget.pathKey, id: (m['id'] as num).toInt(), name: name, row: Map<String, dynamic>.from(m as Map)))),
              );
            },
          ),
        ),
    ]);
  }
}

/// Ellipsis only after a whole word. The complete value remains accessible.
class WordBoundText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const WordBoundText(this.text, {super.key, required this.style});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, cs) {
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    bool fits(String value) {
      final painter = TextPainter(text: TextSpan(text: value, style: style),
        textDirection: direction, textScaler: scaler, maxLines: 2)..layout(maxWidth: cs.maxWidth);
      return !painter.didExceedMaxLines;
    }
    // القياس على النص اللي بيترسم بعد الترجمة: قبل كده كنا بنقيس العربي
    // ونرسم الإنجليزي، فالقص في الإنجليزي كان غلط والمقطع بيرجع عربي.
    final shown = tr(text);
    var display = shown;
    if (!fits(display)) {
      final words = shown.trim().split(RegExp(r'\s+'));
      while (words.isNotEmpty && !fits(words.join(' ') + '…')) { words.removeLast(); }
      display = words.isEmpty ? '…' : words.join(' ') + '…';
    }
    return Semantics(label: shown, child: ExcludeSemantics(child: Text(display,
      style: style, maxLines: 2, textAlign: TextAlign.center, softWrap: true)));
  });
}
