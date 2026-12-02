import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';
import 'cart_page.dart';

/// Screen 3a — Restaurants list tab.
class RestaurantsTab extends StatefulWidget {
  final CartModel cart;
  const RestaurantsTab({super.key, required this.cart});

  @override
  State<RestaurantsTab> createState() => _RestaurantsTabState();
}

class _RestaurantsTabState extends State<RestaurantsTab> {
  String _chip = 'الكل';
  String _sort = 'الكل';
  static const chips = ['الكل', 'بيتزا', 'برجر', 'مشويات', 'فطير', 'حلويات'];
  static const sorts = ['الكل', 'الأعلى تقييمًا', 'الأسرع توصيلًا', 'الأقل رسوم توصيل'];

  List<Restaurant> get _list {
    var list = _chip == 'الكل'
        ? List<Restaurant>.from(restaurants)
        : restaurants.where((r) => r.cat.contains(_chip)).toList();
    switch (_sort) {
      case 'الأعلى تقييمًا':
        list.sort((a, b) => b.rating.compareTo(a.rating));
      case 'الأسرع توصيلًا':
        list.sort((a, b) => a.time.compareTo(b.time));
      case 'الأقل رسوم توصيل':
        list.sort((a, b) => a.fee.compareTo(b.fee));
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
          decoration: const BoxDecoration(
            color: Colors.white,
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
                  showAppSnack(context, 'تم تطبيق الفلترة: $picked',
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
    final list = _list;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 52, 16, 20),
          decoration: const BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(24),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('المطاعم',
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
                      color: Colors.white,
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
                      backgroundColor: Colors.white,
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
          child: list.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.restaurant_menu_outlined,
                          size: 48, color: AppColors.muted),
                      const SizedBox(height: 8),
                      Text('مفيش مطاعم في القسم ده دلوقتي', style: bodyBold),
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
                              asset: r.photo,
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
                                        color: AppColors.greenSoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text('مفتوح الآن',
                                          style: t(10,
                                              weight: FontWeight.w800,
                                              color: AppColors.green)),
                                    ),
                                  ],
                                ),
                                Text(r.cat, style: caption),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    StatPill(
                                        icon: Icons.star_outlined,
                                        value: '${r.rating} (${r.reviews})'),
                                    const SizedBox(width: 6),
                                    StatPill(
                                        icon: Icons.access_time_outlined,
                                        value: r.time,
                                        color: AppColors.navy2),
                                    const SizedBox(width: 6),
                                    StatPill(
                                        icon: Icons.delivery_dining_outlined,
                                        value: '${r.fee} ج',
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
/// green "مفتوح الآن" badge, info chips, full-width orange offer bar,
/// icon category chips (عروض selected orange), item cards with the photo
/// on the left and an overlapping "+" button, floating navy pill bar.
class RestaurantPage extends StatefulWidget {
  final CartModel cart;
  final Restaurant restaurant;
  const RestaurantPage(
      {super.key, required this.cart, this.restaurant = pizzaKing});

  @override
  State<RestaurantPage> createState() => _RestaurantPageState();
}

class _RestaurantPageState extends State<RestaurantPage> {
  String _tab = 'عروض';
  static const tabs = ['عروض', 'بيتزا', 'فطير', 'فراخ'];
  static const tabIcons = {
    'عروض': Icons.percent_outlined,
    'بيتزا': Icons.local_pizza_outlined,
    'فطير': Icons.cake_outlined,
    'فراخ': Icons.fastfood_outlined,
  };

  List<MenuItem> get _menu {
    final isKing = widget.restaurant.name == 'بيتزا كينج';
    final all = isKing ? pizzaMenu : pizzaMenu.sublist(0, 4);
    if (_tab == 'عروض') return all.where((m) => m.isOffer).toList();
    if (_tab == 'فطير') {
      return all.where((m) => m.name.contains('فطير')).toList();
    }
    if (_tab == 'فراخ') {
      return all
          .where((m) =>
              m.name.contains('زنجر') ||
              m.name.contains('كريسبي') ||
              m.name.contains('تشيكن'))
          .toList();
    }
    return all.where((m) => !m.name.contains('فطير')).toList();
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) {
    return IconButton(
      icon: Icon(icon, size: 20),
      color: Colors.white,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.25),
        shape: const CircleBorder(),
      ),
      onPressed: onTap,
    );
  }

