import '../square_image.dart';
import 'dart:async';

import '../polling.dart';
import '../ui.dart';
import '../i18n.dart' show AppSettings;
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'my_delivery_orders.dart';
import '../net_image.dart';
import '../out_of_region.dart';
import 'product_details_page.dart';
import '../cart.dart';
import '../guest_gate.dart';
import '../app_nav_bar.dart';
import 'package:laqino_api/laqino_api.dart' as api;

String _errText(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// أيقونة القسم: الاسم اللي جاي من السيرفر ← أيقونة مناسبة.
/// ده fallback محلي لحد ما السيرفر يبعت أيقونة القسم نفسه (عمود categories.icon).
IconData categoryIcon(String name) {
  final n = name.trim();
  bool has(List<String> keys) => keys.any(n.contains);
  if (has(['أدوية', 'دوا', 'علاج'])) return Icons.medication_outlined;
  if (has(['فيتامين', 'مكمل', 'غذائي'])) return Icons.eco_outlined;
  if (has(['تجميل', 'مكياج'])) return Icons.face_retouching_natural;
  if (has(['بشرة', 'عناية'])) return Icons.spa_outlined;
  if (has(['طفل', 'أم', 'امومة', 'أمومة'])) return Icons.child_care_outlined;
  if (has(['إسعاف', 'اسعاف', 'ضماد'])) return Icons.healing_outlined;
  if (has(['أسرة', 'اسرة', 'حمل'])) return Icons.family_restroom_outlined;
  if (has(['لياقة', 'رياضة', 'رجيم'])) return Icons.fitness_center_outlined;
  if (has(['معدات', 'أجهزة', 'اجهزة', 'منزلي'])) return Icons.medical_services_outlined;
  if (has(['شعر'])) return Icons.content_cut_outlined;
  if (has(['أسنان', 'اسنان'])) return Icons.sentiment_satisfied_outlined;
  return Icons.category_outlined;
}

/// أسماء الأيقونات المتفق عليها مع السيرفر (قرار 8 ديسمبر 2026).
/// أي اسم تاني أو فاضي → أيقونة القسم المحلية بالاسم، وأخيرًا أيقونة افتراضية.
const _iconSlugs = <String, IconData>{
  'medication': Icons.medication_outlined,
  'vitamins': Icons.eco_outlined,
  'cosmetics': Icons.face_retouching_natural,
  'skincare': Icons.spa_outlined,
  'mother-child': Icons.child_care_outlined,
  'first-aid': Icons.healing_outlined,
  'family-planning': Icons.family_restroom_outlined,
  'fitness': Icons.fitness_center_outlined,
  'equipment': Icons.medical_services_outlined,
  'hair': Icons.content_cut_outlined,
  'dental': Icons.sentiment_satisfied_outlined,
};

/// قسم في شاشة الصيدلية: الاسم + الأيقونة + صورة القسم (لو موجودة) + عدد المنتجات.
class PharmacySection {
  final int id;
  final String name;
  final IconData icon;
  final String? imageUrl;
  final int count;
  const PharmacySection(
      {required this.id,
      required this.name,
      required this.icon,
      required this.count,
      this.imageUrl});
}

/// بيبني أقسام الصيدلية من رد السيرفر.
/// الأصل: `categories: [{id, name, icon, image_file_id}]` مرتبة بالـsort (عقد
/// 8 ديسمبر 2026) — والتطبيق بيرسم صورة القسم لو موجودة، وأيقونته لو مفيش،
/// والـmapping المحلي كآخر fallback.
/// لو الرد لسه مفيهوش `categories`، بنجمّع من `category` اللي على كل منتج
/// (السلوك القديم) عشان الشاشة متقعش على سيرفر قديم.
/// اسم التصنيف حسب لغة التطبيق: عربي → name_ar، إنجليزي → name_en،
/// وأي غياب يرجع للاسم الجاهز (name/category) عشان السيرفر القديم ما يكسرش الشاشة.
String _catLabel(Map c) {
  final ar = '${c['name_ar'] ?? c['category_ar'] ?? ''}'.trim();
  final en = '${c['name_en'] ?? c['category_en'] ?? ''}'.trim();
  final fb = pickName(c, 'name').isEmpty ? '${c['category'] ?? ''}'.trim() : pickName(c, 'name');
  if (AppSettings.instance.isArabic) return ar.isNotEmpty ? ar : (fb.isNotEmpty ? fb : en);
  return en.isNotEmpty ? en : (fb.isNotEmpty ? fb : ar);
}

List<PharmacySection> buildPharmacySections(Map? page, List items,
    {Map<int, int>? categoryCounts, List? categoryRows}) {
  final rows = items.whereType<Map>().toList();
  // العدّاد من endpoint الأقسام الإحصائي لو موجود (بيعدّ كل المنشور)، وإلا من
  // الصفحة المحمّلة (سيرفر قديم).
  int countOf(int? id, String name) {
    if (id != null && categoryCounts != null && categoryCounts.containsKey(id)) {
      return categoryCounts[id]!;
    }
    return rows.where((x) {
      final cid = (x['category_id'] as num?)?.toInt();
      if (id != null && cid != null) return cid == id;
      return _catLabel(x) == name;
    }).length;
  }

  final raw = (page?['categories'] as List?) ?? const [];
  if (raw.whereType<Map>().isNotEmpty) {
    final out = <PharmacySection>[];
    for (final c in raw.whereType<Map>()) {
      final id = (c['id'] as num?)?.toInt() ?? 0;
      final name = pickName(c, 'name');
      if (name.isEmpty) continue;
      final n = countOf(id, name);
      if (n == 0) continue; // القسم الفاضي مش بيظهر
      final slug = '${c['icon'] ?? ''}'.trim();
      final fid = (c['image_file_id'] as num?)?.toInt();
      out.add(PharmacySection(
        id: id,
        name: name,
        icon: _iconSlugs[slug] ?? categoryIcon(name),
        count: n,
        imageUrl: (id > 0 && fid != null && fid > 0)
            ? live.client.categoryImageUrl(id, fid)
            : null,
      ));
    }
    return out;
  }

  // الأقسام من رد العدّاد الإحصائي (category_id/name_ar/name_en/count): صفحة الصيدلية
  // مش بترجّع categories، فمن غير المسار ده الأقسام كانت بتتبني من أول 50 منتج بس.
  final crow = (categoryRows ?? const []).whereType<Map>().toList();
  if (crow.isNotEmpty) {
    final out = <PharmacySection>[];
    for (final c in crow) {
      final id = (c['category_id'] as num?)?.toInt() ?? 0;
      final name = _catLabel(c);
      final n = (c['count'] as num?)?.toInt() ?? 0;
      if (name.isEmpty || n == 0) continue; // القسم الفاضي مش بيظهر
      out.add(PharmacySection(
          id: id, name: name, icon: categoryIcon(name), count: n, imageUrl: null));
    }
    if (out.isNotEmpty) return out;
  }

  // آخر مسار احتياطي: مفيش categories من السيرفر ولا عدّاد — يعني مفيش id
  // لأي قسم. أقسام بـid صفر كانت بتخلي الضغط يحط _cat = 0، والنداء يروح
  // بـcategory_id=0 (وده عند السيرفر «من غير فلتر»، products.py:197) والفلتر
  // المحلي يسيب المنتجات اللي category_id بتاعها صفر بس → «مفيش منتجات في
  // القسم ده» والصيدلية مليانة منتجات. من غير ids مفيش فلتر: بنرجّع فاضي
  // والشاشة بتعرض كل منتجات الصيدلية.
  return const <PharmacySection>[];
}

/// رسالة الخطأ + زرار «إعادة المحاولة» — نفس نمط المحلات/السوق/الإشعارات.
Widget _errorBox(String msg, Future<void> Function() retry) => Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(msg, style: caption, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          SizedBox(
            height: 48,
            width: double.infinity,
            child: FilledButton(
              key: const Key('ph_retry'),
              onPressed: () => retry(),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.orange,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('إعادة المحاولة',
                  style: t(14, weight: FontWeight.w800, color: Colors.white)),
            ),
          ),
        ]),
      ),
    );

