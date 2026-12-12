import 'dart:async';

import 'package:laqino_api/laqino_api.dart' as api;

import '../ui.dart';
import '../photo_viewer.dart';
import '../cart_bar.dart';
import '../app_nav_bar.dart';
import 'region.dart';
import 'item_options_sheet_v2.dart';
import '../cart.dart';
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import '../region_badge.dart';

/// Screen 3a — Restaurants list tab.
class RestaurantsTab extends StatefulWidget {
  final CartModel cart;
  const RestaurantsTab({super.key, required this.cart});

  @override
  State<RestaurantsTab> createState() => _RestaurantsTabState();
}

/// الوصول السريع في الرئيسية بيزوّدها عشان التاب يرجع لشريحة «الكل».
final ValueNotifier<int> restaurantsChipReset = ValueNotifier<int>(0);

class _RestaurantsTabState extends State<RestaurantsTab> {
  void _resetChip() {
    if (mounted) setState(() => _sel = '');
  }

  @override
  void initState() {
    super.initState();
    restaurantsChipReset.addListener(_resetChip);
    // التاب بيحمّل المحلات بنفسه لو فاضية، مش بيفترض إن الرئيسية أو الدخول حمّلوها.
    // أول فتح للتاب: بنحاول نحل المنطقة فورًا (force) — نفس سبب تاب المعامل:
    // المنطقة لو مش متحلّة السيرفر بيرجع /api/shops فاضي.
    if (live.browsing && restaurants.isEmpty && !live.shopsLoading) {
      // من غير force: حل المنطقة بياخد لحد 8 ثواني ومش بيغيّر الفلتر — القايمة بتترسم فورًا
      _load();
    }
  }