  Widget _infoChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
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
                color: selected ? AppColors.orange : Colors.white,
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

  /// Orange "+" circle overlapping the photo's bottom edge (or the
  /// quantity stepper once the item is in the cart).
  Widget _addControl(MenuItem m) {
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (_, __) {
        final qty = widget.cart.qtyOf(m.name);
        if (qty == 0) {
          return Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                widget.cart.add(m);
                showAppSnack(context, 'تمت إضافة ${m.name} للسلة',
                    icon: Icons.shopping_cart_outlined);
              },
              borderRadius: BorderRadius.circular(17),
              child: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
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
                onPressed: () => widget.cart.setQty(m.name, qty + 1),
                constraints:
                    const BoxConstraints(minWidth: 28, minHeight: 34),
                padding: EdgeInsets.zero,
              ),
              Text('$qty', style: t(13, weight: FontWeight.w800)),
              IconButton(
                icon: const Icon(Icons.remove_outlined, size: 16),
                color: AppColors.orange,
                onPressed: () => widget.cart.setQty(m.name, qty - 1),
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
            color: AppColors.navy.withValues(alpha: 0.35),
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
                borderRadius: BorderRadius.circular(12),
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
                    backgroundColor: Colors.white,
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
                  priceText(widget.cart.subtotal,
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
    final r = widget.restaurant;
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
                  () => showAppSnack(context, 'تم نسخ رابط ${r.name}',
                      icon: Icons.share_outlined)),
              const SizedBox(width: 8),
            ],
            title: Text(r.name,
                style: t(18, weight: FontWeight.w800, color: Colors.white)),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (r.photo != null)
                    Image.asset(r.photo!, fit: BoxFit.cover)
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
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.line),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.navy.withValues(alpha: 0.25),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: r.photo != null
                            ? Image.asset(r.photo!, fit: BoxFit.cover)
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
                        color: AppColors.green,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: const BoxDecoration(
                                color: Colors.white,
                                shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text('مفتوح الآن',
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
                  const SizedBox(height: 2),
                  Text(r.cat,
                      style: t(13,
                          weight: FontWeight.w600, color: AppColors.muted)),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _infoChip(Icons.star_outlined,
                          '${r.rating} (${r.reviews} تقييم)', AppColors.amber),
                      const SizedBox(width: 8),
                      _infoChip(Icons.access_time_outlined, r.time,
                          AppColors.navy2),
                      const SizedBox(width: 8),
                      _infoChip(Icons.delivery_dining_outlined,
                          'توصيل ${r.fee} ج', AppColors.orange),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // Full-width orange offer bar.
          SliverToBoxAdapter(
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 14),
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: AppColors.orange,
              child: Row(
                children: [
                  const Icon(Icons.local_offer_outlined,
                      color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('خصم 50% على أول طلب — استخدم كود PIZZA50',
                        style: t(13,
                            weight: FontWeight.w800, color: Colors.white)),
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
                      color: Colors.white,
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
          // Pinned icon category chips.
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
                              Text(m.desc,
                                  style: caption,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (m.oldPrice != null) ...[
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.orange,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: Text(
                                            '-${((m.oldPrice! - m.price) / m.oldPrice! * 100).round()}%',
                                            style: t(11,
                                                weight: FontWeight.w800,
                                                color: Colors.white)),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text('${m.oldPrice} ج',
                                        style: t(12,
                                            color: AppColors.muted,
                                            decoration:
                                                TextDecoration.lineThrough)),
                                    const SizedBox(width: 6),
                                  ],
                                  priceText(m.price,
                                      size: 15, color: AppColors.orange),
                                ],
                              ),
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
                                child: FoodPhoto(
                                    asset: m.photo,
                                    seed: m.name,
                                    icon: m.icon,
                                    iconSize: 30),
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
          const SliverToBoxAdapter(child: SizedBox(height: 180)),
        ],
      ),
    );
  }
}
