import '../ui.dart';
import '../photo_viewer.dart';
import 'region.dart';
import 'item_options_sheet.dart';
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'cart_page.dart';
import '../region_badge.dart';

/// Screen 3a — Restaurants list tab.
class RestaurantsTab extends StatefulWidget {
  final CartModel cart;
  const RestaurantsTab({super.key, required this.cart});

  @override
  State<RestaurantsTab> createState() => _RestaurantsTabState();
}

/// الوصول السريع في الرئيسية بيزوّدها عشان تفتح التاب على شيب «مطاعم».
final ValueNotifier<int> restaurantsChipReset = ValueNotifier<int>(0);

class _RestaurantsTabState extends State<RestaurantsTab> {
  void _resetChip() {
    if (mounted) setState(() => _sel = 'restaurants');
  }

  @override
  void initState() {
    super.initState();
    restaurantsChipReset.addListener(_resetChip);
    // التاب بيحمّل المحلات بنفسه لو فاضية، مش بيفترض إن الرئيسية أو الدخول حمّلوها.
    // أول فتح للتاب: بنحاول نحل المنطقة فورًا (force) — نفس سبب تاب المعامل:
    // المنطقة لو مش متحلّة السيرفر بيرجع /api/shops فاضي.
    if (live.active && restaurants.isEmpty && !live.shopsLoading) {
      _load(forceRegion: true);
    }
  }