  /// [retry] محاولة تانية واحدة لو الشبكة قطعت — بعدها بنعرض رسالة واضحة بدل تاب فاضي.
  /// مفيش forceRegion: حل المنطقة بياخد لحد 8 ثواني ومش بيغيّر الفلتر، فالتاب بيرسم فورًا.
  Future<void> _load({bool retry = true}) async {
    try {
      await live.loadShops();
    } catch (_) {
      if (!retry) return;
      try {
        await live.loadShops();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    restaurantsChipReset.removeListener(_resetChip);
    super.dispose();
  }

  String _chip = 'الكل';
  String _sort = 'الكل';
  static const _demoChips = ['الكل', 'بيتزا', 'برجر', 'مشويات', 'فطير', 'حلويات'];
  // وضع متصل: أنواع المحلات الحقيقية من السيرفر بدل الأنواع الثابتة.
  // شريط فلتر بالأنواع: «الكل» + نوع نوع بالـid. مفيش أي ربط باسم أو سلَج نوع معيّن،
  // فأي تصنيف جديد يتضاف من الإدارة بيظهر كشريحة ويفلتر من غير أي كود جديد.
  /// '' = الافتراضي: نوع التاب نفسه (مطاعم في تاب المطاعم). أي قيمة = اختيار
  /// المستخدم من الشريط (all | type:<id>).
  String _sel = '';
  /// نوع التاب نفسه: بنفتح عليه افتراضي عشان التاب ما يفتحش على كل الأنواع مخلوطة.
  String get _tabTypeKey {
    for (final ty in live.shopTypeList) {
      if ('${ty['slug'] ?? ''}' == 'restaurants' && ty['id'] is num) {
        return 'type:${(ty['id'] as num).toInt()}';
      }
    }
    return 'all';
  }

  /// الاختيار الفعلي: لو المستخدم لمس الشريط نستخدم اختياره، وإلا الافتراضي —
  /// ولو النوع الافتراضي مش موجود في القايمة الحالية نرجع لـ«الكل» بدل قايمة فاضية.
  String get _selNow {
    if (_sel.isNotEmpty) return _sel;
    final def = _tabTypeKey;
    return _barChips.any((c) => c.key == def) ? def : 'all';
  }
  /// الشريط بيظهر لما يكون فيه أكتر من نوع واحد فعليًا في النتايج، أو لما
  /// النتايج تبقى فاضية خالص: الشرائح تفضل فوق الحالة الفاضية عشان العميل
  /// يقدر يبدّل القسم بدل ما يعلق على قسم فاضي.
  bool get _bar {
    if (!live.browsing) return false;
    final ids = <int>{for (final r in restaurants) r.typeId};
    if (ids.length > 1) return true;
    return ids.isEmpty && live.shopTypeList.length > 1;
  }
  bool _inSel(Restaurant r) {
    final sel = _selNow;
    if (!_bar || sel == 'all') return true;
    return 'type:${r.typeId}' == sel;
  }
  List<({String key, String label})> get _barChips {
    final byId = <int, String>{
      for (final ty in live.shopTypeList)
        if (ty['id'] is num) (ty['id'] as num).toInt(): entityName(ty)
    };
    final names = <int, String>{for (final r in restaurants) r.typeId: r.type};
    final ids = <int>[];
    for (final r in restaurants) {
      if (!ids.contains(r.typeId)) ids.add(r.typeId);
    }
    // مفيش نتايج خالص: الأنواع من السيرفر (نفس شرائح الأقسام) بدل شريط مختفي.
    if (ids.isEmpty) {
      for (final ty in live.shopTypeList) {
        final id = ty['id'] is num ? (ty['id'] as num).toInt() : null;
        if (id != null && !ids.contains(id)) ids.add(id);
      }
    }
    return [
      (key: 'all', label: 'الكل'),
      for (final id in ids)
        if ((byId[id] ?? names[id] ?? '').isNotEmpty)
          (key: 'type:$id', label: byId[id] ?? names[id] ?? ''),
    ];
  }
  List<String> get chips => _demoChips;
  // Server fields only — no rating, no delivery time, no fee to sort by.
  static const sorts = ['الكل', 'المفتوح أولًا', 'الأكثر أصنافًا', 'أبجديًا'];

  List<Restaurant> get _list {
    final base = live.browsing ? restaurants.where(_inSel).toList() : restaurants;
    var list = (live.browsing || _chip == 'الكل')
        ? List<Restaurant>.from(base)
        : base.where((r) => r.type.contains(_chip) || r.name.contains(_chip)).toList();
    switch (_sort) {
      case 'المفتوح أولًا':
        list.sort((a, b) => (b.open ? 1 : 0).compareTo(a.open ? 1 : 0));
      case 'الأكثر أصنافًا':
        list.sort((a, b) => b.itemCount.compareTo(a.itemCount));
      case 'أبجديًا':
        list.sort((a, b) => a.name.compareTo(b.name));
    }
    return list;
  }

  void _openFilterSheet() {
    var picked = _sort;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('فلترة المطاعم', style: titleLg),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: picked,
                onChanged: (v) => setSheetState(() => picked = v!),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: sorts
                      .map((s) => RadioListTile<String>(
                            value: s,
                            title: Text(s, style: bodyBold),
                            activeColor: AppColors.orange,
                            contentPadding: EdgeInsets.zero,
                          ))
                      .toList(),
                ),
              ),
              const SizedBox(height: 12),
              OrangeButton(
                label: 'تطبيق الفلترة',
                icon: Icons.tune_outlined,
                onTap: () {
                  setState(() => _sort = picked);
                  Navigator.of(sheetCtx).pop();
                  showAppSnack(context, trArgs('تم تطبيق الفلترة: {0}', [picked]),
                      icon: Icons.tune_outlined);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return ListenableBuilder(
      listenable: live,
      builder: (context, _) => _buildTab(context),
    );
  }

  Widget _buildTab(BuildContext context) {
    final list = _list;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 52, 16, 20),
          decoration: BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(24),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('المحلات',
                  style: t(22, weight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 4),
              Text('أكل بيتي ومطاعم من منطقتك',
                  style: t(13, weight: FontWeight.w600, color: Colors.white70)),
              const SizedBox(height: 14),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => showAppSnack(context, 'اكتب اسم مطعم أو أكلة',
                      icon: Icons.search_outlined),
                  borderRadius: BorderRadius.circular(12),
                  child: Ink(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text('دوّر على مطعم أو أكلة...',
                                style: t(13, color: AppColors.muted))),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 40,
          child: Row(
            children: [
              // Category chips are static demo categories (the server has no
              // shop categories): hidden in live mode. The sort button stays —
              // its sorts work on live server fields (open, itemCount, name).
              if (!live.browsing)
              Expanded(
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: chips.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) {
                    final selected = _chip == chips[i];
                    return ChoiceChip(
                      label: Text(chips[i],
                          style: t(13,
                              weight: FontWeight.w700,
                              color: selected
                                  ? Colors.white
                                  : AppColors.ink)),
                      selected: selected,
                      showCheckmark: false,
                      selectedColor: AppColors.orange,
                      backgroundColor: AppColors.card,
                      side: BorderSide(
                          color: selected
                              ? AppColors.orange
                              : AppColors.line),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20)),
                      onSelected: (_) => setState(() => _chip = chips[i]),
                    );
                  },
                ),
              ),
              if (live.browsing && _bar)
                Expanded(
                  child: ListView.separated(
                    key: const Key('shop_type_bar'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _barChips.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final c = _barChips[i];
                      final selected = _selNow == c.key;
                      return ChoiceChip(
                        key: Key('shop_chip_${c.key}'),
                        label: Text(c.label, style: t(13, weight: FontWeight.w700, color: selected ? Colors.white : AppColors.ink)),
                        selected: selected,
                        showCheckmark: false,
                        selectedColor: AppColors.orange,
                        backgroundColor: AppColors.card,
                        side: BorderSide(color: selected ? AppColors.orange : AppColors.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                        onSelected: (_) => setState(() => _sel = c.key),
                      );
                    },
                  ),
                ),
              const SizedBox(width: 4),
              FilledButton.tonalIcon(
                onPressed: _openFilterSheet,
                icon: const Icon(Icons.tune_outlined, size: 18),
                label:
                    Text('فلترة', style: t(13, weight: FontWeight.w700)),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20)),
                ),
              ),
              const SizedBox(width: 16),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: (list.isEmpty && live.browsing && live.shopsLoading)
              ? const Center(
                  key: Key('shops_loading'),
                  child: CircularProgressIndicator())
              : (list.isEmpty && live.browsing && live.shopsFailed)
              ? Center(
                  key: const Key('shops_error'),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('تعذّر تحميل المحلات', style: bodyBold),
                    const SizedBox(height: 8),
                    TextButton(
                        key: const Key('shops_retry'),
                        onPressed: _load,
                        child: Text('إعادة المحاولة',
                            style: t(13,
                                weight: FontWeight.w800,
                                color: AppColors.orange))),
                  ]))
              : list.isEmpty && live.browsing && live.shopsNeedRegion
              ? Center(
                  key: const Key('shops_need_region'),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on_outlined,
                            size: 44, color: AppColors.orange),
                        const SizedBox(height: 8),
                        Text('محتاجين منطقتك عشان نعرض المحلات القريبة منك',
                            style: bodyBold, textAlign: TextAlign.center),
                        const SizedBox(height: 10),
                        TextButton(
                          key: const Key('shops_need_region_btn'),
                          onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => RegionScreen(
                                        changeMode: true,
                                        onSaved: () {
                                          Navigator.of(context).maybePop();
                                          // من غير force: حل المنطقة بياخد لحد 8 ثواني ومش بيغيّر الفلتر — القايمة بتترسم فورًا
      _load();
                                        },
                                        onUnauthorized: () =>
                                            Navigator.of(context).maybePop(),
                                      ))),
                          child: Text('اختار منطقتك',
                              style: t(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ],
                    ),
                  ),
                )
              : list.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.restaurant_menu_outlined,
                          size: 48, color: AppColors.muted),
                      const SizedBox(height: 8),
                      Text('مفيش مطاعم في القسم ده دلوقتي',
                          style: bodyBold,
                          textAlign: TextAlign.center,
                          key: const Key('shops_empty_state')),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (_, i) {
                    final r = list[i];
                    return AppCard(
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                              builder: (_) => RestaurantPage(
                                  cart: widget.cart, restaurant: r))),
                      child: Row(
                        children: [
                          FoodPhoto(
                              asset: r.coverImage,
                              seed: r.name,
                              icon: r.icon,
                              iconSize: 30,
                              height: 64,
                              width: 64),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                        child: Text(r.name, style: titleSm)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: r.open
                                            ? AppColors.greenSoft
                                            : AppColors.line,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                          r.open ? 'مفتوح الآن' : 'مغلق',
                                          style: t(10,
                                              weight: FontWeight.w800,
                                              color: r.open
                                                  ? AppColors.green
                                                  : AppColors.muted)),
                                    ),
                                  ],
                                ),
                                Text(r.type, style: caption),
                                if (r.outOfRegion &&
                                    (r.outOfRegionName ?? '').isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: RegionBadge(
                                        name: r.outOfRegionName!,
                                        compact: true),
                                  ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    StatPill(
                                        icon: Icons.location_on_outlined,
                                        value: r.region,
                                        color: AppColors.navy2),
                                    const SizedBox(width: 6),
                                    StatPill(
                                        icon: Icons.restaurant_menu_outlined,
                                        value: trArgs('{0} صنف', [r.itemCount]),
                                        color: AppColors.orange),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// Pinned header delegate for the sliver menu chips row.
class _StickyChipsDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  const _StickyChipsDelegate(this.child);

  @override
  double get minExtent => 52;
  @override
  double get maxExtent => 52;

  @override
  Widget build(
      BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(color: AppColors.bg, child: child);
  }

  @override
  // الشرايط بتتبني من حالة الصفحة (_cat)، فلازم الهيدر يتحدّث لما الاختيار
  // يتغيّر — كان false فالشرايط بتفضل على اختيارها القديم للأبد.
  bool shouldRebuild(covariant _StickyChipsDelegate oldDelegate) =>
      oldDelegate.child != child;
}

