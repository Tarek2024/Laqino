import '../ui.dart';
import '../cart.dart';
import '../data.dart';
import '../guest_gate.dart';
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'directory_live.dart';
import 'med_sections.dart';
import 'package:url_launcher/url_launcher.dart';
import '../live.dart';
import 'search_live.dart';
import '../theme.dart';
import 'cart_page.dart';
import 'circle/circle_home.dart';
import 'delivery.dart';
import 'region.dart';
import 'restaurants.dart';
import 'market.dart';
import 'pharmacy_live.dart';
import '../net_image.dart';
import '../region_badge.dart';
import '../campaign_card.dart';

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
  /// الجرس: يفتح شاشة الإشعارات (مش تبويب حسابي).
  final VoidCallback? onBell;
  /// التاب ده هو الظاهر دلوقتي؟ بيستخدمه شريط الإعلانات عشان يوقف
  /// التقليب التلقائي وهو مش على الشاشة.
  final bool active;
  // a7 — region save returning 401 while changing the region from
  // the header pill routes back to login (via RootShell).
  final VoidCallback? onUnauthorized;
  const HomeTab(
      {super.key,
      required this.cart,
      required this.onGoToTab,
      this.onBell,
      this.onUnauthorized,
      this.active = true});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  bool _loading = true;
  String _sort = 'الكل';
  // Server fields only — no rating, no delivery time, no fee to sort by.
  static const _sorts = ['الكل', 'المفتوح أولًا', 'الأكثر أصنافًا', 'أبجديًا'];

  Timer? _notifTimer;
  // حملات/أقسام الرئيسية اللي الإدارة بتديرها (main). فاضية = تصميم a19 زي ما هو.
  List<Map> _campaigns = [];
  List<Map>? _sections;
  // الوصول السريع: عداد الضغطات لكل وجهة على الجهاز بس (shared_preferences، مفيش سيرفر)
  Map<String, int> _qaTaps = {};
  bool _labsOn = true;
  static const _qaPrefKey = 'quick_taps_v1';

  Future<void> _loadQuickPrefs() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final raw = sp.getString(_qaPrefKey);
      if (raw != null && raw.isNotEmpty) {
        final m = jsonDecode(raw) as Map;
        if (mounted) setState(() => _qaTaps = {for (final e in m.entries) '${e.key}': (e.value as num).toInt()});
      }
    } catch (_) {}
    if (live.browsing) {
      final f = await live.client.features();
      if (mounted && f != null) setState(() => _labsOn = f['labs'] != false);
    }
  }

  Future<void> _qaTap(String key, VoidCallback go) async {
    setState(() => _qaTaps = {..._qaTaps, key: (_qaTaps[key] ?? 0) + 1});
    go();
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(_qaPrefKey, jsonEncode(_qaTaps));
    } catch (_) {}
  }

  bool _sectionVisible(String key) {
    final s = _sections;
    if (s == null) return true;
    for (final x in s) {
      if ('${x['key']}' == key && x['visible'] == false) return false;
    }
    return true;
  }

  /// نفس قايمة شريط «صيدليات قريبة» (med_sections._stripItems).
  List<({String name, String addr, bool open, Pharmacy? ph, int id, String? img})> _pharmacyItems() => nearbyPharmacyItems();

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  /// الترتيب الافتراضي: صيدليات، دكاترة، معامل، مطاعم، السوق، دليفري، (الدايرة).
  /// بعدها بالأكتر استخدامًا على الجهاز؛ التعادل بالترتيب الافتراضي.
  List<({String key, IconData icon, Color color, String name, VoidCallback go})> _quickEntries() {
    final all = <({String key, IconData icon, Color color, String name, VoidCallback go})>[
      if (_sectionVisible('med'))
        (key: 'pharm', icon: Icons.local_pharmacy_outlined, color: const Color(0xFF00B8A9), name: 'صيدليات',
         go: () => _push(AllPharmaciesPage(items: _pharmacyItems()))),
      if (_sectionVisible('med'))
        (key: 'doctors', icon: Icons.medical_services_outlined, color: const Color(0xFF3F7CAC), name: 'دكاترة',
         go: () => _push(const DirectoryLivePage(kind: DirectoryKind.doctors))),
      if (_sectionVisible('med') && _labsOn)
        (key: 'labs', icon: Icons.biotech_outlined, color: const Color(0xFF7B61C9), name: 'معامل',
         go: () => _push(const DirectoryLivePage(kind: DirectoryKind.labs))),
      (key: 'rest', icon: Icons.restaurant_outlined, color: AppColors.orange, name: 'مطاعم',
       go: () {
         restaurantsChipReset.value++;
         widget.onGoToTab(_tabRestaurants);
       }),
      if (_sectionVisible('souq'))
        (key: 'market', icon: Icons.storefront_outlined, color: AppColors.navy2, name: 'السوق',
         go: () => widget.onGoToTab(_tabMarket)),
      if (_sectionVisible('dlv'))
        (key: 'dlv', icon: Icons.delivery_dining_outlined, color: AppColors.heading, name: 'اطلب دليفري',
         go: () {
           // طلب دليفري فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء.
           if (!requireLogin(context, action: tr('اطلب دليفري'))) return;
           _push(DeliveryPage(
               regionName: live.regionCenterName,
               regionSlug: live.regionCenterSlug,
               regionLat: live.regionCenterLat,
               regionLng: live.regionCenterLng));
         }),
      if (live.communityEnabled)
        (key: 'circle', icon: Icons.groups_outlined, color: AppColors.navy3, name: 'الدايرة',
         go: () {
           // الدايرة عضوية بأكواد دعوة: مش للزائر.
           if (!requireLogin(context, action: tr('الدايرة'))) return;
           _push(const CircleHomePage());
         }),
    ];
    final idx = {for (var i = 0; i < all.length; i++) all[i].key: i};
    final out = [...all]..sort((a, b) {
        final c = (_qaTaps[b.key] ?? 0).compareTo(_qaTaps[a.key] ?? 0);
        return c != 0 ? c : idx[a.key]!.compareTo(idx[b.key]!);
      });
    return out;
  }


  /// شريط أفقي بنفس مكوّن «صيدليات قريبة منك» (SectionHeader + PharmacyChip، ارتفاع 150).
  Widget _homeStrip({
    required String keyName,
    required String title,
    required String action,
    required VoidCallback onAction,
    required List<Widget> chips,
    required String emptyText,
    bool loading = false,
    bool failed = false,
    VoidCallback? onRetry,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          child: SectionHeader(title: title, action: action, onAction: onAction),
        ),
        if (chips.isEmpty && loading)
          Padding(
            key: Key('${keyName}_loading'),
            padding: const EdgeInsets.all(24),
            child: const Center(child: CircularProgressIndicator()),
          )
        else if (chips.isEmpty && failed)
          Padding(
            key: Key('${keyName}_error'),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(
                child: Column(children: [
              Text('تعذّر التحميل', style: caption, textAlign: TextAlign.center),
              TextButton(
                  key: Key('${keyName}_retry'),
                  onPressed: onRetry,
                  child: Text('إعادة المحاولة',
                      style: t(12,
                          weight: FontWeight.w800, color: AppColors.orange))),
            ])),
          )
        else if (chips.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AppCard(child: Text(emptyText, style: caption, textAlign: TextAlign.center)),
          )
        else
          SizedBox(
            height: 196,
            child: ListView.separated(
              key: Key(keyName),
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: chips.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) => chips[i],
            ),
          ),
      ],
    );
  }

  /// بعد الدواير: (4) مطاعم قريبة منك، (5) أحدث إعلانات السوق، (6) صيدليات قريبة منك.
  /// «مطاعم قريبة منك»: القايمة بتتحسب وقت البناء (getter) — جوه الـListenableBuilder
  /// تحت — مش قبله. إعادة تحميل القوايم بعد تغيير المنطقة بتوصل بإشعار live، والحساب
  /// برة الـbuilder كان بيسيب الشريط على قايمة المنطقة القديمة لحد أي rebuild غير متعلق
  /// بالمنطقة (عيب مؤكد 7 ديسمبر 2026).
  List<Restaurant> get _stripRestaurants {
    // قوايم منطقة الطلب الحالية بس (live.shopsForRegion)، مش القايمة العامة: بعد
    // تغيير المنطقة ممنوع تفضل شيبس المنطقة القديمة معروضة (مراجعة 8 ديسمبر 2026).
    // والشرط على live.browsing مش live.active عشان الزائر يشوف الشريط كمان (وضع الزائر، dce5d3c).
    final base = live.shopsForRegion;
    final all = _sorted(base); // مرتّبة بإعداد «ترتيب المطاعم» (زر الفلتر)
    return (live.browsing && base.any((r) => r.typeSlug == 'restaurants'))
        ? all.where((r) => r.typeSlug == 'restaurants').toList()
        : all;
  }

  /// صيدليات الشريط: نفس السبب — بتتحسب وقت البناء من live.
  get _stripPharmacyItems => _pharmacyItems();

  Widget _homeStrips() {
    return ListenableBuilder(
      listenable: live,
      builder: (_, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _homeStrip(
            keyName: 'home_strip_restaurants',
            title: 'مطاعم قريبة منك',
            action: 'كل المحلات',
            onAction: () {
              restaurantsChipReset.value++;
              widget.onGoToTab(_tabRestaurants);
            },
            chips: [
              for (final r in _stripRestaurants.take(12))
                PharmacyChip(
                  name: r.name,
                  addr: r.region,
                  open: r.open,
                  icon: Icons.restaurant_outlined,
                  imageUrl: r.coverImage,
                  category: 'مطاعم',
                  meta: r.itemCount > 0 ? trArgs('{0} صنف', [r.itemCount]) : null,
                  badge: r.outOfRegion && (r.outOfRegionName ?? '').isNotEmpty
                      ? RegionBadge(name: r.outOfRegionName!, compact: true)
                      : null,
                  onTap: () => _push(RestaurantPage(cart: widget.cart, restaurant: r)),
                )
            ],
            emptyText: 'مفيش مطاعم في منطقتك لسه',
            loading: live.browsing && live.shopsLoading,
            failed: live.browsing && live.shopsFailed,
            onRetry: _loadShopsSafe,
          ),
          if (_sectionVisible('souq'))
            _homeStrip(
              keyName: 'home_strip_market',
              title: 'أحدث إعلانات السوق',
              action: 'كل الإعلانات',
              onAction: () => widget.onGoToTab(_tabMarket),
              chips: [
                for (final a in live.marketForRegion.take(12))
                  PharmacyChip(
                    name: a.title,
                    addr: a.area,
                    open: false,
                    showStatus: false,
                    icon: Icons.sell_outlined,
                    imageUrl: a.photo,
                    category: 'السوق',
                    meta: a.price > 0 ? trArgs('{0} ج', [a.price]) : null,
                    // الضغطة تفتح صفحة الإعلان نفسه (زي كروت السوق)، مش تبويب السوق.
                    onTap: () => _push(ProductPage(ad: a)),
                  )
              ],
              emptyText: 'مفيش إعلانات في منطقتك لسه',
            ),
          if (_sectionVisible('med'))
            _homeStrip(
              keyName: 'home_strip_pharmacies',
              title: 'صيدليات قريبة منك',
              action: 'كل الصيدليات',
              onAction: () => _push(AllPharmaciesPage(items: _stripPharmacyItems)),
              chips: [
                for (final p in _stripPharmacyItems.take(12))
                  PharmacyChip(
                    name: p.name,
                    addr: p.addr,
                    open: p.open,
                    logoMode: true,
                    imageUrl: p.img,
                    // الضغطة تفتح صفحة الصيدلية نفسها (زي شريط تبويب صحة).
                    onTap: p.id > 0
                        ? () => _push(LivePharmacyPage(pharmacyId: p.id, name: p.name))
                        : () => _push(AllPharmaciesPage(items: _stripPharmacyItems)),
                  )
              ],
              emptyText: 'مفيش صيدليات معتمدة في منطقتك لسه',
              loading: live.browsing && live.nearbyLoading,
              failed: live.browsing && live.nearbyFailed,
              onRetry: _loadNearby,
            ),
        ],
      ),
    );
  }

  Widget _quickRow() {
    final es = _quickEntries();
    return SizedBox(
      key: const Key('quick_access_row'),
      height: 98,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: es.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final e = es[i];
          return InkWell(
            key: Key('qa_${e.key}'),
            borderRadius: BorderRadius.circular(16),
            onTap: () => _qaTap(e.key, e.go),
            child: SizedBox(
              width: 72,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(color: e.color, shape: BoxShape.circle),
                    child: Icon(e.icon, color: Colors.white, size: 26),
                  ),
                  const SizedBox(height: 6),
                  Text(e.name, style: caption, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadHomeAdmin() async {
    if (!live.browsing) return;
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
    _loadRxCartMirror();
    _loadHomeAdmin();
    _loadQuickPrefs();
    // الصفحة الرئيسية بتحمّل اللي بتعرضه بنفسها، مش بتستنى تاب «صحة» ولا «المحلات».
    if (live.browsing) {
      if (live.nearbyPharmacies.isEmpty && !live.nearbyLoading) _loadNearby();
      if (restaurants.isEmpty && !live.shopsLoading) _loadShopsSafe();
    }
    _notifTimer = Timer.periodic(const Duration(seconds: 60), (_) => live.refreshNotifCount());
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _loading = false);
    });
  }

  /// مرآة محطات الروشتات في السلة المحلية: عدّاد السلة بيقراها، ومن غيرها
  /// بيرجع صفر بعد إعادة فتح التطبيق لحد ما شاشة السلة تتفتح.
  Future<void> _loadRxCartMirror() async {
    if (!live.active) return;
    try {
      widget.cart.setRxReplies((await live.client.cart()).rxReplies);
    } catch (_) {/* السلة على السيرفر مش متاحة: المرآة زي ما هي */}
  }

  Future<void> _loadNearby() async {
    try {
      await live.loadNearbyPharmacies();
    } catch (_) {}
  }

  Future<void> _loadShopsSafe() async {
    try {
      await live.loadShops();
    } catch (_) {}
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    if (live.browsing) {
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

  List<Restaurant> _sorted(List<Restaurant> source) {
    final list = List<Restaurant>.from(source);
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
                  showAppSnack(context, trArgs('تم تطبيق الترتيب: {0}', [picked]),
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
    return RefreshIndicator(
      onRefresh: _refresh,
      color: AppColors.orange,
      backgroundColor: AppColors.card,
      // مفيش سيرفر = مفيش هيكل تحميل بيفضل على الشاشة: بنعرض المحتوى/الحالة الفاضية.
      child: (_loading && live.browsing) ? _skeletonList() : _contentList(),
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
                        color: AppColors.card,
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
                                  color: AppColors.heading)),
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
                  // Guest: no permanent dot (owner report 7 Dec 2026).
                  dot: !live.browsing && (live.userPhone?.isNotEmpty ?? false),
                  badge: live.browsing ? n : 0,
                  onTap: widget.onBell ?? () => onGoToTab(4),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: cart,
                builder: (_, __) => _headerCircle(
                  icon: Icons.shopping_cart_outlined,
                  badge: cart.totalCount,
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
              // Expanded: التحية واسم المستخدم في الإنجليزي أطول، وبدون
              // كده الـRow كان بيتجاوز عرض الشاشة.
              Expanded(
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      live.active
                          ? trArgs('أهلاً بك، {0}', [live.userName ?? ''])
                          : tr('أهلاً بك'),
                      style: t(20,
                          weight: FontWeight.w800, color: AppColors.heading)),
                  Text('اطلب اللي نفسك فيه من مكان واحد',
                      style: t(13, color: AppColors.muted)),
                ],
                ),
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
              onTap: () => live.browsing
                  ? Navigator.of(context).push(MaterialPageRoute(
                      builder: (ctx) {
                        AppLangScope.of(ctx);
                        return const SearchLivePage();
                      }))
                  : showAppSnack(context, 'اكتب اللي بتدوّر عليه',
                      icon: Icons.search_outlined),
              borderRadius: BorderRadius.circular(16),
              child: Ink(
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppColors.line),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.heading.withValues(alpha: 0.06),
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
                      icon: Icon(Icons.tune_outlined,
                          color: AppColors.heading, size: 22),
                      onPressed: _openFilterSheet,
                      tooltip: tr('فلترة'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        // حملات الرئيسية من الإدارة (main: /api/home-campaigns) — تظهر بس لو
        // الإدارة ضابطة حملات فعلًا؛ غير كده الرئيسية تفضل a19 بالظبط.
        if (_campaigns.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SectionHeader(title: 'عروض'),
          ),
          const SizedBox(height: 10),
          // كارت 16:9: الصورة مالية المربع، عنوان، وصف، وزرار واحد.
          // طريقة العرض (سحب / كارت واحد بيتقلب) بتتحدد من CampaignLayout هنا
          // وبس — الكارت نفسه مش عارف حاجة عن الحاوية.
          CampaignsSection(
            campaigns: _campaigns,
            onTap: _openCampaign,
            imageFor: _campaignImage,
            // قرار المالك (8 ديسمبر 2026): كارت واحد بيتقلب لوحده كل 6 ثواني،
            // وأول لمسة من المستخدم بتوقف التقليب نهائي.
            layout: CampaignLayout.single,
            autoRotate: true,
            visible: widget.active,
          ),
        ],
        const SizedBox(height: 20),
        // a19 — الوصول السريع: the three sections as big hub entries.
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: SectionHeader(title: 'الوصول السريع'),
        ),
        const SizedBox(height: 12),
        _quickRow(),
        _homeStrips(),
        const SizedBox(height: 110), // room for floating nav + cart bar
      ],
    );
  }

  /// صورة الإعلان من السيرفر (نفس الـendpoint اللي بيخدمها: /api/home-campaigns/<id>/image).
  ImageProvider? _campaignImage(Map c) {
    final id = (c['id'] as num?)?.toInt() ?? 0;
    if (id <= 0 || c['image_url'] == null) return null;
    return netImage(live.client.campaignImageUrl(id), cacheWidth: 1080);
  }

  /// وجهة الحملة. الروابط اللي بترجع من main هي روابط الويب
  /// (`/shops.html`, `/?screen=medical.prescription`, `/?section=delivery`…)،
  /// والتحويل لشاشة التطبيق في campaignTargetOf عشان يتغطى بالتست.
  ///
  /// كانت الدالة القديمة بتقرا `section=` بس، فإعلانات `screen=` (زي
  /// «محتاج دليفري؟» و«ابعت روشتتك») كانت بترجع من غير أي حاجة تحصل.
  void _openCampaign(Map c) {
    final href = '${c['href'] ?? ''}'.trim();
    final external = c['external'] == true;
    final target = external ? CampaignTarget.external : campaignTargetOf(href);
    switch (target) {
      case CampaignTarget.market:
        widget.onGoToTab(_tabMarket);
        return;
      case CampaignTarget.restaurants:
        widget.onGoToTab(_tabRestaurants);
        return;
      case CampaignTarget.health:
        widget.onGoToTab(_tabHealth);
        return;
      case CampaignTarget.account:
        widget.onGoToTab(4);
        return;
      case CampaignTarget.delivery:
        if (!requireLogin(context, action: tr('اطلب دليفري'))) return;
        _push(DeliveryPage(
            regionName: live.regionCenterName,
            regionSlug: live.regionCenterSlug,
            regionLat: live.regionCenterLat,
            regionLng: live.regionCenterLng));
        return;
      case CampaignTarget.external:
        if (href.isEmpty) return;
        launchUrl(Uri.parse(href), mode: LaunchMode.externalApplication);
        return;
      case CampaignTarget.web:
      case CampaignTarget.unknown:
        // مفيش شاشة جوه التطبيق للوجهة دي: بنفتحها على الويب بدل ما الضغط
        // يضيع من غير أي رد فعل (كان بيحصل كده قبل كده بصمت).
        final url = href.isEmpty
            ? 'https://laqino.tech/'
            : (href.startsWith('/') ? 'https://laqino.tech$href' : href);
        launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        return;
    }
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
            color: AppColors.card,
            shape: BoxShape.circle,
            border: Border.all(color: AppColors.line),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(child: Icon(icon, color: AppColors.heading, size: 20)),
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
                      border: Border.all(color: AppColors.card, width: 1.5),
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

}
