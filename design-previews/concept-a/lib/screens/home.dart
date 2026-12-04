import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import 'search_live.dart';
import '../theme.dart';
import 'cart_page.dart';
import 'circle/circle_home.dart';
import 'delivery.dart';
import 'live_screens.dart';
import 'region.dart';
import 'restaurants.dart';
import 'my_delivery_orders.dart';
import 'delivery_live.dart';

/// Screen 2 — Home tab, rebuilt to the owner's reference:
/// light header (location "القاهرة - مدينة نصر" + bell/cart circles),
/// greeting "أهلاً بك، محمد", search bar with filter icon, photo banner
/// PageView with dots, solid-color category tiles, "الأكثر طلبًا" photo
/// cards, nearest restaurants with real photos.
class HomeTab extends StatefulWidget {
  final CartModel cart;
  final void Function(int tab) onGoToTab;
  // a7 — region save returning 401 while changing the region from
  // the header pill routes back to login (via RootShell).
  final VoidCallback? onUnauthorized;
  const HomeTab({
    super.key,
    required this.cart,
    required this.onGoToTab,
    this.onUnauthorized,
  });

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool _loading = true;
  int _bannerIndex = 0;
  String _sort = 'الكل';
  final _bannerCtl = PageController();
  // a6b — «طلباتك»: real orders from the server in live mode
  // (cartOrders). Null = still loading, _ordersFailed = the call
  // failed (honest error card, not an empty state). Demo mode shows
  // the static demo order instead.
  List<Map>? _orders; // طلبات main (delivery_orders)
  List<api.CartOrder> _cartOrders = const []; // السلة: ميزة إضافية تظهر فوقها لو مفتاحها مفتوح
  bool _ordersFailed = false;
  // Server fields only — no rating, no delivery time, no fee to sort by.
  static const _sorts = ['الكل', 'المفتوح أولًا', 'الأكثر أصنافًا', 'أبجديًا'];

  static const _banners = [
    (
      'assets/img/pizza.jpg',
      'بيتزا كينج',
      'بيتزا وفطير — اطلب من منطقتك',
      'اطلب الآن',
      'restaurant',
    ),
    (
      'assets/img/vegetables.jpg',
      'سوق منطقتك',
      'عربيات وملابس وموبايلات قريب منك',
      'تسوّق الآن',
      'market',
    ),
    (
      'assets/img/pharmacy.jpg',
      'صيدليتك القريبة',
      'اطلب دواك من الصيدلية',
      'اطلب دواك',
      'pharmacy',
    ),
  ];

  // a6: the «التوصيل» tile (tab -1) opens the delivery-request
  // screen instead of a tab — same tile style as its neighbours.
  // a6b: the last field marks tiles whose screen still runs on demo
  // data in live mode (التوصيل والدايرة) — those carry a تجريبي badge.
  // Tab -2 is the reserved الدايرة slot (appended by _sectionTiles).
  // Section tiles. [available] decides if a tile is shown: in live mode
  // only sections the server data backs are shown (dynamic, horizontal);
  // demo mode keeps the full approved set. Tab codes go to _goLegacy:
  // 1 restaurants list, 2 market list, 3 health tab, -1 delivery,
  // -2 circle.
  static const _allTiles = [
    (
      'restaurants',
      'مطاعم',
      Icons.restaurant_outlined,
      Color(0xFFFF6B00),
      1,
      false,
    ),
    (
      'market',
      'ماركت',
      Icons.shopping_basket_outlined,
      Color(0xFF00B8A9),
      2,
      false,
    ),
    (
      'health',
      'صحة',
      Icons.health_and_safety_outlined,
      Color(0xFFE11D48),
      3,
      false,
    ),
    (
      'pharmacy',
      'صيدلية',
      Icons.local_pharmacy_outlined,
      Color(0xFF2563EB),
      3,
      false,
    ),
    (
      'delivery',
      'التوصيل',
      Icons.delivery_dining_outlined,
      AppColors.navy,
      -1,
      true,
    ),
    ('veg', 'خضار وفواكه', Icons.eco_outlined, Color(0xFF22A06B), 2, false),
    ('sweets', 'حلويات', Icons.cake_outlined, Color(0xFF8B5CF6), 1, false),
  ];