/// صفحة صيدلية حقيقية (main: GET /api/medical/pharmacies/<id>) — عروضها المنشورة،
/// والطلب منها (POST /medical/pharmacies/<id>/order) مع عنوان التسليم.
class LivePharmacyPage extends StatefulWidget {
  final int pharmacyId;
  final String name;
  const LivePharmacyPage({super.key, required this.pharmacyId, required this.name});
  @override
  State<LivePharmacyPage> createState() => _LivePharmacyPageState();
}

class _LivePharmacyPageState extends State<LivePharmacyPage> {
  final _search = TextEditingController();
  int? _cat; // قسم المنتجات داخل الصيدلية بالـid (الكل = null) — مش بالاسم عشان ما يختلفش بين اللغات
  Map? _ph;
  List _items = [];
  /// عدد المنتجات لكل قسم من endpoint الأقسام الإحصائي (id → count).
  Map<int, int> _catCounts = const {};
  List _catRows = const []; // رد العدّاد كما هو (فيه الاسم والعدد لكل قسم)
  bool _loading = true;
  String? _error;
  /// حارس تتابع: كل _load بياخد رقم، والرد اللي رقمه مش الأخير بيتجاهل
  /// (نفس نمط restaurants.dart:_menuSeq) — رد قسم قديم ما يكسبش على الجديد.
  int _seq = 0;
  /// عدّاد الأقسام مش بيتغير مع دوسة القسم، فبيتجاب مرة واحدة (ونجرب تاني
  /// لو المرة الأولى رجعت فاضية/فشلت).
  bool _countsLoaded = false;
  /// الكميات بقت في سلة التطبيق نفسها (CartModel.shared) — سطور نوعها
  /// 'pharmacy'، عشان منتج الصيدلية يظهر في نفس شاشة السلة مع المحلات.
  Map<int, int> get _qty => {
        for (final l in CartModel.shared.pharmacyLinesFor(widget.pharmacyId))
          l.offerId: l.qty
      };
  int _qtyOf(int offerId) => _qty[offerId] ?? 0;