  /// [forceRegion] على أول فتح بس، و[retry] محاولة تانية واحدة لو الشبكة
  /// قطعت — بعدها بنعرض رسالة واضحة بدل تاب فاضي.
  Future<void> _load({bool forceRegion = false, bool retry = true}) async {
    try {
      await live.loadShops(forceRegion: forceRegion);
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
  // شريط فلتر: مطاعم (slug=restaurants) | محلات (كل الأنواع التانية) | نوع نوع بترتيب /shop-types.
  // المفتاح الثابت = slug؛ الاسم بيتقرا من السيرفر فأي نوع جديد أو متغيّر اسمه بيظهر لوحده.
  String _sel = 'restaurants'; // restaurants | shops | type:<id>
  /// شريط الفلتر بيظهر بس لو السيرفر فعلاً فيه نوع slug='restaurants'.
  /// لو النوع مش موجود (اسم/سلَج مختلف عند الإدارة) الشريط بيختفي والتاب
  /// بيعرض المحلات كلها — أحسن من تاب فاضي على «مفيش مطاعم».
  bool get _hasRestaurantsSlug =>
      live.shopTypeList.any((t) => '${t['slug']}' == 'restaurants');
  bool get _bar =>
      live.active && _hasRestaurantsSlug && restaurants.any((r) => r.typeSlug.isNotEmpty);
  bool _inSel(Restaurant r) {
    if (!_bar) return true;
    if (_sel == 'restaurants') return r.typeSlug == 'restaurants';
    if (_sel == 'shops') return r.typeSlug != 'restaurants';
    return 'type:${r.typeId}' == _sel;
  }
  List<({String key, String label})> get _barChips => [
        (key: 'restaurants', label: 'مطاعم'),
        (key: 'shops', label: 'محلات'),
        for (final ty in live.shopTypeList)
          if ('${ty['slug']}' != 'restaurants') (key: 'type:${ty['id']}', label: entityName(ty)),
      ];
  List<String> get chips => _demoChips;
  // Server fields only — no rating, no delivery time, no fee to sort by.
  static const sorts = ['الكل', 'المفتوح أولًا', 'الأكثر أصنافًا', 'أبجديًا'];

  List<Restaurant> get _list {
    final base = live.active ? restaurants.where(_inSel).toList() : restaurants;
    var list = (live.active || _chip == 'الكل')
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
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: live,
        builder: (context, _) => _buildTab(context),
      );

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
              if (!live.active)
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
              if (live.active && _bar)
                Expanded(
                  child: ListView.separated(
                    key: const Key('shop_type_bar'),
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _barChips.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final c = _barChips[i];
                      final selected = _sel == c.key;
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
          child: (list.isEmpty && live.active && live.shopsLoading)
              ? const Center(
                  key: Key('shops_loading'),
                  child: CircularProgressIndicator())
              : (list.isEmpty && live.active && live.shopsFailed)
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
              : list.isEmpty && live.active && live.shopsNeedRegion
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
                                          _load(forceRegion: true);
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
  bool shouldRebuild(covariant _StickyChipsDelegate oldDelegate) => false;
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

  @override
  State<RestaurantPage> createState() => _RestaurantPageState();
}

class _RestaurantPageState extends State<RestaurantPage> {
  String _tab = 'بيتزا';
  static const tabs = ['بيتزا', 'فطير', 'فراخ'];
  static const tabIcons = {
    'بيتزا': Icons.local_pizza_outlined,
    'فطير': Icons.cake_outlined,
    'فراخ': Icons.fastfood_outlined,
  };

  List<MenuItem>? _liveMenu;
  Map? _prof; // main: GET /shops/<id>/profile (بيانات المحل الحالية)

  @override
  void initState() {
    super.initState();
    if (live.active && widget.restaurant.id > 0) {
      live.client.shopProfile(widget.restaurant.id).then((p) {
        if (mounted) setState(() => _prof = p);
      }).catchError((_) {});
      live.menu(widget.restaurant.id).then((m) {
        if (mounted) setState(() => _liveMenu = m);
      }).catchError((_) {
        if (mounted) showAppSnack(context, 'تعذّر تحميل المنيو', icon: Icons.error_outline);
      });
    }
  }

  /// المنيو من السيرفر بس — مفيش منيو تجريبي في التطبيق.
  List<MenuItem> get _menu => _liveMenu ?? const <MenuItem>[];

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

  Widget _chipRow() {
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      itemCount: tabs.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (_, i) {
        final label = tabs[i];
        final selected = _tab == label;
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _tab = label),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: selected ? AppColors.orange : AppColors.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: selected ? AppColors.orange : AppColors.line),
              ),
              child: Row(
                children: [
                  Icon(tabIcons[label]!,
                      size: 16,
                      color: selected ? Colors.white : AppColors.orange),
                  const SizedBox(width: 6),
                  Text(label,
                      style: t(13,
                          weight: FontWeight.w800,
                          color:
                              selected ? Colors.white : AppColors.ink)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// صنف بخيارات: شيت الاختيار الأول (إلزامي/إضافات). صنف عادي: يتضاف علطول.
  Future<void> _addItem(MenuItem m) async {
    if (m.groups.isEmpty) {
      widget.cart.add(m, shop: widget.restaurant.name, shopId: widget.restaurant.id);
      showAppSnack(context, trArgs('تمت إضافة {0} للسلة', [m.name]), icon: Icons.shopping_cart_outlined);
      return;
    }
    final pick = await showItemOptionsSheet(context, m);
    if (pick == null || !mounted) return;
    widget.cart.add(m,
        shop: widget.restaurant.name,
        shopId: widget.restaurant.id,
        optionIds: pick.ids,
        extra: pick.extra,
        optionsLabel: pick.label);
    showAppSnack(context, trArgs('تمت إضافة {0} للسلة', [m.name]), icon: Icons.shopping_cart_outlined);
  }

  /// Orange "+" circle overlapping the photo's bottom edge (or the
  /// quantity stepper once the item is in the cart).
  Widget _addControl(MenuItem m) {
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (_, __) {
        final qty = widget.cart.qtyOf(m.name, shopId: widget.restaurant.id);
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
                onPressed: () => widget.cart.decItem(m.name, shopId: widget.restaurant.id),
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

  Widget _pillBar() {
    return Container(
      height: 60,
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(33),
        boxShadow: [
          BoxShadow(
            color: (AppColors.isDark ? Colors.black : AppColors.navy).withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _pillItem(Icons.home_outlined, true,
              () => Navigator.of(context).popUntil((r) => r.isFirst)),
          _pillItem(
              Icons.search_outlined,
              false,
              () => showAppSnack(context, 'دوّر في المنيو',
                  icon: Icons.search_outlined)),
          ListenableBuilder(
            listenable: widget.cart,
            builder: (_, __) => _pillItem(
                Icons.shopping_cart_outlined,
                false,
                () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => CartPage(cart: widget.cart))),
                badge: widget.cart.count),
          ),
        ],
      ),
    );
  }

  Widget _pillItem(IconData icon, bool active, VoidCallback onTap,
      {int badge = 0}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: active ? AppColors.orange : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(child: Icon(icon, color: Colors.white, size: 22)),
              if (badge > 0)
                Positioned(
                  top: 2,
                  left: 2,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      shape: BoxShape.circle,
                      border:
                          Border.all(color: AppColors.navy, width: 1.5),
                    ),
                    child: Text('$badge',
                        style: t(9,
                            weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cartBar() {
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (_, __) {
        if (widget.cart.count == 0) return const SizedBox.shrink();
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CartPage(cart: widget.cart))),
            borderRadius: BorderRadius.circular(12),
            child: Ink(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.orange,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.orange.withValues(alpha: 0.4),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Badge.count(
                    count: widget.cart.count,
                    backgroundColor: AppColors.card,
                    textColor: AppColors.orange,
                    textStyle: t(11,
                        weight: FontWeight.w800, color: AppColors.orange),
                    child: const Icon(Icons.shopping_cart_outlined,
                        color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Text('عرض السلة',
                      style: t(15,
                          weight: FontWeight.w800, color: Colors.white)),
                  const Spacer(),
                  priceText(widget.cart.payableProductsTotal,
                      size: 15, color: Colors.white),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final r0 = widget.restaurant;
    final pf = _prof;
    final r = pf == null
        ? r0
        : Restaurant((entityName(pf).isEmpty ? r0.name : entityName(pf)), '${pf['type_name'] ?? r0.type}', '${pf['region_name'] ?? r0.region}',
            '${pf['address'] ?? r0.address}', r0.itemCount, r0.icon, r0.from, r0.to,
            open: pf['is_open'] == true, coverImage: r0.coverImage, id: r0.id,
            // شارة «من <المنطقة>» بتفضل موجودة على صفحة المحل
            outOfRegion: pf['out_of_region'] == true ||
                pf['out_of_region'] == 1 ||
                r0.outOfRegion,
            outOfRegionName: '${pf['region_name'] ?? r0.outOfRegionName ?? ''}');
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
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: _circleBtn(Icons.arrow_back_outlined,
                  () => Navigator.of(context).maybePop()),
            ),
            actions: [
              _circleBtn(Icons.search_outlined,
                  () => showAppSnack(context, 'دوّر في المنيو',
                      icon: Icons.search_outlined)),
              _circleBtn(Icons.share_outlined,
                  () => showAppSnack(context, trArgs('تم نسخ رابط {0}', [r.name]),
                      icon: Icons.share_outlined)),
              const SizedBox(width: 8),
            ],
            title: Text(r.name,
                style: t(18, weight: FontWeight.w800, color: Colors.white)),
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
                  Text(r.name, style: t(22, weight: FontWeight.w900)),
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
                ],
              ),
            ),
          ),
          // Menu search.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => showAppSnack(context, 'دوّر في المنيو',
                      icon: Icons.search_outlined),
                  borderRadius: BorderRadius.circular(12),
                  child: Ink(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text('ابحث في القائمة...',
                                style: t(13, color: AppColors.muted))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Pinned icon category chips (preview mode only — the real
          // server has no menu categories).
          if (!live.active)
            SliverPersistentHeader(
              pinned: true,
              delegate: _StickyChipsDelegate(_chipRow()),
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
                              Text(m.name, style: titleSm),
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
          if (_menu.isEmpty)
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
