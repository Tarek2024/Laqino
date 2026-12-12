import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'add_listing.dart';
import 'my_listings_live.dart';
import 'favorites.dart';
import 'chat_thread.dart';
import '../cart.dart';
import 'restaurants.dart';
import '../photo_viewer.dart';
import '../region_badge.dart';

/// a15 — market "contact seller": opens the in-app chat thread for the
/// ad. WhatsApp is cancelled — the number is never opened in any
/// external app and never dialled. Connected mode opens/creates the
/// real thread (POST /api/listings/<id>/chat); demo mode uses the
/// local store.
Future<void> _contactSeller(BuildContext context, MarketAd ad) async {
  // محادثة البائع فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء.
  if (!requireLogin(context, action: tr('التواصل مع البائع'))) return;
  final thread = await chatStore.openForListing(context, ad);
  if (thread == null || !context.mounted) return;
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ChatThreadScreen(thread: thread)));
}

/// a14d (تصميم محمد) — شيب «مميز» الذهبي للإعلانات المميزة، على كارت
/// السوق وفي صفحة الإعلان. ذهبي مصمت (0xFFC9A227) بنص أبيض — متميز عن
/// البادج الأخضر والأزرار البرتقالية. بلا أيقونة نجمة (مفيش تقييمات).
/// القراءة لايف من حقل featured الحقيقي في الـ API.
Widget _featuredChip({double size = 10}) {
  final large = size > 10;
  return Container(
    padding: EdgeInsets.symmetric(
        horizontal: large ? 10 : 8, vertical: large ? 5 : 3),
    decoration: BoxDecoration(
      color: AppColors.gold,
      borderRadius: BorderRadius.circular(large ? 8 : 6),
    ),
    child: Text('مميز',
        style:
            t(size, weight: FontWeight.w800, color: AppColors.onGold)),
  );
}

/// Screen 4a — Market tab: 2-column ad grid, Hero cards, filter sheet,
/// skeleton loaders + pull-to-refresh.
class MarketTab extends StatefulWidget {
  final CartModel? cart;
  const MarketTab({super.key, this.cart});

  @override
  State<MarketTab> createState() => _MarketTabState();
}

class _MarketTabState extends State<MarketTab> {
  String _chip = 'الكل';
  String _query = '';
  String _sort = 'الأحدث';
  bool _loading = true;
  int _tab = 0; // 0 = السوق (ads grid), 1 = المحلات (shops list)
  List<String> get chips => marketChips;
  static const sorts = ['الأحدث', 'السعر: من الأقل', 'السعر: من الأعلى'];
  final Set<String> _favs = {};
  // حقل البحث: Controller + FocusNode صريحين عشان الشريط كله يركّز
  // على الحقل، والمسح يرجع كل الإعلانات.
  final _searchCtl = TextEditingController();
  final _searchFocus = FocusNode();

  void _favTick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    favoriteIds.removeListener(_favTick);
    _searchCtl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  /// مسح البحث: بيرجّع كل الإعلانات ويسيب التركيز جوه الحقل.
  void _clearSearch() {
    _searchCtl.clear();
    setState(() => _query = '');
    _searchFocus.requestFocus();
  }