  String get _providerName =>
      entityName(_ph).isEmpty ? widget.name : entityName(_ph);

  /// صورة المنتج (نفس مسار الصور العام) — بتتخزن على السطر عشان السلة تعرضها.
  String? _photoOf(Map x) {
    final imgs = (x['images'] as List?) ?? const [];
    if (imgs.isEmpty) return null;
    final fid = (imgs.first as num?)?.toInt();
    if (fid == null) return null;
    final id = (x['id'] as num?)?.toInt() ?? 0;
    return live.client.productImageUrl(id, fid);
  }

  void _setQty(Map x, int q) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    if (id == 0) return;
    // إضافة منتج للسلة فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء قبل ما
    // يتبنى طلب — نفس بوابة المطاعم (restaurants.dart:_addItem). التقليل
    // والمسح مش فعل تنفيذي، فمش بيتقفلوا عشان العميل يقدر يصلّح سلته.
    if (q > _qtyOf(id) && !requireLogin(context, action: tr('الإضافة للسلة'))) {
      return;
    }
    // الاسمين بيتخزنوا على السطر عشان اسم المنتج ما يتجمّدش بلغة لحظة الإضافة:
    // منتج الصيدلية بييجي من السيرفر بحقول title (عربي) وtitle_en.
    final arName = '${x['title'] ?? ''}'.trim();
    final enName = '${x['title_en'] ?? ''}'.trim();
    CartModel.shared.setPharmacyQty(
      providerId: widget.pharmacyId,
      providerName: _providerName,
      offerId: id,
      name: entityTitle(x),
      nameAr: arName.isEmpty ? null : arName,
      nameEn: enName.isEmpty ? null : enName,
      price: ((x['price'] as num?) ?? 0).round(),
      photo: _photoOf(x),
      qty: q,
    );
  }

  void _onCart() {
    if (mounted) setState(() {});
  }


  @override
  void initState() {
    super.initState();
    CartModel.shared.addListener(_onCart);
    _load();
  }

  @override
  void dispose() {
    CartModel.shared.removeListener(_onCart);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final seq = ++_seq;
    if (mounted) setState(() { _loading = true; _error = null; }); // إعادة المحاولة تبان: مؤشر + الخطأ بيتمسح
    final wantCounts = !_countsLoaded;
    try {
      // صفحة عادية (50) — العدّاد بييجي من endpoint الأقسام الإحصائي، مش من
      // تحميل كل منتجات الصيدلية في أول زيارة.
      // الطلبين مع بعض (Future.wait) بدل ما واحد يستنى التاني؛
      // فشل العدّاد ما يفشّلش الصفحة (سيرفر قديم: نرجع للعدّ من الصفحة).
      final res = await Future.wait<Object?>([
        live.client.pharmacyPage(widget.pharmacyId, limit: 50,
            categoryId: _cat == 0 ? null : _cat),
        wantCounts
            ? live.client.pharmacyCategoryCounts(widget.pharmacyId).catchError((_) => const <dynamic>[])
            : Future<Object?>.value(_catRows),
      ]);
      if (!mounted || seq != _seq) return; // رد قديم: قسم اتغير بعده — بيتجاهل
      final p = res[0] as Map;
      final ccRows = ((res[1] as List?) ?? const []).whereType<Map>().toList();
      final counts = <int, int>{};
      for (final r in ccRows) {
        final id = (r['category_id'] as num?)?.toInt();
        final n = (r['count'] as num?)?.toInt();
        if (id != null && n != null) counts[id] = n;
      }
      setState(() {
        _ph = p;
        _items = (p['items'] as List?) ?? const [];
        _catCounts = counts;
        _catRows = ccRows;
        if (wantCounts && ccRows.isNotEmpty) _countsLoaded = true;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted || seq != _seq) return;
      setState(() { _loading = false; _error = _errText(e); });
    }
  }

  int get _total => CartModel.shared.pharmacySubtotalById(widget.pharmacyId);

  /// غلاف كارت المنتج: أول صورة من `images` بتملا الكارت، وأيقونة بديلة لما مفيش.
  Widget _cover(Map x) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final imgs = (x['images'] as List?) ?? const [];
    final fileId = imgs.isEmpty ? null : (imgs.first as num?)?.toInt();
    final fallback = Container(
      key: Key('ph_item_thumb_empty_$id'),
      color: AppColors.greenSoft,
      alignment: Alignment.center,
      child: Icon(Icons.medication_outlined, color: AppColors.green, size: 44),
    );
    if (id <= 0 || fileId == null) return fallback;
    return SquareImage(
      image: netImage(live.client.productImageUrl(id, fileId), cacheWidth: 640),
      key: Key('ph_item_thumb_$id'),
      width: double.infinity,
      height: double.infinity,
      errorBuilder: (_, __, ___) => Container(
        key: Key('ph_item_thumb_fallback_$id'),
        color: AppColors.greenSoft,
        alignment: Alignment.center,
        child: Icon(Icons.medication_outlined, color: AppColors.green, size: 44),
      ),
    );
  }

  /// كارت منتج في الشبكة: صورة كبيرة فوق، وبعدها الاسم والماركة والسعر،
  /// وعدّاد الكمية على نفس سطر السعر. الضغط على الكارت يفتح صفحة المنتج.
  /// سعر المنتج، أو null لو مش متسعّر (ساعتها بنقول «غير متاح»).
  int? _priceOf(Map x) => (x['price'] as num?)?.round();

  /// شريحة قسم أفقية بشكل التطبيق (مش شكل ويب): مدورة، أيقونة + اسم،
  /// والمختار برتقالي كامل بظل خفيف — نفس لغة شرايط أقسام المحل.
  Widget _catPill({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
    String? imageUrl,
  }) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? AppColors.orange : AppColors.card,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: selected ? AppColors.orange : AppColors.line),
              boxShadow: selected
                  ? const [BoxShadow(color: Color(0x33FF6B00), blurRadius: 12, offset: Offset(0, 4))]
                  : null,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (imageUrl != null)
                ClipOval(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: SquareImage(
                      image: netImage(imageUrl, cacheWidth: 80),
                      width: 20,
                      height: 20,
                      padding: EdgeInsets.zero,
                      radius: 20,
                      errorBuilder: (_, __, ___) => Icon(icon,
                          size: 16,
                          color: selected ? Colors.white : AppColors.orange),
                    ),
                  ),
                )
              else
                Icon(icon, size: 16, color: selected ? Colors.white : AppColors.orange),
              const SizedBox(width: 6),
              Text(label,
                  style: t(12.5,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink)),
            ]),
          ),
        ),
      ),
    );
  }

  /// كارت قسم في الشبكة (شكل مرجعي من المالك 8 ديسمبر 2026): صورة القسم لو
  /// موجودة، وإلا أيقونته، والاسم. مفيش سطر عدد منتجات (قرار المالك 8 ديسمبر).
  Widget _sectionCard({
    required Key key,
    required String label,
    required IconData icon,
    required double width,
    required bool selected,
    required VoidCallback onTap,
    String? imageUrl,
  }) =>
      PharmacySectionCard(
        cardKey: key,
        label: label,
        icon: icon,
        width: width,
        selected: selected,
        onTap: onTap,
        imageUrl: imageUrl,
      );

  Widget _productCard(Map x, double w) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final qty = _qty[id] ?? 0;
    final brand = '${x['brand'] ?? ''}'.trim();
    final price = _priceOf(x);
    // خط النظام الكبير بياكل مساحة: بنزوّد ارتفاع الكارت بمقدار التكبير
    // بدل ما المحتوى يعمل overflow.
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final cardH = 268 + ((scale - 1).clamp(0.0, 1.0) * 70);
    return SizedBox(
      width: w,
      height: cardH,
      child: AppCard(
        key: Key('ph_card_$id'),
        padding: EdgeInsets.zero,
        onTap: price == null ? null : () => _openDetails(x),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: _cover(x),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entityTitle(x),
                      style: titleSm,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  if (brand.isNotEmpty)
                    Text(brand,
                        style: caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: price == null
                            ? Text(tr('غير متاح'),
                                style: t(13,
                                    weight: FontWeight.w800,
                                    color: AppColors.muted))
                            : priceText(price,
                                size: 15, color: AppColors.orange),
                      ),
                      if (price != null) _qtyStepper(x, qty),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// عدّاد الكمية جوه الكارت: «+» لو الكمية صفر، و«- عدد +» لو اتضاف.
  Widget _qtyStepper(Map x, int qty) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    if (qty <= 0) {
      return Material(
        color: AppColors.orange,
        shape: const CircleBorder(),
        child: InkWell(
          key: Key('ph_qty_add_$id'),
          customBorder: const CircleBorder(),
          onTap: () => setState(() => _setQty(x, 1)),
          child: const SizedBox(
            width: 36,
            height: 36,
            child: Icon(Icons.add_outlined, size: 18, color: Colors.white),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _stepBtn(Key('ph_qty_rm_$id'), Icons.remove, () {
          setState(() => _setQty(x, qty - 1));
        }),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text('$qty',
              key: Key('ph_qty_$id'), style: t(13, weight: FontWeight.w800)),
        ),
        _stepBtn(Key('ph_qty_add_$id'), Icons.add,
            () => setState(() => _setQty(x, qty + 1))),
      ],
    );
  }

  Widget _stepBtn(Key key, IconData icon, VoidCallback onTap) => Material(
        color: AppColors.card,
        shape: CircleBorder(side: BorderSide(color: AppColors.line)),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 36,
            height: 36,
            child: Icon(icon, size: 16, color: AppColors.orange),
          ),
        ),
      );

  /// فتح صفحة تفاصيل المنتج، والكمية اللي ترجع منها بتتحط في الطلب.
  Future<void> _openDetails(Map x) async {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final q = await Navigator.of(context).push<int>(MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
              product: x,
              pharmacyId: widget.pharmacyId,
              pharmacyName: entityName(_ph).isEmpty ? widget.name : entityName(_ph),
              pharmacyAddress: '${_ph?['address'] ?? ''}',
              initialQty: _qtyOf(id),
            )));
    if (q == null || !mounted) return;
    setState(() => _setQty(x, q));
  }

  /// لوجو الصيدلية في هيدر الصفحة (task/pharmacy-image)؛ بيفضل null لو مفيش صورة.
  Widget? get _logoAction {
    final p = _ph;
    if (p == null) return null;
    final fid = (p['logo_file_id'] as num?)?.toInt();
    if (fid == null) return null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SquareImage(
        image: netImage(live.client.pharmacyImageUrl(widget.pharmacyId, fid),
            cacheWidth: 176),
        key: const Key('pharmacy_page_logo'),
        width: 44,
        height: 44,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final q = _search.text.trim();
    // أقسام الصيدلية: من مصفوفة categories في رد السيرفر (مرتبة بالـsort)،
    // وإلا من تصنيف المنتجات نفسها. القسم الفاضي مش بيظهر.
    final sections = buildPharmacySections(_ph, _items, categoryCounts: _catCounts, categoryRows: _catRows);
    final cats = [for (final s in sections) s.name];
    final items = _items
        .whereType<Map>()
        .where((x) =>
            (q.isEmpty || entityTitle(x).contains(q)) &&
            // _cat == 0 مش قسم: معناه «من غير فلتر» — قسم بـid صفر ما يفضّيش الشاشة أبدًا
            (_cat == null || _cat == 0 || (x['category_id'] as num?)?.toInt() == _cat))
        .toList();
    return PageScaffold(
      // نفس شريطين المطعم بالظبط: زر الطلب (لحد ما طلب السلة الواحدة يتبني)،
      // شريط السلة العايم، وشريط التنقل السفلي.
      floatingBottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // مدخل السلة الوحيد هو أيقونة السلة في شريط التنقل (زي المطاعم)،
          // والطلب كله بيتبعت من جوه السلة.
          AppNavBar(
            cart: CartModel.shared,
            onSearch: () => showAppSnack(context, 'دوّر في المنيو',
                icon: Icons.search_outlined),
          ),
        ],
      ),
      child: Column(children: [
        PageHeader(
          title: entityName(_ph).isEmpty ? widget.name : entityName(_ph),
          subtitle:
              '${_ph?['region_name'] ?? ''} • ${_ph?['address'] ?? ''}',
          action: _logoAction,
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.orange))
              : _error != null
                  ? _errorBox(_error!, _load)
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      TextField(
                        controller: _search,
                        style: t(14, weight: FontWeight.w700),
                        decoration: InputDecoration(hintText: tr('دوّر على منتج في الصيدلية')),
                        onChanged: (_) => setState(() {}),
                      ),
                      if (cats.isNotEmpty && _cat == null) ...[
                        const SizedBox(height: 18),
                        SectionHeader(title: tr('تسوق حسب الفئة')),
                        const SizedBox(height: 12),
                        LayoutBuilder(builder: (ctx, cs) {
                          const gap = 10.0;
                          final w = (cs.maxWidth - gap * 2) / 3;
                          return Wrap(spacing: gap, runSpacing: gap, children: [
                            _sectionCard(
                                key: const Key('ph_cat_all'),
                                label: tr('كل الأقسام'),
                                icon: Icons.apps_outlined,
                                width: w,
                                selected: _cat == null,
                                onTap: () { setState(() => _cat = null); _load(); }),
                            for (final s in sections)
                              _sectionCard(
                                  key: Key('ph_cat_${s.name}'),
                                  label: s.name,
                                  icon: s.icon,
                                  imageUrl: s.imageUrl,
                                  width: w,
                                  selected: _cat == s.id,
                                  onTap: () { setState(() => _cat = s.id > 0 ? s.id : null); _load(); }),
                          ]);
                        }),
                        const SizedBox(height: 16),
                      ],
                      if (_cat != null) ...[
                        const SizedBox(height: 12),
                        // جوه القسم: شريط أقسام أفقي بشكل التطبيق (زي شرايط أقسام
                        // المحل): شريحة مدورة بأيقونة القسم واسمه، والمختار برتقالي
                        // كامل بظل خفيف. التنقل من الشريط من غير رجوع للشبكة.
                        SizedBox(
                          height: 52,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
                            children: [
                              _catPill(
                                  key: const Key('ph_chip_all'),
                                  label: tr('كل الأقسام'),
                                  icon: Icons.apps_outlined,
                                  selected: false,
                                  onTap: () { setState(() => _cat = null); _load(); }),
                              for (final s in sections)
                                _catPill(
                                    key: Key('ph_chip_${s.name}'),
                                    label: s.name,
                                    icon: s.icon,
                                    imageUrl: s.imageUrl,
                                    selected: _cat == s.id,
                                    onTap: () { setState(() => _cat = s.id > 0 ? s.id : null); _load(); }),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        AppCard(child: Text(_cat != null ? 'مفيش منتجات في القسم ده' : 'مفيش منتجات منشورة للصيدلية دي دلوقتي', style: caption))
                      else
                        // شبكة مربعات كبيرة: اتنين جنب بعض بنفس أسلوب كروت السوق،
                        // والمنتج بيبان واضح في الصورة، والكمية على الكارت.
                        LayoutBuilder(builder: (ctx, cs) {
                          final w = (cs.maxWidth - 10) / 2;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final x in items.whereType<Map>())
                                _productCard(x, w),
                            ],
                          );
                        }),
                    ]),
        ),
        // مساحة تحت عشان الشرايط العايمة متغطّيش آخر منتج في الشبكة.
        const SizedBox(height: 170),
      ]),
    );
  }
}

