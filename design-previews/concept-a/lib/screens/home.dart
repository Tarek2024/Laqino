import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import 'dart:async';
import 'package:url_launcher/url_launcher.dart';
import '../live.dart';
import 'search_live.dart';
import '../theme.dart';
import 'cart_page.dart';
import 'circle/circle_home.dart';
import 'delivery.dart';
import 'region.dart';
import 'restaurants.dart';

/// a19 — Home tab, rebuilt to the approved a19 composition.
///
/// What a19 changed here (owner approved a19 on Dec 3, 2026):
/// - the banner carousel is gone; the home keeps ONE wide hero offer card
///   («الرئيسية تفضل للعروض والوصول السريع»);
/// - the 6-tile grid is gone; sections are three big hub entries
///   (صحة / المطاعم / السوق) in the a19 hub language — the same shape as
///   the صحة and ماركت hubs: big icon, title, one-line subtitle, wide
///   spacing, no inner tabs;
/// - «طلباتك» is gone from the home: orders live in حسابي (owner, 4:10 PM);
/// - الدايرة stays a card inside the home while its flag is on (owner,
///   4:03 PM), not a tab.
/// Everything below the hubs keeps the real data it already had
/// (live shops from the server, nearest restaurants, region pill).
///
/// a19 tab targets. RootShell._navItems owns the order; these three
/// constants are the only place the home refers to a tab index, so a
/// shell re-order is a one-line change here.
const int _tabRestaurants = 1;
const int _tabMarket = 2;
const int _tabHealth = 3;

class HomeTab extends StatefulWidget {
  final CartModel cart;
  final void Function(int tab) onGoToTab;
  // a7 — region save returning 401 while changing the region from
  // the header pill routes back to login (via RootShell).
  final VoidCallback? onUnauthorized;
  const HomeTab(
      {super.key,
      required this.cart,
      required this.onGoToTab,
      this.onUnauthorized});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool _loading = true;
  String _sort = 'الكل';
  // Server fields only — no rating, no delivery time, no fee to sort by.
  static const _sorts = ['الكل', 'المفتوح أولًا', 'الأكثر أصنافًا', 'أبجديًا'];

  /// a19 hero: one offer card instead of the old three-slide carousel.
  /// Same copy and same destination as the first banner it replaces.
  static const _hero = (
    'assets/img/pizza.jpg',
    'بيتزا كينج',
    'بيتزا وفطير — اطلب من منطقتك',
    'اطلب الآن',
    'restaurant'
  );

  Timer? _notifTimer;
  // حملات/أقسام الرئيسية اللي الإدارة بتديرها (main). فاضية = تصميم a19 زي ما هو.
  List<Map> _campaigns = [];
  List<Map>? _sections;