  @override
  void initState() {
    super.initState();
    favoriteIds.addListener(_favTick);
    if (live.browsing) {
      loadFavoriteIds();
    }
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _loading = false);
    });
    if (live.browsing) _loadMarketTab();
  }

  bool _marketFailed = false;

  /// التاب بيحمّل الإعلانات بنفسه؛ لو فشل بيعرض خطأ بإعادة محاولة بدل فاضي.
  Future<void> _loadMarketTab() async {
    setState(() => _marketFailed = false);
    try {
      await live.loadMarket();
    } catch (_) {
      _marketFailed = true;
    }
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    if (live.browsing) {
      try {
        await live.loadMarket();
      } catch (_) {}
    } else {
      await Future.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) return;
    setState(() => _loading = false);
    showAppSnack(context, 'تم تحديث إعلانات السوق',
        icon: Icons.check_circle_outlined);
  }

  List<MarketAd> get _list {
    var list = _chip == 'الكل'
        ? List<MarketAd>.from(marketAds)
        : marketAds.where((a) => a.cat == _chip).toList();
    if (_query.isNotEmpty) {
      // البحث بيغطي العنوان والقسم والمنطقة، وبيتجاهل اختلافات الكتابة
      // (عربيه/عربية، التشكيل، حروف كبيرة/صغيرة) عشان النتيجة متبقاش فاضية غلط.
      list = list
          .where((a) =>
              searchMatches(a.title, _query) ||
              searchMatches(a.cat, _query) ||
              searchMatches(a.area, _query))
          .toList();
    }
    if (_sort == 'السعر: من الأقل') {
      list.sort((a, b) => a.price.compareTo(b.price));
    } else if (_sort == 'السعر: من الأعلى') {
      list.sort((a, b) => b.price.compareTo(a.price));
    }
    return list;
  }

  void _openFilterSheet() {
    var picked = _sort;
    showModalBottomSheet(
      context: context,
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
              Text('ترتيب الإعلانات', style: titleLg),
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
                label: 'تطبيق الترتيب',
                icon: Icons.sort_outlined,
                onTap: () {
                  setState(() => _sort = picked);
                  Navigator.of(sheetCtx).pop();
                  showAppSnack(context, trArgs('تم تطبيق الترتيب: {0}', [picked]),
                      icon: Icons.sort_outlined);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openQuickView(MarketAd ad) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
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
            SizedBox(
              height: 150,
              child: FoodPhoto(
                asset: ad.photo,
                seed: ad.title,
                icon: ad.icon,
                iconSize: 52,
                radius: const BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(ad.title, style: titleLg)),
                      priceText(ad.price, size: 18, color: AppColors.orange),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // Live listings: seller + category (real server
                  // fields). No area/time comes back — the old
                  // "منذ ساعتين" was invented, so it is gone in live.
                  Row(
                    children: [
                      Icon(
                          ad.seller != null
                              ? Icons.person_outlined
                              : Icons.location_on_outlined,
                          size: 14,
                          color: AppColors.muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                            ad.seller != null
                                ? trArgs('البائع: {0} • {1}', [ad.seller, ad.cat])
                                : '${ad.area} • ${ad.cat}',
                            style: caption,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ),
                    ],
                  ),
                  // Server description when the listing has one;
                  // nothing invented when it does not.
                  if (ad.seller != null && ad.desc != null) ...[
                    const SizedBox(height: 6),
                    Text(ad.desc!, style: body),
                  ] else if (ad.seller == null) ...[
                    const SizedBox(height: 6),
                    Text(trArgs('حالة ممتازة، استخدام خفيف. المعاينة في {0} والتواصل من الشات في أي وقت.', [ad.area]),
                        style: body),
                  ],
                  const SizedBox(height: 16),
                  if (ad.seller != null)
                    OrangeButton(
                      label: 'تواصل مع البائع',
                      icon: Icons.chat_outlined,
                      color: AppColors.green,
                      height: 48,
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        _contactSeller(context, ad);
                      },
                    )
                  else
                    Row(
                      children: [
                        Expanded(
                          child: OrangeButton(
                            label: 'عرض التفاصيل الكاملة',
                            height: 48,
                            onTap: () {
                              Navigator.of(sheetCtx).pop();
                              Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) =>
                                      ProductPage(ad: ad)));
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        TonalButton(
                          label: 'تواصل مع البائع',
                          icon: Icons.chat_outlined,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            _contactSeller(context, ad);
                          },
                        ),
                      ],
                    ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Gold-framed mini card for the مميز strip (featured listings).
  Widget _featuredCard(MarketAd ad) {
    return Container(
      width: 150,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFF5B02E), width: 2),
        boxShadow: const [
          BoxShadow(
              color: Color(0x33F5B02E), blurRadius: 10, offset: Offset(0, 4)),
        ],
      ),
      child: AppCard(
        padding: EdgeInsets.zero,
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => ProductPage(ad: ad))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FoodPhoto(
              asset: ad.photo,
              seed: ad.title,
              icon: ad.icon,
              iconSize: 34,
              height: 92,
              radius: const BorderRadius.only(
                topLeft: Radius.circular(14),
                topRight: Radius.circular(14),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ad.title,
                      style: t(12, weight: FontWeight.w800),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  priceText(ad.price, size: 13, color: AppColors.orange),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shopsList() {
    // Live mode: the shops tab shows the server's real shops
    // (loaded by live.loadShops), not the demo directory below.
    final shops = live.browsing
        ? restaurants
            .map((r) => Shop(r.name, r.type, r.region, r.address,
                r.itemCount, r.icon, r.from, r.to,
                open: r.open, coverImage: r.coverImage))
            .toList()
        : marketShops;
    if (shops.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 110),
        children: const [
          EmptyState(
            icon: Icons.store_outlined,
            title: 'مفيش محلات معروضة دلوقتي',
            note: 'المحلات المعتمدة بس اللي بتظهر هنا.',
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
      itemCount: shops.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final shop = shops[i];
        return AppCard(
          onTap: () {
            if (live.browsing && i < restaurants.length) {
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => RestaurantPage(
                      cart: widget.cart ?? CartModel(),
                      restaurant: restaurants[i])));
            } else {
              showAppSnack(context, trArgs('جاري فتح "{0}"...', [shop.name]),
                  icon: Icons.store_outlined);
            }
          },
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [shop.from, shop.to],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(shop.icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, style: t(14, weight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(shop.type, style: caption),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        StatPill(
                            icon: Icons.location_on_outlined,
                            value: shop.region,
                            color: AppColors.navy2),
                        const SizedBox(width: 6),
                        StatPill(
                            icon: Icons.restaurant_menu_outlined,
                            value: trArgs('{0} صنف', [shop.itemCount]),
                            color: AppColors.orange),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: shop.open ? AppColors.greenSoft : AppColors.line,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(shop.open ? 'مفتوح' : 'مغلق',
                    style: t(11,
                        weight: FontWeight.w800,
                        color: shop.open
                            ? AppColors.green
                            : AppColors.muted)),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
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
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('السوق',
                            style: t(22,
                                weight: FontWeight.w800, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(
                            trArgs('{0} إعلان', [marketAds.length]),
                            style: t(13,
                                weight: FontWeight.w600,
                                color: Colors.white70)),
                        // السوق: region_id اختياري — لو السيرفر رد needs_region
                        // يبقى اللي معروض كل الإعلانات مش إعلانات منطقتك.
                        if (live.browsing && live.marketNeedsRegion)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              tr('بنعرض كل الإعلانات — اختار منطقتك عشان نشوف اللي قريب منك'),
                              key: const Key('market_needs_region'),
                              style: t(12,
                                  weight: FontWeight.w600,
                                  color: Colors.white70),
                            ),
                          ),
                      ],
                    ),
                  ),
                  // مفضلتي وإعلاناتي: بيانات حساب — للحساب الحقيقي بس.
                  if (live.active)
                    IconButton(
                      key: const Key('market_favorites'),
                      tooltip: tr('مفضلتي'),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FavoritesScreen())),
                      icon: const Icon(Icons.favorite_border, color: Colors.white),
                    ),
                  if (live.active)
                    IconButton(
                      key: const Key('market_my_listings'),
                      tooltip: tr('إعلاناتي'),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyListingsPage())),
                      icon: const Icon(Icons.list_alt_outlined, color: Colors.white),
                    ),
                  FilledButton.icon(
                    // a15b — demo mode opens the in-app add-listing
                    // screen (the contact-method choice lives there).
                    // a15-live — live mode opens the same screen wired
                    // to the real API (POST /listings + /listings/images);
                    // on publish we refresh so the pending listing shows.
                    onPressed: () async {
                      // إعلان = فعل تنفيذي: الزائر بياخد رسالة الدخول.
                      if (!requireLogin(context, action: tr('إضافة إعلان'))) return;
                      final published =
                          await Navigator.of(context).push<bool>(
                              MaterialPageRoute(
                                  builder: (ctx) {
                                    AppLangScope.of(ctx);
                                    return const AddListingScreen();
                                  }));
                      // Published → demo: the new ad is already at
                      // the top of marketAds; live: reload listings.
                      if (published == true && mounted) {
                        if (live.browsing) {
                          _refresh();
                        } else {
                          setState(() {});
                        }
                      }
                    },
                    icon: const Icon(Icons.add_outlined, size: 18),
                    label: Text('أضف إعلان جديد',
                        style: t(13, weight: FontWeight.w800)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: AppColors.card,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              // شريط البحث: الضغط على أي حتة فيه (الأيقونة والحواف) بيركّز
              // على الحقل. قبل كده الضغط بره الحقل نفسه مكانش بيعمل حاجة،
              // ومكانش فيه زرار يمسح البحث غير المسح حرف حرف.
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _searchFocus.requestFocus(),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                      color: AppColors.card,
                      borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    const Icon(Icons.search_outlined, color: AppColors.orange),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const Key('market_search'),
                        controller: _searchCtl,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        onChanged: (v) => setState(() => _query = v.trim()),
                        onSubmitted: (_) => _searchFocus.unfocus(),
                        onTapOutside: (_) => _searchFocus.unfocus(),
                        decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            hintText: tr('دوّر على عربية، لبس، موبايل...'),
                            hintStyle: t(13, color: AppColors.muted)),
                      ),
                    ),
                    if (_query.isNotEmpty)
                      IconButton(
                        key: const Key('market_search_clear'),
                        tooltip: tr('امسح البحث'),
                        visualDensity: VisualDensity.compact,
                        onPressed: _clearSearch,
                        icon: Icon(Icons.close,
                            size: 18, color: AppColors.muted),
                      ),
                  ]),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const SizedBox(height: 12),
        if (_tab == 0)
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
                const SizedBox(width: 4),
                FilledButton.tonalIcon(
                  onPressed: _openFilterSheet,
                  icon: const Icon(Icons.tune_outlined, size: 18),
                  label:
                      Text('ترتيب', style: t(13, weight: FontWeight.w700)),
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
        // Featured strip (المرحلة 30) — live souq tab only:
        // admin-highlighted listings on a gold horizontal row, like
        // the web market's .feat-row. Demo mode has no featured ads.
        // (Chip styling to be aligned with Mohamed's design chip.)
        if (_tab == 0 && live.browsing && live.featuredAds.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: Row(
              children: [
                const Icon(Icons.star, size: 16, color: Color(0xFFF5B02E)),
                const SizedBox(width: 4),
                Text('مميز', style: t(14, weight: FontWeight.w900)),
              ],
            ),
          ),
          SizedBox(
            height: 176,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: live.featuredAds.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => _featuredCard(live.featuredAds[i]),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Expanded(
          child: _tab == 1
              ? _shopsList()
              : (_loading && live.browsing)
              ? GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: 6,
                  itemBuilder: (_, __) => const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(height: 130),
                      SizedBox(height: 10),
                      SkeletonBox(height: 14, width: 110),
                      SizedBox(height: 6),
                      SkeletonBox(height: 14, width: 70),
                    ],
                  ),
                )
              : (list.isEmpty && live.browsing && _marketFailed)
              ? ListView(
                  key: const Key('market_error'),
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 110),
                  children: [
                    const EmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'تعذّر تحميل إعلانات السوق',
                      note: 'اتأكد من النت وجرّب تاني.',
                    ),
                    Center(
                      child: TextButton(
                          key: const Key('market_retry'),
                          onPressed: _loadMarketTab,
                          child: Text('إعادة المحاولة',
                              style: t(13,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange))),
                    ),
                  ],
                )
              : list.isEmpty
              ? ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 110),
                  children: [
                    // بحث مفيش عليه نتيجة ≠ سوق فاضي: لازم رسالة تقول كده
                    // وزرار يمسح البحث بدل ما المستخدم يقعد يمسح حرف حرف.
                    if (_query.isNotEmpty) ...[
                      EmptyState(
                        icon: Icons.search_off_outlined,
                        title: trArgs('مفيش نتائج لـ «{0}»', [_query]),
                        note: tr('جرّب كلمة تانية أو امسح البحث.'),
                      ),
                      Center(
                        child: TextButton(
                            key: const Key('market_search_clear_empty'),
                            onPressed: _clearSearch,
                            child: Text(tr('امسح البحث'),
                                style: t(13,
                                    weight: FontWeight.w800,
                                    color: AppColors.orange))),
                      ),
                    ] else
                      const EmptyState(
                        icon: Icons.storefront_outlined,
                        title: 'مفيش إعلانات في السوق دلوقتي',
                        note: 'أول ما حد ينشر إعلان هيظهر هنا.',
                      ),
                  ],
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  color: AppColors.orange,
                  backgroundColor: AppColors.card,
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final ad = list[i];
                      final fav = ad.listingId != null ? favoriteIds.value.contains(ad.listingId) : _favs.contains(ad.title);
                      // Featured listings (المرحلة 30) get the gold
                      // frame like the web market's .fc cards.
                      return Container(
                        decoration: ad.featured
                            ? BoxDecoration(
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                    color: const Color(0xFFF5B02E),
                                    width: 2),
                                boxShadow: const [
                                  BoxShadow(
                                      color: Color(0x33F5B02E),
                                      blurRadius: 12,
                                      offset: Offset(0, 4)),
                                ],
                              )
                            : null,
                        child: AppCard(
                        padding: EdgeInsets.zero,
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    ProductPage(ad: ad))),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Hero(
                                tag: 'ad-${ad.listingId ?? ad.title}',
                                child: FoodPhoto(
                                  asset: ad.photo,
                                  seed: ad.title,
                                  icon: ad.icon,
                                  iconSize: 46,
                                  radius: const BorderRadius.only(
                                    topLeft: Radius.circular(16),
                                    topRight: Radius.circular(16),
                                  ),
                                  child: Stack(
                                    children: [
                                      if (ad.featured || ad.badge != null)
                                        Positioned(
                                          top: 8,
                                          right: 8,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.end,
                                            children: [
                                              if (ad.featured)
                                                _featuredChip(),
                                              if (ad.featured &&
                                                  ad.badge != null)
                                                const SizedBox(height: 4),
                                              if (ad.badge != null)
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                          horizontal: 8,
                                                          vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.green,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: Text(ad.badge!,
                                                      style: t(10,
                                                          weight:
                                                              FontWeight.w800,
                                                          color:
                                                              Colors.white)),
                                                ),
                                            ],
                                          ),
                                        ),
                                      Positioned(
                                        top: 8,
                                        left: 8,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: () async {
                                              if (live.browsing && ad.listingId != null) {
                                                final now = await toggleFavorite(context, ad.listingId!);
                                                if (mounted) {
                                                  setState(() {});
                                                  showAppSnack(context, now ? trArgs('تمت إضافة "{0}" للمفضلة', [ad.title]) : trArgs('تمت إزالة "{0}" من المفضلة', [ad.title]), icon: Icons.favorite_outlined);
                                                }
                                                return;
                                              }
                                              setState(() {
                                                fav ? _favs.remove(ad.title) : _favs.add(ad.title);
                                              });
                                              showAppSnack(
                                                  context,
                                                  fav
                                                      ? trArgs('تمت إزالة "{0}" من المفضلة', [ad.title])
                                                      : trArgs('تمت إضافة "{0}" للمفضلة', [ad.title]),
                                                  icon: Icons.favorite_outlined);
                                            },
                                            borderRadius:
                                                BorderRadius.circular(15),
                                            child: Ink(
                                              width: 30,
                                              height: 30,
                                              decoration: BoxDecoration(
                                                color: AppColors.card,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                  fav
                                                      ? Icons.favorite_outlined
                                                      : Icons.favorite_border,
                                                  size: 16,
                                                  color: fav
                                                      ? AppColors.red
                                                      : AppColors.muted),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (live.browsing && ad.listingId != null)
                                        Positioned(
                                          top: 8,
                                          left: 44,
                                          child: Material(
                                            color: Colors.transparent,
                                            child: InkWell(
                                              key: Key('share_card_${ad.listingId}'),
                                              onTap: () => shareListing(context, title: ad.title, price: ad.price, id: ad.listingId!),
                                              borderRadius: BorderRadius.circular(15),
                                              child: Ink(
                                                width: 30,
                                                height: 30,
                                                decoration: BoxDecoration(color: AppColors.card, shape: BoxShape.circle),
                                                child: Icon(Icons.share_outlined, size: 16, color: AppColors.muted),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Long-press hint handled by the card itself:
                            InkWell(
                              onLongPress: () => _openQuickView(ad),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(ad.title,
                                        style: t(13, weight: FontWeight.w800),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    if (ad.outOfRegion &&
                                        (ad.regionName ?? '').isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 3),
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.centerStart,
                                          child: RegionBadge(
                                              name: ad.regionName!,
                                              compact: true),
                                        ),
                                      ),
                                    const SizedBox(height: 2),
                                    // Live listings carry the seller
                                    // name (no area comes back from the
                                    // server); preview ads show the area.
                                    Row(
                                      children: [
                                        Icon(
                                            ad.seller != null
                                                ? Icons.person_outlined
                                                : Icons.location_on_outlined,
                                            size: 12,
                                            color: AppColors.muted),
                                        const SizedBox(width: 2),
                                        Expanded(
                                          child: Text(
                                              ad.seller != null
                                                  ? trArgs('البائع: {0}', [ad.seller])
                                                  : ad.area,
                                              style: caption,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    priceText(ad.price,
                                        size: 14, color: AppColors.orange),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// Screen 4b — Product details page (Hero target).
class ProductPage extends StatefulWidget {
  final MarketAd ad;
  const ProductPage({super.key, required this.ad});

  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  final _gallery = PageController();
  int _page = 0;

  MarketAd get ad => widget.ad;

  /// كل صور الإعلان بالترتيب (أولها الصورة الرئيسية).
  List<String> get _photos => ad.photos;

  @override
  void dispose() {
    _gallery.dispose();
    super.dispose();
  }

  /// ضغطة على الصورة تفتح العارض ملء الشاشة على نفس الصورة اللي هو واقف
  /// عليها، والسحب جوه العارض بيقلّب بين كل الصور.
  void _openViewer() {
    final photos = _photos;
    if (photos.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PhotoViewerPage(
              photos: photos,
              initialIndex: _page,
              seed: ad.title,
              icon: ad.icon,
            )));
  }

  Widget _photo(String? asset) => FoodPhoto(
        asset: asset,
        seed: ad.title,
        icon: ad.icon,
        iconSize: 110,
        radius: const BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      );

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 260,
            child: Stack(
              children: [
                // معرض الإعلان: كل الصور بالسحب يمين/شمال، وأول صورة هي
                // الرئيسية (نفس الهيرو اللي في كارت السوق). الضغطة على أي
                // صورة تفتحها ملء الشاشة.
                Positioned.fill(
                  child: _photos.length > 1
                      ? PageView.builder(
                          key: const Key('detail_gallery'),
                          controller: _gallery,
                          itemCount: _photos.length,
                          onPageChanged: (i) => setState(() => _page = i),
                          itemBuilder: (_, i) => GestureDetector(
                            key: Key('detail_photo_$i'),
                            onTap: _openViewer,
                            child: Hero(
                              tag: i == 0
                                  ? 'ad-${ad.listingId ?? ad.title}'
                                  : 'ad-photo-${ad.listingId ?? ad.title}-$i',
                              child: _photo(_photos[i]),
                            ),
                          ),
                        )
                      : GestureDetector(
                          key: const Key('detail_photo_0'),
                          onTap: _openViewer,
                          child: Hero(
                            tag: 'ad-${ad.listingId ?? ad.title}',
                            child: _photo(ad.photo),
                          ),
                        ),
                ),
                PositionedDirectional(
                  top: 48,
                  start: 16,
                  child: IconButton(
                    // arrow_back_outlined بيتقلب لوحده في RTL (matchTextDirection)،
                    // فالسهم بيشاور صح في العربي (يمين) والإنجليزي (شمال).
                    icon: const Icon(Icons.arrow_back_outlined),
                    color: Colors.white,
                    // خلفية غامقة ثابتة + ظل: السهم بيبان على أي صورة فاتحة
                    // أو غامقة (كان أبيض على شفافية 0.2 فيختفي على صورة فاتحة).
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black.withValues(alpha: 0.6),
                      elevation: 3,
                      shadowColor: Colors.black54,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ),
                if (ad.featured || ad.badge != null)
                  Positioned(
                    top: 48,
                    left: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (ad.featured) _featuredChip(size: 12),
                        if (ad.featured && ad.badge != null)
                          const SizedBox(height: 6),
                        if (ad.badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(
                              color: AppColors.green,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(ad.badge!,
                                style: t(12,
                                    weight: FontWeight.w800,
                                    color: Colors.white)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // مؤشر المعرض تحت الصورة نفسها (مش فوقها): نقط + عدّاد 1/3 بألوان
          // الصفحة، فيبان على أي صورة فاتحة أو غامقة.
          if (_photos.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                key: const Key('detail_dots'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _photos.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      width: i == _page ? 20 : 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color:
                            i == _page ? AppColors.orange : AppColors.line,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  const SizedBox(width: 10),
                  Container(
                    key: const Key('detail_counter'),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.card,
                      border: Border.all(color: AppColors.line),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text('${_page + 1}/${_photos.length}',
                        textDirection: TextDirection.ltr,
                        style: t(11.5,
                            weight: FontWeight.w800, color: AppColors.ink)),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(ad.title, style: titleXl),
                          if (ad.outOfRegion &&
                              (ad.regionName ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: RegionBadge(name: ad.regionName!),
                            ),
                        ],
                      ),
                    ),
                    priceText(ad.price, size: 20, color: AppColors.orange),
                  ],
                ),
                const SizedBox(height: 6),
                // Live: seller + category (real server fields).
                // The "منذ ساعتين" / views row was invented — gone live.
                Row(
                  children: [
                    Icon(
                        ad.seller != null
                            ? Icons.person_outlined
                            : Icons.location_on_outlined,
                        size: 14,
                        color: AppColors.muted),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                          ad.seller != null
                              ? trArgs('البائع: {0} • {1}', [ad.seller, ad.cat])
                              : ad.area,
                          style: caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ),
                // Server description when the listing has one; the
                // hardcoded demo paragraph stays preview-only.
                if (ad.seller != null && ad.desc != null) ...[
                  const SizedBox(height: 16),
                  Text('تفاصيل الإعلان', style: titleMd),
                  const SizedBox(height: 8),
                  Text(ad.desc!, style: body),
                ] else if (ad.seller == null) ...[
                  const SizedBox(height: 16),
                  Text('تفاصيل الإعلان', style: titleMd),
                  const SizedBox(height: 8),
                  Text(
                    trArgs('حالة ممتازة، استخدام خفيف، السعر قابل للتفاوض البسيط. المعاينة في {0} والتواصل من الشات في أي وقت. البائع موثّق من لاقينو.', [ad.area]),
                    style: body,
                  ),
                ],
                const SizedBox(height: 16),
                AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: AppColors.cream,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: const Icon(Icons.person_outlined,
                            color: AppColors.orange, size: 28),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Live: the seller name from the server only.
                            // No invented name and no «موثّق» claim: an
                            // unknown seller is just «بائع».
                            // a15: an anonymous listing shows
                            // «مستخدم مجهول» instead of a name.
                            Text(
                                ad.anonymous
                                    ? 'مستخدم مجهول'
                                    : ad.seller != null
                                        ? ad.seller!
                                        : 'بائع',
                                style: titleSm),
                            // a15 — contact method for THIS listing:
                            // chat → the number is hidden entirely;
                            // phone/both → the number shows as text
                            // (never launched in any external app).
                            Text(
                              ad.contactMethod == ContactMethod.chat
                                  ? 'التواصل: شات فقط — الرقم مخفي'
                                  : (ad.phone == null || ad.phone!.isEmpty)
                                      ? trArgs('التواصل: {0}', [ad.contactMethod.label])
                                      : trArgs('التواصل: {0} • {1}', [ad.contactMethod.label, ad.phone]),
                              style: caption,
                            ),
                          ],
                        ),
                      ),
                      if (ad.seller == null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.greenSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text('موثّق',
                              style: t(11,
                                  weight: FontWeight.w800,
                                  color: AppColors.green)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      // Live: market listings are sold by contacting
                      // the seller directly.
                      child: OrangeButton(
                        label: 'تواصل مع البائع',
                        icon: Icons.chat_outlined,
                        color: AppColors.green,
                        onTap: () => _contactSeller(context, ad),
                      ),
                    ),
                    const SizedBox(width: 10),
                    if (live.browsing && ad.listingId != null) ...[
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: const Key('detail_share'),
                          onTap: () => shareListing(context, title: ad.title, price: ad.price, id: ad.listingId!),
                          borderRadius: BorderRadius.circular(12),
                          child: Ink(
                            width: 52,
                            height: 52,
                            decoration: BoxDecoration(color: AppColors.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.line)),
                            child: Icon(Icons.share_outlined, color: AppColors.heading),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    ValueListenableBuilder<Set<int>>(
                      valueListenable: favoriteIds,
                      builder: (context, ids, _) {
                        final isFav = ad.listingId != null && ids.contains(ad.listingId);
                        return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        key: const Key('detail_fav'),
                        onTap: () async {
                          if (live.browsing && ad.listingId != null) {
                            final now = await toggleFavorite(context, ad.listingId!);
                            if (context.mounted) showAppSnack(context, now ? trArgs('تمت إضافة "{0}" للمفضلة', [ad.title]) : trArgs('تمت إزالة "{0}" من المفضلة', [ad.title]), icon: Icons.favorite_outlined);
                            return;
                          }
                          showAppSnack(context, trArgs('تمت إضافة "{0}" للمفضلة', [ad.title]), icon: Icons.favorite_outlined);
                        },
                        onLongPress: (live.browsing && ad.listingId != null) ? () => _reportListing(context, ad) : null,
                        borderRadius: BorderRadius.circular(12),
                        child: Ink(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: AppColors.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: Icon(isFav ? Icons.favorite : Icons.favorite_border,
                              color: AppColors.red),
                        ),
                      ),
                    );
                      },
                    ),
                  ],
                ),
                SizedBox(height: 110),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _reportReasons = {
  'spam': 'مكرر أو إعلان مزعج',
  'scam': 'احتيال أو نصب',
  'prohibited': 'سلعة أو محتوى ممنوع',
  'wrong_info': 'بيانات أو صور مضللة',
  'sold': 'تم البيع ولم يُغلق الإعلان',
  'other': 'سبب آخر',
};

/// بلاغ عن إعلان (ضغطة مطوّلة على زر المفضلة في صفحة الإعلان).
Future<void> _reportListing(BuildContext context, MarketAd ad) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('بلّغ عن الإعلان'),
      children: [
        for (final e in _reportReasons.entries)
          SimpleDialogOption(key: Key('report_${e.key}'), onPressed: () => Navigator.pop(c, e.key), child: Text(e.value)),
      ],
    ),
  );
  if (reason == null || !context.mounted) return;
  try {
    await live.client.listingReport(ad.listingId!, reason);
    if (context.mounted) showAppSnack(context, 'وصلنا بلاغك، شكرًا');
  } catch (e) {
    if (context.mounted) showAppSnack(context, apiErrorText(e, fallback: 'تعذّر إرسال البلاغ'));
  }
}