/// «طلباتي من الصيدليات» (main: GET /api/my/product-orders + إلغاء قبل القبول).
class MyProductOrdersPage extends StatefulWidget {
  const MyProductOrdersPage({super.key, this.focusOrderId});
  /// الطلب اللي الشاشة اتفتحت عليه من إشعار: بننزل عليه ونبرزه.
  final int? focusOrderId;
  @override
  State<MyProductOrdersPage> createState() => _MyProductOrdersPageState();
}

class _MyProductOrdersPageState extends State<MyProductOrdersPage> {
  List _items = [];
  final GlobalKey _focusKey = GlobalKey();
  bool _focusLit = false;
  bool _focusChased = false;
  bool _loading = true;
  String? _error;

  AdaptivePoller? _poll;
  bool _lastOk = true;
  // مرحلة كل طلب زي ما شفناها آخر مرة: لما تتغير من السيرفر بنبرز الكارت.
  final Map<int, String> _seenStage = {};
  int? _litId;
  Timer? _litTimer;

  @override
  void initState() {
    super.initState();
    _load();
    // حالة الطلب بتتغير من السيرفر (الصيدلية قبلت/جهّزت/سلّمت): قراءة متكيّفة
    // كل ثانيتين، بتقف لما مفيش طلب لايف، وبتتباطأ بعد الأخطاء.
    _poll = AdaptivePoller(
      tick: () async {
        await _load();
        return _lastOk;
      },
      hasLive: _hasLiveOrder,
    )..start();
    // بوش السيرفر (الصيدلية قبلت/جهّزت): نوقّظ المؤقت حتى لو القايمة القديمة
    // فاضية أو خلصت.
    ordersTick.addListener(_onPush);
  }