/// اختيار الاختيارات (لو الصنف عنده) وبعدين إضافة للسلة.
/// `groups` فاضية = إضافة مباشرة من غير شيت. مفيش أي شرط على نوع المحل:
/// نفس المسار لكل الأنواع اللي بتبيع أصناف بمنيو (مطعم/سوبر ماركت/غيرها).
/// بيرجع true لو الصنف اتضاف فعلًا.
@visibleForTesting
Future<bool> chooseAndAddMenuItem(
    BuildContext context, MenuItem m, CartModel cart, Restaurant shop) async {
  if (m.groups.isEmpty) {
    cart.add(m, shop: shop.name, shopId: shop.id);
    return true;
  }
  final pick = await showItemOptionsSheetV2(context, m);
  if (pick == null) return false;
  cart.add(m,
      shop: shop.name,
      shopId: shop.id,
      optionIds: pick.ids,
      extra: pick.extra,
      optionsLabel: pick.label);
  return true;
}

/// Screen 3b — Restaurant menu page, rebuilt to the owner's reference:
/// full-bleed photo hero, logo tile overlapping the hero's bottom edge,
/// open/closed badge, info chips (status + region + item count),
/// icon category chips (بيتزا selected orange), item cards with the
/// photo on the left and an overlapping "+" button, floating navy pill bar.
class RestaurantPage extends StatefulWidget {
  final CartModel cart;
  final Restaurant restaurant;
  const RestaurantPage(
      {super.key, required this.cart, required this.restaurant});