  Future<void> _loadHomeAdmin() async {
    if (!live.active) return;
    try {
      final c = await live.client.homeCampaigns();
      final s = await live.client.homeSections();
      if (!mounted) return;
      setState(() {
        _campaigns = [for (final x in c) if (x is Map) x];
        _sections = s == null ? null : [for (final x in s) if (x is Map) x];
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _notifTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    live.refreshNotifCount();
    _loadHomeAdmin();
    _notifTimer = Timer.periodic(const Duration(seconds: 60), (_) => live.refreshNotifCount());
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _loading = false);
    });
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    if (live.active) {
      try {
        await live.loadShops();
        await _loadHomeAdmin();
      } catch (_) {
        if (mounted) {
          setState(() => _loading = false);
          showAppSnack(context, 'تعذّر تحديث الرئيسية من السيرفر',
              icon: Icons.error_outline);
        }
        return;
      }
    } else {
      await Future.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) return;
    setState(() => _loading = false);
    showAppSnack(context, 'تم تحديث الرئيسية', icon: Icons.check_circle_outlined);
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

  /// true لو «الأقرب إليك» هي نفس قايمة «المطاعم» بالترتيب (مفيش بيانات مسافة) —
  /// في الحالة دي القسم التاني مش بيتعرض عشان ما يتكررش بنفس الكروت.
  bool get _sameAsMainList {
    final a = restaurants, b = _nearest;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id) return false;
    }
    return true;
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
                label: 'تطبيق الترتيب',
                icon: Icons.tune_outlined,
                onTap: () {
                  setState(() => _sort = picked);
                  Navigator.of(sheetCtx).pop();
                  showAppSnack(context, 'تم تطبيق الترتيب: $picked',
                      icon: Icons.tune_outlined);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _heroTap(String target) {
    switch (target) {
      case 'restaurant':
        // In live mode there is no single default restaurant: go to the
        // live shops list instead of the demo pizza page.
        if (live.active) {
          widget.onGoToTab(_tabRestaurants);
          return;
        }
        Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => RestaurantPage(cart: widget.cart)));
      case 'market':
        widget.onGoToTab(_tabMarket);
      case 'pharmacy':
        widget.onGoToTab(_tabHealth);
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
    // a19 — the skeleton mirrors the new composition: header, greeting,
    // search, hero, three hub rows, then two card rows.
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
          child: SkeletonBox(height: 168, radius: 20),
        ),
        const SizedBox(height: 20),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 20, width: 120),
        ),
        const SizedBox(height: 12),
        ...List.generate(
          3,
          (_) => const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SkeletonBox(height: 80),
          ),
        ),
        const SizedBox(height: 20),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SkeletonBox(height: 200),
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
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => RegionScreen(
                              changeMode: true,
                              onSaved: () => Navigator.of(context).maybePop(),
                              onUnauthorized: () {
                                Navigator.of(context).maybePop();
                                widget.onUnauthorized?.call();
                              },
                            ))),
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.location_on_outlined,
                              size: 16, color: AppColors.orange),
                          const SizedBox(width: 4),
                          Text(live.regionDisplay,
                              style: t(13,
                                  weight: FontWeight.w700,
                                  color: AppColors.navy)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const Spacer(),
              ValueListenableBuilder<int>(
                valueListenable: live.notifUnread,
                builder: (_, n, __) => _headerCircle(
                  icon: Icons.notifications_outlined,
                  // متصل: عدّاد حقيقي من السيرفر. ديمو: النقطة زي ما كانت.
                  dot: live.active ? false : true,
                  badge: live.active ? n : 0,
                  onTap: () => onGoToTab(4),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: cart,
                builder: (_, __) => _headerCircle(
                  icon: Icons.shopping_cart_outlined,
                  badge: cart.count,
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => CartPage(cart: cart))),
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
                      style: t(20,
                          weight: FontWeight.w800, color: AppColors.navy)),
                  Text('اطلب اللي نفسك فيه من مكان واحد',
                      style: t(13, color: AppColors.muted)),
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
              onTap: () => live.active
                  ? Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const SearchLivePage()))
                  : showAppSnack(context, 'اكتب اللي بتدوّر عليه',
                      icon: Icons.search_outlined),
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
                    const Icon(Icons.search_outlined,
                        color: AppColors.orange, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('دوّر على مطعم، منتج، صيدلية...',
                          style: t(14, color: AppColors.muted)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.tune_outlined,
                          color: AppColors.navy, size: 22),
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
        // a19 hero — one wide offer card (was a three-slide carousel).
        _heroCard(),
        // حملات الرئيسية من الإدارة (main: /api/home-campaigns) — تظهر بس لو
        // الإدارة ضابطة حملات فعلًا؛ غير كده الرئيسية تفضل a19 بالظبط.
        if (_campaigns.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(title: 'عروض'),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 168,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: _campaigns.length,
              separatorBuilder: (_, __) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _campaignCard(_campaigns[i]),
            ),
          ),
        ],
        const SizedBox(height: 20),
        // a19 — الوصول السريع: the three sections as big hub entries.
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'الوصول السريع'),
        ),
        const SizedBox(height: 12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              ..._hubEntries().map((e) => _hubCard(
                    icon: e.$1,
                    from: e.$2,
                    to: e.$3,
                    title: e.$4,
                    subtitle: e.$5,
                    onTap: e.$6,
                  )),
              // a19 — الدايرة: a card in the home, only while the flag is on
              // (owner, 4:03 PM: مش مكانها في الشريط اللي تحت).
              if (live.communityEnabled)
                _hubCard(
                  icon: Icons.groups_outlined,
                  from: AppColors.navy3,
                  to: AppColors.navy2,
                  title: 'الدايرة',
                  subtitle: 'اطلب من اللي حواليك ويوصلوك',
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const CircleHomePage())),
                  showDemo: true,
                ),
            ],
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
                  const Icon(Icons.store_outlined,
                      color: AppColors.muted, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                        'مفيش محلات متاحة دلوقتي — اسحب لتحت عشان تحدّث القايمة',
                        style: caption),
                  ),
                ],
              ),
            ),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(
                title: live.active ? 'المطاعم' : 'الأكثر طلبًا',
                action: 'عرض الكل',
                onAction: () => onGoToTab(_tabRestaurants)),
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
          // «الأقرب إليك» تظهر فقط لو قايمتها مختلفة فعلًا عن قايمة «المطاعم»؛
          // من غير مسافة من السيرفر القايمتين بيتطابقوا فكان القسم بيتكرر بنفس الكروت.
          if (!_sameAsMainList) ...[
            const SizedBox(height: 20),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SectionHeader(
                  title: 'الأقرب إليك',
                  action: 'عرض الكل',
                  onAction: () => onGoToTab(_tabRestaurants)),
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
        ],
        const SizedBox(height: 110), // room for floating nav + cart bar
      ],
    );
  }

  /// a19 hero offer card — full-width photo, navy wash, orange title,
  /// one CTA. Carries the تجريبي badge in live mode (the copy is demo).
  Widget _heroCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _heroTap(_hero.$5),
          borderRadius: BorderRadius.circular(20),
          child: Container(
            height: 168,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                  color: AppColors.navy.withValues(alpha: 0.18),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.asset(_hero.$1, fit: BoxFit.cover),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        AppColors.navy.withValues(alpha: 0.92),
                        AppColors.navy.withValues(alpha: 0.55),
                        Colors.transparent,
                      ],
                      begin: Alignment.centerRight,
                      end: Alignment.centerLeft,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(_hero.$2,
                          style: t(21,
                              weight: FontWeight.w900, color: AppColors.orange)),
                      const SizedBox(height: 4),
                      Text(_hero.$3,
                          style: t(13,
                              weight: FontWeight.w600, color: Colors.white)),
                      const SizedBox(height: 14),
                      SizedBox(
                        height: 38,
                        child: FilledButton(
                          onPressed: () => _heroTap(_hero.$5),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 18),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text(_hero.$4,
                              style: t(13,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
                if (live.active)
                  const Positioned(top: 12, left: 12, child: DemoBadge()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// مدخلات الوصول السريع: a19 الافتراضية، أو اللي الإدارة ظبطته
  /// (main: /api/home-sections: name/description/visible/order) لو موجود.
  List<(IconData, Color, Color, String, String, VoidCallback)> _hubEntries() {
    final defs = <String, (IconData, Color, Color, String, String, VoidCallback)>{
      'med': (
        Icons.local_pharmacy_outlined,
        const Color(0xFF00B8A9),
        const Color(0xFF0B6B61),
        'صحة',
        'روشتتك، صيدليات منطقتك، الدكاترة والمعامل',
        () => widget.onGoToTab(_tabHealth)
      ),
      'souq': (
        Icons.storefront_outlined,
        AppColors.navy2,
        AppColors.navy,
        'السوق',
        'متاجر وإعلانات المنطقة',
        () => widget.onGoToTab(_tabMarket)
      ),
      'svc': (
        Icons.restaurant_outlined,
        AppColors.orange,
        AppColors.orangeDark,
        'المطاعم',
        'مطاعم ومنيو قريب منك',
        () => widget.onGoToTab(_tabRestaurants)
      ),
      'dlv': (
        Icons.delivery_dining_outlined,
        AppColors.navy,
        AppColors.navy2,
        'التوصيل',
        'اطلب مندوب يوصّل حاجتك',
        () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => DeliveryPage(regionName: live.regionCenterName)))
      ),
    };
    final saved = _sections;
    if (saved == null) return defs.values.toList();
    final out = <(IconData, Color, Color, String, String, VoidCallback)>[];
    for (final s in [...saved]..sort((a, b) => ((a['order'] as num?) ?? 0).compareTo((b['order'] as num?) ?? 0))) {
      final d = defs['${s['key']}'];
      if (d == null) continue;
      if (s['visible'] == false) continue;
      final name = '${s['name'] ?? ''}'.trim();
      final desc = '${s['description'] ?? ''}'.trim();
      out.add((d.$1, d.$2, d.$3, name.isEmpty ? d.$4 : name, desc.isEmpty ? d.$5 : desc, d.$6));
    }
    return out.isEmpty ? defs.values.toList() : out;
  }

  /// كارت حملة من الإدارة: صورة + عنوان + وصف، والضغط بيفتح الوجهة.
  Widget _campaignCard(Map c) {
    final id = (c['id'] as num?)?.toInt() ?? 0;
    final href = '${c['href'] ?? ''}';
    return SizedBox(
      width: 280,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openCampaign(href, c['external'] == true),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (c['image_url'] != null && id > 0)
                Image.network(live.client.campaignImageUrl(id),
                    height: 92, width: double.infinity, fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(height: 92, color: AppColors.cream))
              else
                Container(height: 92, color: AppColors.cream),
              Padding(
                padding: const EdgeInsets.all(10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${c['title'] ?? ''}', style: bodyBold, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if ('${c['description'] ?? ''}'.isNotEmpty)
                    Text('${c['description']}', style: caption, maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// وجهة الحملة: مسارات main بترجع روابط الويب؛ بنحوّلها لتابات التطبيق،
  /// والروابط الخارجية/واتساب بتتفتح بره التطبيق.
  void _openCampaign(String href, bool external) {
    if (external || href.startsWith('http')) {
      launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
      return;
    }
    if (href.startsWith('/market')) return widget.onGoToTab(_tabMarket);
    if (href.startsWith('/shops')) return widget.onGoToTab(_tabRestaurants);
    if (href.startsWith('/pharmacy') || href.contains('section=medical')) {
      return widget.onGoToTab(_tabHealth);
    }
    if (href.contains('section=delivery')) {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DeliveryPage(regionName: live.regionCenterName)));
      return;
    }
    if (href.contains('section=services')) return widget.onGoToTab(_tabHealth);
  }

  /// a19 hub entry — the same shape as the صحة and ماركت hubs: a big
  /// rounded icon, a title, one line under it, and wide spacing.
  Widget _hubCard({
    required IconData icon,
    required Color from,
    required Color to,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    bool showDemo = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        onTap: onTap,
        padding: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              IconTile(
                  icon: icon,
                  from: from,
                  to: to,
                  size: 58,
                  iconSize: 29,
                  radius: 16),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(title,
                            style: t(17,
                                weight: FontWeight.w800,
                                color: AppColors.navy)),
                        if (showDemo && live.active) ...[
                          const SizedBox(width: 8),
                          const DemoBadge(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle, style: caption),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_outlined,
                  color: AppColors.muted, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  Widget _headerCircle(
      {required IconData icon,
      required VoidCallback onTap,
      bool dot = false,
      int badge = 0}) {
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
                    child: Text('$badge',
                        style: t(10,
                            weight: FontWeight.w800, color: Colors.white)),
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
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => RestaurantPage(cart: cart, restaurant: r))),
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
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: r.open ? AppColors.green : AppColors.muted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(r.open ? 'مفتوح' : 'مغلق',
                          style: t(10,
                              weight: FontWeight.w800,
                              color: Colors.white)),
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
                      const Icon(Icons.location_on_outlined,
                          size: 14, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(r.region,
                            style: captionBold,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 6),
                      Text('${r.itemCount} صنف',
                          style: captionBold, maxLines: 1),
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
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => RestaurantPage(cart: cart, restaurant: r))),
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
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: r.open ? AppColors.green : AppColors.muted,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(r.open ? 'مفتوح' : 'مغلق',
                          style: t(10,
                              weight: FontWeight.w800,
                              color: Colors.white)),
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
                      const Icon(Icons.location_on_outlined,
                          size: 14, color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(r.region,
                            style: captionBold,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                      const SizedBox(width: 6),
                      Text('${r.itemCount} صنف',
                          style: captionBold, maxLines: 1),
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