  void _onPush() {
    if (!mounted) return;
    _poll?.kick();
    _load();
  }

  @override
  void dispose() {
    ordersTick.removeListener(_onPush);
    _poll?.dispose();
    _litTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; }); // إعادة المحاولة تبان: مؤشر + الخطأ بيتمسح
    try {
      final r = await live.client.myProductOrders();
      if (!mounted) return;
      final changed = <int>[];
      for (final o in r.whereType<Map>()) {
        final id = (o['id'] as num?)?.toInt();
        final st = '${o['status']}';
        if (id == null) continue;
        final before = _seenStage[id];
        if (before != null && before != st) changed.add(id);
        _seenStage[id] = st;
      }
      setState(() {
        _items = r;
        _loading = false;
        _error = null;
        if (changed.isNotEmpty) _litId = changed.last;
      });
      _lastOk = true;
      // البيانات دي طازة: القرار منها (البوش بيكسب المؤقت من _onPush).
      if (_hasLiveOrder()) _poll?.kick();
      if (changed.isNotEmpty) {
        _litTimer?.cancel();
        _litTimer = Timer(const Duration(milliseconds: 2500), () {
          if (mounted) setState(() => _litId = null);
        });
      }
      _ensureFocus();
    } catch (e) {
      _lastOk = false;
      if (!mounted) return;
      setState(() { _loading = false; _error = _errText(e); });
    }
  }

  static const _labels = {
    'new': 'بانتظار رد الصيدلية',
    'accepted': 'الصيدلية قبلت',
    'ready': 'جاهز للتوصيل',
    'rejected': 'مرفوض',
    'cancelled': 'ملغي',
    'delivering': 'في التوصيل',
    'completed': 'اتسلّم',
  };

  static const _liveStages = {'new', 'accepted', 'ready', 'delivering'};

  /// فيه طلب منتجات لسه في مرحلة شغالة؟ لو لأ المؤقت بيقف.
  bool _hasLiveOrder() =>
      _items.whereType<Map>().any((o) => _liveStages.contains('${o['status']}'));

  /// لو الطلب المستهدف مش في أول رد: نعيد القراءة 4 مرات بفاصل ثانية.
  Future<void> _ensureFocus() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0 || _focusChased) return;
    _focusChased = true;
    for (var i = 0; i < 4; i++) {
      final known = _items.whereType<Map>().any((o) => (o['id'] as num?)?.toInt() == id);
      if (known) {
        await _revealFocus(id);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      try {
        final r = await live.client.myProductOrders();
        if (!mounted) return;
        setState(() => _items = r);
      } catch (_) {
        return;
      }
    }
  }

  /// نزول على كارت الطلب وإبرازه مؤقتًا (نفس نمط «طلباتي» والكورييه).
  Future<void> _revealFocus(int id) async {
    if (!mounted) return;
    setState(() => _focusLit = true);
    BuildContext? ctx = _focusKey.currentContext;
    for (var i = 0; i < 6 && ctx == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      ctx = _focusKey.currentContext;
    }
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 300), alignment: 0.2);
    }
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    if (mounted) setState(() => _focusLit = false);
  }

  Widget _focusWrapId(int id, Widget child) {
    final isFocus = widget.focusOrderId == id;
    final isStageLit = _litId == id;
    if (!isFocus && !isStageLit) return child;
    return KeyedSubtree(
      key: isFocus ? _focusKey : null,
      child: Container(
        key: isStageLit
            ? const Key('product_order_stage_lit')
            : const Key('product_order_focus_card'),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: (isStageLit || (isFocus && _focusLit))
                  ? AppColors.orange
                  : Colors.transparent,
              width: 2),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: Column(children: [
        const PageHeader(title: 'طلباتي من الصيدليات', subtitle: 'طلبات المنتجات اللي بعتها للصيدليات'),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.orange))
              : _error != null
                  ? _errorBox(_error!, _load)
                  : _items.isEmpty
                      ? Center(child: Text('مفيش طلبات من صيدليات لسه', style: caption))
                      // cacheExtent واسع: عشان الكارت المستهدف (من إشعار) يتبني
                      // حتى لو تحت في القايمة، فيقدر ensureVisible يوصله.
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          cacheExtent: 4000,
                          children: [
                          // الصيدلية لما تقبل الطلب بيتحول لطلب توصيل (main) فبيخرج من
                          // القائمة دي ويظهر في «طلباتي» — اللينك ده يمنع الطلب يضيع
                          // من قدام العميل بعد القبول.
                          AppCard(
                            key: const Key('product_orders_track_hint'),
                            child: Row(children: [
                              const Icon(Icons.local_shipping_outlined, size: 20, color: AppColors.orange),
                              const SizedBox(width: 8),
                              Expanded(child: Text('الطلب المقبول بيتحول لطلب توصيل — تابعه من «طلباتي».', style: caption)),
                              TextButton(
                                key: const Key('product_orders_track_btn'),
                                onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage())),
                                child: Text('طلباتي', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          for (final o in _items.whereType<Map>()) ...[
                            _focusWrapId((o['id'] as num?)?.toInt() ?? 0, AppCard(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(trArgs('طلب #{0}', [o['id']]), style: bodyBold)),
                                  Text(_labels['${o['status']}'] ?? '${o['status']}', style: caption),
                                ]),
                                const SizedBox(height: 4),
                                Text(trArgs('{0} • {1} ج', [o['pharmacy'] ?? '', ((o['items_total'] as num?) ?? 0).round()]), style: caption),
                                if ('${o['status']}' == 'new')
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton(
                                      onPressed: () async {
                                        try {
                                          await live.client.cancelProductOrder((o['id'] as num).toInt());
                                        } catch (e) {
                                          if (context.mounted) showAppSnack(context, _errText(e));
                                        }
                                        _load();
                                      },
                                      child: Text('إلغاء الطلب', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                                    ),
                                  ),
                              ]),
                            )),
                            const SizedBox(height: 8),
                          ],
                        ]),
        ),
      ]),
    );
  }
}