  bool _tileAvailable(String key) {
    if (!live.active) return true; // demo: the full approved set
    switch (key) {
      case 'restaurants':
        return restaurants.isNotEmpty;
      case 'market':
        return marketAds.isNotEmpty;
      case 'health':
      case 'delivery':
        return true;
      case 'pharmacy':
        return live.nearbyPharmacies.isNotEmpty;
      default:
        return false; // veg / sweets: no server category backs them
    }
  }

  /// The sections row: available tiles only, in the approved order,
  /// plus الدايرة while the server flag is on.
  List<(String, IconData, Color, int, bool)> get _sectionTiles => [
    for (final c in _allTiles)
      if (_tileAvailable(c.$1)) (c.$2, c.$3, c.$4, c.$5, c.$6),
    if (live.communityEnabled)
      ('الدايرة', Icons.groups_outlined, AppColors.navy2, -2, true),
  ];

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _loading = false);
    });
    // a6b — load the real orders for «طلباتك» (live mode only).
    _loadOrders();
    if (live.active) live.loadNearbyPharmacies();
  }

  @override
  void dispose() {
    _bannerCtl.dispose();
    super.dispose();
  }

  Future<void> _loadOrders() async {
    if (!live.active) return;
    try {
      // المصدر الأساسي: مسار main نفسه زي شاشة «طلباتي»
      final rows = (await live.client.deliveryOrders()).cast<Map>();
      var cart = const <api.CartOrder>[];
      try {
        cart = await live.client.cartOrders(); // السلة مفتاح إضافي: فشلها ما يمنعش طلبات main
      } catch (_) {}
      if (mounted) {
        setState(() {
          _orders = rows;
          _cartOrders = cart;
          _ordersFailed = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _ordersFailed = true);
    }
  }

  /// تسمية حالة طلب main (نفس حالات delivery_orders).
  static String deliveryStatusLabel(String st) {
    switch (st) {
      case 'searching':
        return 'بندوّر على مندوب';
      case 'assigned':
      case 'heading_pickup':
        return 'المندوب جاي يستلم';
      case 'picked_up':
      case 'heading_customer':
        return 'في الطريق لك';
      case 'arrived':
        return 'المندوب وصل';
      case 'awaiting_confirmation':
        return 'بانتظار تأكيدك';
      case 'completed':
        return 'اتسلّم';
      case 'cancelled':
        return 'ملغي';
      default:
        return st;
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    if (live.active) {
      try {
        await live.loadShops();
      } catch (_) {
        if (mounted) {
          setState(() => _loading = false);
          showAppSnack(
            context,
            'تعذّر تحديث الرئيسية من السيرفر',
            icon: Icons.error_outline,
          );
        }
        return;
      }
      await _loadOrders();
    } else {
      await Future.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) return;
    setState(() => _loading = false);
    showAppSnack(
      context,
      'تم تحديث الرئيسية',
      icon: Icons.check_circle_outlined,
    );
  }

  List<Restaurant> get _nearest {
    final list = List<Restaurant>.from(restaurants);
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
              Text('ترتيب المطاعم', style: titleLg),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: picked,
                onChanged: (v) => setSheetState(() => picked = v!),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _sorts
                      .map(
                        (s) => RadioListTile<String>(
                          value: s,
                          title: Text(s, style: bodyBold),
                          activeColor: AppColors.orange,
                          contentPadding: EdgeInsets.zero,
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 12),
              OrangeButton(
                label: 'تطبيق الترتيب',
                icon: Icons.tune_outlined,
                onTap: () {
                  setState(() => _sort = picked);
                  Navigator.of(sheetCtx).pop();
                  showAppSnack(
                    context,
                    'تم تطبيق الترتيب: $picked',
                    icon: Icons.tune_outlined,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _bannerTap(String target) {
    switch (target) {
      case 'restaurant':
        // In live mode there is no single default restaurant: go to the
        // live shops list instead of the demo pizza page.
        if (live.active) {
          widget.onGoToTab(1);
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => RestaurantPage(cart: widget.cart)),
        );
      case 'market':
        widget.onGoToTab(2);
      case 'pharmacy':
        widget.onGoToTab(3);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _refresh,
      color: AppColors.orange,
      backgroundColor: Colors.white,
      child: _loading ? _skeletonList() : _contentList(),
    );
  }

  Widget _skeletonList() {
    // a6b — the home shows the same sections in live and demo mode,
    // so the skeleton mirrors the full layout in both modes.
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        const SizedBox(height: 52),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              SkeletonBox(height: 40, width: 150, radius: 20),
              Spacer(),
              SkeletonBox(height: 40, width: 40, radius: 20),
              SizedBox(width: 8),
              SkeletonBox(height: 40, width: 40, radius: 20),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 26, width: 180),
        ),
        const SizedBox(height: 14),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 52),
        ),
        const SizedBox(height: 16),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 172, radius: 16),
        ),
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(
              5,
              (_) => const SkeletonBox(height: 64, width: 64),
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 200),
        ),
        const SizedBox(height: 20),
        // a6b — «طلباتك» skeleton.
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 20, width: 100),
        ),
        const SizedBox(height: 12),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 64),
        ),
        const SizedBox(height: 110),
      ],
    );
  }

  Widget _contentList() {
    final cart = widget.cart;
    final onGoToTab = widget.onGoToTab;
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        // Light header: location (right) + bell/cart circles (left).
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 52, 16, 0),
          child: Row(
            children: [
              // a7 — live region pill: text follows live.regionDisplay
              // and updates after a region change; tap opens the
              // region screen in changeMode (manual flow immediately
              // available, current region shown selected).
              ListenableBuilder(
                listenable: live,
                builder: (_, __) => Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => RegionScreen(
                          changeMode: true,
                          onSaved: () => Navigator.of(context).maybePop(),
                          onUnauthorized: () {
                            Navigator.of(context).maybePop();
                            widget.onUnauthorized?.call();
                          },
                        ),
                      ),
                    ),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: AppColors.orange,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            live.regionDisplay,
                            style: t(
                              13,
                              weight: FontWeight.w700,
                              color: AppColors.navy,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              _headerCircle(
                icon: Icons.notifications_outlined,
                dot: true,
                onTap: () => onGoToTab(4),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: cart,
                builder: (_, __) => _headerCircle(
                  icon: Icons.shopping_cart_outlined,
                  badge: cart.count,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => CartPage(cart: cart)),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Greeting with the real logo mark.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              const LaqinoLogoMark(size: 44),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'أهلاً بك، ${live.active ? (live.userName ?? '') : 'محمد'}',
                    style: t(
                      20,
                      weight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  Text(
                    'اطلب اللي نفسك فيه من مكان واحد',
                    style: t(13, color: AppColors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        // Search bar with filter icon.
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('home_search'),
              onTap: () => live.active
                  ? Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const SearchLivePage()),
                    )
                  : showAppSnack(
                      context,
                      'اكتب اللي بتدوّر عليه',
                      icon: Icons.search_outlined,
                    ),
              borderRadius: BorderRadius.circular(16),
              child: Ink(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.line),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.navy.withValues(alpha: 0.06),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.search_outlined,
                      color: AppColors.orange,
                      size: 22,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'دوّر على مطعم، منتج، صيدلية...',
                        style: t(14, color: AppColors.muted),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.tune_outlined,
                        color: AppColors.navy,
                        size: 22,
                      ),
                      onPressed: _openFilterSheet,
                      tooltip: 'فلترة',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        // Banner carousel (a6b — shown in live mode too; the banner
        // copy is still demo, so it carries a تجريبي badge in live
        // mode).
        SizedBox(
          height: 172,
          child: PageView.builder(
            controller: _bannerCtl,
            itemCount: _banners.length,
            onPageChanged: (i) => setState(() => _bannerIndex = i),
            itemBuilder: (_, i) {
              final b = _banners[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(b.$1, fit: BoxFit.cover),
                      Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              AppColors.navy.withValues(alpha: 0.88),
                              AppColors.navy.withValues(alpha: 0.45),
                              Colors.transparent,
                            ],
                            begin: Alignment.centerRight,
                            end: Alignment.centerLeft,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              b.$2,
                              style: t(
                                20,
                                weight: FontWeight.w900,
                                color: AppColors.orange,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              b.$3,
                              style: t(
                                13,
                                weight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 36,
                              child: FilledButton(
                                onPressed: () => _bannerTap(b.$5),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.orange,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                                child: Text(
                                  b.$4,
                                  style: t(
                                    13,
                                    weight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      // a6b — demo banner copy in a live app.
                      if (live.active)
                        const Positioned(top: 12, left: 12, child: DemoBadge()),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        // Page dots (active = orange).
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(
            _banners.length,
            (i) => AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: _bannerIndex == i ? 20 : 8,
              height: 8,
              decoration: BoxDecoration(
                color: _bannerIndex == i
                    ? AppColors.orange
                    : AppColors.muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
        ),
        const SizedBox(height: 20),
        // Categories (a6b — shown in live mode too; the grid is the
        // home's navigation in both modes now).
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(
            title: 'الأقسام',
            action: 'عرض الكل',
            actionColor: AppColors.amber,
            onAction: () => onGoToTab(1),
          ),
        ),
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: live,
          builder: (_, __) => SizedBox(
            // Room for the تجريبي badge under a tile (live mode only).
            height: live.active ? 108 : 88,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _sectionTiles.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final c = _sectionTiles[i];
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      // Tab -1 is the delivery-request screen, not a tab;
                      // tab -2 is the الدايرة slot — it opens the circle
                      // home (demo data) while the circle flag is on.
                      if (c.$4 == -1) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                DeliveryPage(regionName: live.regionCenterName),
                          ),
                        );
                      } else if (c.$4 == -2) {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const CircleHomePage(),
                          ),
                        );
                      } else {
                        onGoToTab(c.$4);
                      }
                    },
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: c.$3,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: c.$3.withValues(alpha: 0.35),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(c.$2, color: Colors.white, size: 30),
                        ),
                        const SizedBox(height: 6),
                        Text(c.$1, style: t(12, weight: FontWeight.w700)),
                        // a6b — a tile whose screen still runs on demo
                        // data in live mode carries the تجريبي badge.
                        if (c.$5 && live.active) ...[
                          const SizedBox(height: 4),
                          const DemoBadge(),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 8),
        // Live mode has no offers (the server returns no discounts),
        // so the first section is just the shops list. When the server
        // returns no shops at all, show an honest empty state instead
        // of two empty carousels.
        if (live.active && restaurants.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
              child: Row(
                children: [
                  const Icon(
                    Icons.store_outlined,
                    color: AppColors.muted,
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'مفيش محلات متاحة دلوقتي — اسحب لتحت عشان تحدّث القايمة',
                      style: caption,
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          // Today's offers: horizontal photo cards.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(
              title: live.active ? 'المطاعم' : 'الأكثر طلبًا',
              action: 'عرض الكل',
              onAction: () => onGoToTab(1),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 206,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: restaurants.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _offerCard(context, restaurants[i], cart),
            ),
          ),
          const SizedBox(height: 20),
          // Nearest restaurants.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(
              title: 'الأقرب إليك',
              action: 'عرض الكل',
              onAction: () => onGoToTab(1),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 216,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _nearest.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) =>
                  _restaurantCard(context, _nearest[i], cart),
            ),
          ),
        ],
        // a6b — «طلباتك»: real server orders in live mode, the static
        // demo order in demo mode (badged تجريبي), honest empty/error
        // states — never demo orders in live mode.
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'طلباتك'),
        ),
        const SizedBox(height: 12),
        ..._ordersSection(),
        const SizedBox(height: 110), // room for floating nav + cart bar
      ],
    );
  }

  /// a6b — «طلباتك» section content. Demo mode shows the static demo
  /// journey (badged تجريبي); live mode shows the real server orders
  /// (cartOrders) with an honest empty/error state. Demo orders never
  /// appear in live mode.
  List<Widget> _ordersSection() {
    if (!live.active) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage())),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'طلب #${DemoOrder.orderId} • رحلة من محلين',
                    style: t(13, weight: FontWeight.w700),
                  ),
                ),
                const DemoBadge(),
              ],
            ),
          ),
        ),
      ];
    }
    if (_orders == null && !_ordersFailed) {
      return const [
        Center(
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: CircularProgressIndicator(color: AppColors.orange),
          ),
        ),
      ];
    }
    if (_ordersFailed) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline,
                  color: AppColors.muted,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'تعذّر تحميل طلباتك — اسحب لتحت عشان تحاول تاني',
                    style: caption,
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (_orders!.isEmpty && _cartOrders.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: AppCard(
            child: Row(
              children: [
                const Icon(
                  Icons.receipt_long_outlined,
                  color: AppColors.muted,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'مفيش طلبات لسه',
                        style: t(14, weight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text('لما تطلب، هتظهر طلباتك هنا', style: caption),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ];
    }
    // صفوف main أولًا (نفس شاشة «طلباتي» والتتبع الحقيقي)، وبعدها طلبات السلة لو مفتاحها مفتوح.
    Widget row(String title, String status, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
          child: AppCard(
            onTap: onTap,
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: t(13, weight: FontWeight.w700)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    status,
                    style:
                        t(12, weight: FontWeight.w800, color: AppColors.orange),
                  ),
                ),
              ],
            ),
          ),
        );
    return <Widget>[
      for (final o in _orders!)
        row(
          'طلب توصيل #${o['id']}',
          deliveryStatusLabel('${o['status'] ?? ''}'),
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => DeliveryLiveTrackingPage(
                  orderId: (o['id'] as num).toInt()),
            ),
          ),
        ),
      for (final o in _cartOrders)
        row(
          'طلب #${o.id} • ${o.stops.length} محل',
          orderStatusLabel(o.status),
          () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => LiveTrackingPage(orderId: o.id)),
          ),
        ),
    ];
  }

  Widget _headerCircle({
    required IconData icon,
    required VoidCallback onTap,
    bool dot = false,
    int badge = 0,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.line),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(child: Icon(icon, color: AppColors.navy, size: 20)),
              if (dot)
                Positioned(
                  top: 9,
                  left: 9,
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
              if (badge > 0)
                Positioned(
                  top: -4,
                  left: -4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: const BoxDecoration(
                      color: AppColors.orange,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$badge',
                      style: t(
                        10,
                        weight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _offerCard(BuildContext context, Restaurant r, CartModel cart) {
    return SizedBox(
      width: 240,
      child: AppCard(
        padding: EdgeInsets.zero,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RestaurantPage(cart: cart, restaurant: r),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 118,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FoodPhoto(
                    asset: r.coverImage,
                    seed: r.name,
                    icon: r.icon,
                    iconSize: 44,
                    radius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: r.open ? AppColors.green : AppColors.muted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.open ? 'مفتوح' : 'مغلق',
                        style: t(
                          10,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name, style: t(14, weight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(r.region, style: captionBold),
                      const Spacer(),
                      Text('${r.itemCount} صنف', style: captionBold),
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

  Widget _restaurantCard(BuildContext context, Restaurant r, CartModel cart) {
    return SizedBox(
      width: 200,
      child: AppCard(
        padding: EdgeInsets.zero,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => RestaurantPage(cart: cart, restaurant: r),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 104,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  FoodPhoto(
                    asset: r.coverImage,
                    seed: r.name,
                    icon: r.icon,
                    iconSize: 44,
                    radius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: r.open ? AppColors.green : AppColors.muted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        r.open ? 'مفتوح' : 'مغلق',
                        style: t(
                          10,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.name, style: t(14, weight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(r.type, style: caption),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(r.region, style: captionBold),
                      const Spacer(),
                      Text('${r.itemCount} صنف', style: captionBold),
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
}