  /// للاختبارات فقط — في الإنتاج بيفضل null وبيتنادى السيرفر الحقيقي.
  static MenuLoader? debugMenuLoader;

  @override
  State<RestaurantPage> createState() => _RestaurantPageState();
}

/// محمّل منيو قابل للحقن: الاختبارات بتحلّه محل نداء السيرفر.
typedef MenuLoader = Future<
        ({List<api.MenuCategory> categories, List<MenuItem> items})> Function(
    int shopId, {int? categoryId, String q});

class _RestaurantPageState extends State<RestaurantPage> {

  List<MenuItem>? _liveMenu;
  Map? _prof; // main: GET /shops/<id>/profile (بيانات المحل الحالية)
  // أقسام المنيو الحقيقية من السيرفر، والاختيار الحالي (0 = الكل)، والبحث.
  List<({int id, String label})> _cats = const [];
  int _cat = 0;
  /// فيه صنف واحد على الأقل من غير قسم (categoryId=0): بنعرض شريحة «بدون قسم».
  /// بتتحسب بس لما بنحمّل كل الأصناف (قسم 0 أو -1) عشان ما تختفيش لما نختار قسم.
  bool _hasUncat = false;
  String _q = '';
  bool _menuLoading = false;
  bool _menuFailed = false; // فشل تحميل المنيو (شبكة أو سيرفر)
  bool _shopMissing = false; // 404: المحل نفسه مش موجود
  final TextEditingController _searchCtl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _searchTimer;