/// كارت قسم في شبكة أقسام الصيدلية — ودجت مستقل عشان ينرندر لوحده في المعاينة.
/// الارتفاع مرن: بيكبر مع تكبير خط النظام، والمحتوى جواه Flexible + ellipsis
/// عشان مفيش overflow على الشاشات الصغيرة (320) ولا مع خط 1.3.
class PharmacySectionCard extends StatelessWidget {
  final Key cardKey;
  final String label;
  final IconData icon;
  final double width;
  final bool selected;
  final VoidCallback onTap;
  final String? imageUrl;
  const PharmacySectionCard({
    super.key,
    required this.cardKey,
    required this.label,
    required this.icon,
    required this.width,
    required this.selected,
    required this.onTap,
    this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1.0);
    final extra = (scale - 1).clamp(0.0, 1.0) * 40;
    final h = width * 0.94 + extra;
    final imgH = (width * 0.38).clamp(24.0, 64.0);
    return SizedBox(
      width: width,
      height: h,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: cardKey,
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? AppColors.navy : AppColors.card,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: selected ? AppColors.navy : AppColors.line),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // صورة القسم لو موجودة (cover مع قص من الجناب)، وأيقونته لو مفيش.
                if (imageUrl != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: width - 16,
                      height: imgH,
                      child: SquareImage(
                        image: netImage(imageUrl!, cacheWidth: 320),
                        width: width - 16,
                        height: imgH,
                        padding: EdgeInsets.zero,
                        radius: 12,
                        errorBuilder: (_, __, ___) => Icon(icon,
                            size: 24,
                            color: selected ? Colors.white : AppColors.orange),
                      ),
                    ),
                  )
                else
                  Icon(icon, size: 24, color: selected ? Colors.white : AppColors.orange),
                const SizedBox(height: 4),
                // الاسم بيلف لحد 3 سطور (خط النظام الكبير محتاجها)، ولو لسه
                // أطول بيتصغّر لين ما يدخل
                // بدل ما يتقصّ بنقط (قرار المالك 8 ديسمبر: مفيش سطر عدد، والاسم
                // مايتقصّش).
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: width - 12,
                      child: Text(label,
                          style: t(11.5,
                              weight: FontWeight.w800,
                              color: selected ? Colors.white : AppColors.ink),
                          textAlign: TextAlign.center,
                          maxLines: 3),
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
}