  @override
  void initState() {
    super.initState();
    if (live.browsing && widget.restaurant.id > 0) {
      live.client.shopProfile(widget.restaurant.id).then((p) {
        if (mounted) setState(() => _prof = p);
      }).catchError((_) {});
      _loadMenu();
    }
  }

  /// المنيو من السيرفر بس — مفيش منيو تجريبي في التطبيق.
  List<MenuItem> get _menu => _liveMenu ?? const <MenuItem>[];

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// تحميل المنيو من السيرفر: الأقسام + الأصناف، مع فلترة بالقسم وبكلمة
  /// البحث (السيرفر هو اللي بيفلتر بـcategory_id و q زي الويب).
  int _menuSeq = 0;

  Future<void> _loadMenu({int? categoryId, String? q}) async {
    final seq = ++_menuSeq;
    final cat = categoryId ?? _cat;
    final query = q ?? _q;
    setState(() => _menuLoading = true);
    try {
      final loader = RestaurantPage.debugMenuLoader;
      // -1 = «بدون قسم»: مفيش category_id للسيرفر، بنجيب الكل ونفلتر محليًا
      // (نفس سلوك الويب في shops.js) عشان الصنف من غير قسم ما يختفيش.
      final serverCat = cat > 0 ? cat : null;
      final r = loader == null
          ? await live.menuWithCats(widget.restaurant.id,
              categoryId: serverCat, q: query)
          : await loader(widget.restaurant.id,
              categoryId: serverCat, q: query);
      if (!mounted || seq != _menuSeq) return;
      var items = _filterByQuery(r.items, query);
      if (cat < 0) {
        items = [for (final m in items) if (m.categoryId == 0) m];
      }
      setState(() {
        _liveMenu = items;
        _cats = [for (final c in r.categories) (id: c.id, label: c.name)];
        if (cat <= 0) _hasUncat = r.items.any((m) => m.categoryId == 0);
        _menuLoading = false;
        _menuFailed = false;
        _shopMissing = false;
      });
    } catch (e) {
      if (!mounted || seq != _menuSeq) return;
      // 404 = المحل نفسه مش موجود، وده بيتمييز بنوع الاستثناء وحالته مش بنص
      // الرسالة (النص بيتغيّر مع الترجمة).
      final missing = e is api.ApiError && e.status == 404;
      setState(() {
        _menuLoading = false;
        _menuFailed = true;
        _shopMissing = missing;
      });
    }
  }

  /// فلترة البحث محليًا على العربي والإنجليزي مع بعض. السيرفر بيفلتر العربي
  /// (q)، والإنجليزي مش بيفلتره (q=Margherita بيرجّع صفر) فبنتولاه هنا.
  List<MenuItem> _filterByQuery(List<MenuItem> items, String q) {
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return items;
    return [
      for (final m in items)
        if (m.name.toLowerCase().contains(s) ||
            (m.nameAr ?? '').toLowerCase().contains(s) ||
            (m.nameEn ?? '').toLowerCase().contains(s) ||
            m.description.toLowerCase().contains(s))
          m
    ];
  }

  /// بحث المنيو: debounce ٣٥٠ مللي وبعدها نداء واحد للسيرفر.
  void _onSearchChanged(String value) {
    setState(() => _q = value);
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _loadMenu(q: value);
    });
  }

  void _pickCategory(int id) {
    if (_cat == id) return;
    setState(() => _cat = id);
    _loadMenu(categoryId: id);
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) {
    return IconButton(
      icon: Icon(icon, size: 20),
      color: Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: AppColors.card.withValues(alpha: 0.25),
        shape: const CircleBorder(),
      ),
      onPressed: onTap,
    );
  }

  Widget _infoChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: AppColors.isDark ? AppColors.bg : AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: accentOnCard(color)),
          const SizedBox(width: 4),
          Text(label, style: t(12, weight: FontWeight.w700)),
        ],
      ),
    );
  }

  /// شرايط أقسام المنيو من السيرفر: «الكل» + الأقسام، والاختيار بيفلتر
  /// من السيرفر بـcategory_id.
  Widget _liveChipRow() {
    final items = <({int id, String label})>[
      (id: 0, label: 'الكل'),
      ..._cats,
      if (_hasUncat) (id: -1, label: 'بدون قسم'),
    ];
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final it = items[i];
        final selected = _cat == it.id;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: Key('menu_cat_${it.id}'),
            onTap: () => _pickCategory(it.id),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? AppColors.orange : AppColors.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: selected ? AppColors.orange : AppColors.line),
              ),
              child: Text(it.label,
                  style: t(13,
                      weight: FontWeight.w700,
                      color: selected ? Colors.white : AppColors.ink)),
            ),
          ),
        );
      },
    );
  }

  /// صنف بخيارات: شيت الاختيار الأول (إلزامي/إضافات). صنف عادي: يتضاف علطول.
  Future<void> _addItem(MenuItem m) async {
    // إضافة للسلة فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء قبل ما يتبنى طلب.
    if (!requireLogin(context, action: tr('الإضافة للسلة'))) return;
    // C1-01: محل مقفول ماياخدش أصناف في السلة — الرسالة بتظهر من أول خطوة
    // بدل ما العميل يكمل للدفع ويترفض 409 في الآخر.
    if (!widget.restaurant.open) {
      showAppSnack(
          context,
          trArgs('المحل «{0}» مقفول حاليًا — مش بياخد طلبات دلوقتي.', [
            widget.restaurant.name
          ]),
          icon: Icons.storefront_outlined);
      return;
    }
    final added = await chooseAndAddMenuItem(context, m, widget.cart, widget.restaurant);
    if (!added || !mounted) return;
    showAppSnack(context, trArgs('تمت إضافة {0} للسلة', [m.displayName]), icon: Icons.shopping_cart_outlined);
  }

  /// Orange "+" circle overlapping the photo's bottom edge (or the
  /// quantity stepper once the item is in the cart).
  Widget _addControl(MenuItem m) {
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (_, __) {
        final qty = widget.cart.qtyOf(m.name, shopId: widget.restaurant.id, itemId: m.id);
        if (qty == 0) {
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _addItem(m),
              borderRadius: BorderRadius.circular(17),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.card, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.orange.withValues(alpha: 0.4),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: const Icon(Icons.add_outlined,
                    color: Colors.white, size: 20),
              ),
            ),
          );
        }
        return Container(
          height: 34,
          decoration: BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.circular(17),
            border:
                Border.all(color: AppColors.orange.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                icon: const Icon(Icons.add_outlined, size: 16),
                color: AppColors.orange,
                onPressed: () => _addItem(m),
                constraints:
                    const BoxConstraints(minWidth: 28, minHeight: 34),
                padding: EdgeInsets.zero,
              ),
              Text('$qty', style: t(13, weight: FontWeight.w800)),
              IconButton(
                icon: const Icon(Icons.remove_outlined, size: 16),
                color: AppColors.orange,
                onPressed: () => widget.cart.decItem(m.name, shopId: widget.restaurant.id, itemId: m.id),
                constraints:
                    const BoxConstraints(minWidth: 28, minHeight: 34),
                padding: EdgeInsets.zero,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _pillBar() => AppNavBar(
        cart: widget.cart,
        onSearch: () => _searchFocus.requestFocus(),
      );

  Widget _cartBar() => CartBar(cart: widget.cart);

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final r0 = widget.restaurant;
    final pf = _prof;
    final r = pf == null
        ? r0
        : Restaurant((entityName(pf).isEmpty ? r0.name : entityName(pf)), (pickName(pf, 'type_name').isEmpty ? r0.type : pickName(pf, 'type_name')), (pickName(pf, 'region_name').isEmpty ? r0.region : pickName(pf, 'region_name')),
            '${pf['address'] ?? r0.address}', r0.itemCount, r0.icon, r0.from, r0.to,
            open: pf['is_open'] == true, coverImage: r0.coverImage, id: r0.id,
            // شارة «من <المنطقة>» بتفضل موجودة على صفحة المحل
            outOfRegion: pf['out_of_region'] == true ||
                pf['out_of_region'] == 1 ||
                r0.outOfRegion,
            // اسما المحل بلغتين عشان الشاشة تتعرب بعد تبديل اللغة.
            nameAr: pf['name_ar'] as String?,
            nameEn: pf['name_en'] as String?,
            // الاسم بلغة الواجهة (كان بيقرا region_name الخام، فالكارت كان
            // بيبقى بلغتين بعد تغيير اللغة).
            outOfRegionName: pickName(pf, 'region_name').isEmpty
                ? (r0.outOfRegionName ?? '')
                : pickName(pf, 'region_name'));
    return PageScaffold(
      floatingBottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _cartBar(),
          const SizedBox(height: 12),
          _pillBar(),
        ],
      ),
      child: CustomScrollView(
        slivers: [
          // Photo hero.
          SliverAppBar(
            pinned: true,
            expandedHeight: 280,
            backgroundColor: AppColors.navy,
            // هدف اللمس 48×48 زي سهم «إعلاناتي» (lib/page.dart:67):
            // Padding(8) جوه مقاس 56 كان بيصغّر الزرار لـ40×40.
            leading: Center(
              child: SizedBox(
                width: 48,
                height: 48,
                child: _circleBtn(Icons.arrow_back_outlined,
                    () => Navigator.of(context).maybePop()),
              ),
            ),
            actions: [
              _circleBtn(Icons.search_outlined,
                  () => _searchFocus.requestFocus()),
              _circleBtn(Icons.share_outlined,
                  () => showAppSnack(context, trArgs('تم نسخ رابط {0}', [r.name]),
                      icon: Icons.share_outlined)),
              const SizedBox(width: 8),
            ],
            // اسم المحل ممكن يبقى طويل («الإيمان للمخبوزات الفلاحي والاكل
            // البيتي»): سطرين بخط أصغر، والنقط على آخر سطر بس.
            title: Text(r.displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t(16, weight: FontWeight.w800, color: Colors.white)),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (r.coverImage != null)
                    netOrAsset(r.coverImage!)
                  else
                    WarmVisual(
                        seed: r.name,
                        icon: r.icon,
                        iconSize: 110,
                        centerIcon: false,
                        radius: BorderRadius.zero),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withValues(alpha: 0.10),
                          Colors.black.withValues(alpha: 0.45),
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  // Logo tile (bottom-right) + green badge (bottom-left).
                  // NOTE: they must live INSIDE the hero — a sliver clips
                  // anything positioned above its own box, so a negative
                  // offset in the sliver below gets cut off.
                  Positioned(
                    bottom: 12,
                    right: 16,
                    child: Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        color: AppColors.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.line),
                        boxShadow: [
                          BoxShadow(
                            color: (AppColors.isDark ? Colors.black : AppColors.navy).withValues(alpha: 0.25),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: r.coverImage != null
                            ? netOrAsset(r.coverImage!)
                            : Icon(r.icon,
                                color: AppColors.orange, size: 36),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 20,
                    left: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color:
                            r.open ? AppColors.green : AppColors.muted,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                                color: AppColors.card,
                                shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(r.open ? 'مفتوح الآن' : 'مغلق حاليًا',
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Name + info chips.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.displayName, style: t(22, weight: FontWeight.w900)),
                  if (r.outOfRegion && (r.outOfRegionName ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: RegionBadge(name: r.outOfRegionName!),
                    ),
                  const SizedBox(height: 2),
                  Text('${r.type} • ${r.address}',
                      style: t(13,
                          weight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _infoChip(
                          r.open
                              ? Icons.check_circle_outlined
                              : Icons.schedule_outlined,
                          r.open ? 'مفتوح الآن' : 'مغلق حاليًا',
                          r.open ? AppColors.green : AppColors.muted),
                      const SizedBox(width: 8),
                      _infoChip(Icons.location_on_outlined, r.region,
                          AppColors.navy2),
                      const SizedBox(width: 8),
                      _infoChip(Icons.restaurant_menu_outlined,
                          trArgs('{0} صنف', [r.itemCount]), AppColors.orange),
                    ],
                  ),
                  // C1-01: المحل الجديد بيتولد مقفول لحد ما صاحبه يفتحه — بنقولها
                  // هنا قبل ما العميل يبني سلة ويوصل للدفع ويتترفض 409.
                  if (!r.open)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Container(
                        key: const Key('shop_closed_banner'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.storefront_outlined,
                                size: 18, color: AppColors.amber),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                  tr('المحل مقفول حاليًا — مش بياخد طلبات دلوقتي. هتقدر تضيف أصناف لما يفتح.'),
                                  style: caption),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // بحث المنيو: خانة كتابة حقيقية، والسيرفر هو اللي بيفلتر بـq.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Container(
                height: 46,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.line),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.search_outlined, color: AppColors.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const Key('menu_search'),
                        controller: _searchCtl,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        onChanged: _onSearchChanged,
                        style: t(13),
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          hintText: tr('ابحث في القائمة...'),
                          hintStyle: t(13, color: AppColors.muted),
                        ),
                      ),
                    ),
                    if (_q.isNotEmpty)
                      InkWell(
                        key: const Key('menu_search_clear'),
                        onTap: () {
                          _searchCtl.clear();
                          _onSearchChanged('');
                        },
                        child: Icon(Icons.close,
                            size: 18, color: AppColors.muted),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // عدد النتايج بعد الفلترة: بيبان بس لما يكون فيه قسم أو بحث شغال،
          // عشان الفرق يبقى واضح على الشاشة.
          if (live.browsing && (_cat != 0 || _q.isNotEmpty) && !_menuLoading)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  trArgs('{0} صنف', [_menu.length]),
                  key: const Key('menu_count'),
                  style: t(12, color: AppColors.muted),
                ),
              ),
            ),
          // شرايط الأقسام: أقسام المنيو الحقيقية من السيرفر في وضع السيرفر،
          // والشرايط التجريبية في البريفيو بس.
          if (_cats.length > 1)
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyChipsDelegate(
                  _liveChipRow()),
            ),
          if (live.browsing && !_menuLoading && _menuFailed)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 8),
                child: Column(children: [
                  Icon(
                      _shopMissing
                          ? Icons.store_mall_directory_outlined
                          : Icons.wifi_off_rounded,
                      size: 40,
                      color: AppColors.muted),
                  const SizedBox(height: 8),
                  Text(
                      _shopMissing
                          ? tr('المحل غير موجود')
                          : tr('تعذّر تحميل المنيو'),
                      key: const Key('menu_error'),
                      textAlign: TextAlign.center,
                      style: t(14, weight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  if (!_shopMissing)
                    FilledButton(
                      key: const Key('menu_retry'),
                      onPressed: () => _loadMenu(),
                      child: Text(tr('إعادة المحاولة')),
                    ),
                ]),
              ),
            ),
          if (live.browsing && !_menuLoading && !_menuFailed && _menu.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 28, 16, 8),
                child: Center(
                  child: Text(
                    _q.isNotEmpty
                        ? tr('مفيش أصناف مطابقة لبحثك')
                        : tr('مفيش أصناف في القسم ده'),
                    key: const Key('menu_empty'),
                    style: t(13, color: AppColors.muted),
                  ),
                ),
              ),
            ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (_, i) {
                final m = _menu[i];
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
                  child: AppCard(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Text (right in RTL).
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(m.displayName, style: titleSm),
                              Text(m.description,
                                  style: caption,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 6),
                              priceText(m.price,
                                  size: 15, color: AppColors.orange),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Photo (left in RTL) with overlapping "+" button.
                        SizedBox(
                          width: 96,
                          height: 108,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                height: 96,
                                // ضغطة على صورة الصنف تفتح العارض ملء الشاشة
                                // على صور الصنف كلها (نفس عارض السوق).
                                child: GestureDetector(
                                  key: Key('menu_photo_${m.id}'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: m.images.isEmpty
                                      ? null
                                      : () => Navigator.of(context).push(
                                          MaterialPageRoute(
                                              fullscreenDialog: true,
                                              builder: (_) => PhotoViewerPage(
                                                    photos: m.images,
                                                    seed: m.name,
                                                    icon: m.icon,
                                                  ))),
                                  child: FoodPhoto(
                                      asset: m.images.isEmpty
                                          ? null
                                          : m.images.first,
                                      seed: m.name,
                                      icon: m.icon,
                                      iconSize: 30),
                                ),
                              ),
                              Positioned(
                                bottom: 0,
                                left: 0,
                                right: 0,
                                child: Center(child: _addControl(m)),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              childCount: _menu.length,
            ),
          ),
          // كارت «المنيو مش متاح» للمحل اللي مفيهوش أصناف فعلاً — مش لما
          // البحث/القسم هو اللي فضّى القايمة (ساعتها فيه رسالة فلترة فوق).
          if (_menu.isEmpty && _q.isEmpty && _cat == 0)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: EmptyState(
                  icon: Icons.restaurant_menu_outlined,
                  title: 'المنيو لسه مش متاح',
                  note: 'المحل لسه ما ضافش أصناف.',
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 180)),
        ],
      ),
    );
  }
}
