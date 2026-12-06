import 'dart:async';

import './ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'cart.dart';
import 'crash.dart';
import 'app_error_report.dart';
import 'i18n.dart';
import 'data.dart';
import 'live.dart';
import 'screens/add_listing.dart';
import 'screens/cart_page.dart';
import 'screens/chat_list.dart';
import 'screens/chat_thread.dart';
import 'screens/circle/circle_home.dart';
import 'screens/circle/delivery_code.dart';
import 'screens/circle/invite.dart';
import 'screens/circle/new_request.dart';
import 'screens/circle/penalties.dart';
import 'screens/circle/request_detail.dart';
import 'screens/circle/trust_points.dart';
import 'screens/circle/verification.dart';
import 'screens/courier_dashboard.dart';
import 'screens/delivery.dart';
import 'screens/drug_search.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/market.dart';
import 'screens/notifications.dart';
import 'screens/pharmacy.dart';
import 'screens/pharmacy_dashboard.dart';
import 'screens/pharmacy_storefront.dart';
import 'screens/profile.dart';
import 'screens/region.dart';
import 'screens/restaurants.dart';
import 'screens/shop_dashboard.dart';
import 'push.dart';
import 'theme.dart';
import 'flavor.dart';
import 'region_suggestion_bar.dart';

void main() {
  // كل خطأ في أي zone بيتسجل في «تقرير مشكلة» والتطبيق بيفضل شغال.
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    installErrorHandlers();
    // نسخة التطبيق (preview/app) — لازم قبل شاشة الدخول عشان الحماية.
    await AppFlavor.load();
    // قناة الإشعارات لازم تكون موجودة قبل أول إشعار من السيرفر
    // (laqino_alerts بأهمية عالية وصوت) — بتتنشأ من كود أندرويد في MainActivity.
    await Push.createChannels();
    // اللغة والوضع بيتحمّلوا قبل أول فريم: مفيش وميض ولا قلب اتجاه بعد الفتح.
    await AppSettings.instance.load();
    installApiErrorLocalizer();
    await live.init();
    runApp(const LaqinoConceptA());
  }, (error, stack) => CrashLog.record(error, stack, where: 'zone'));
}

class LaqinoConceptA extends StatelessWidget {
  const LaqinoConceptA({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppSettings.instance;
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        // الألوان بتتظبط قبل بناء الشجرة، فكل الشاشات بتقرأ الوضع الحالي.
        AppColors.use(s.dark ? darkPalette : lightPalette);
        return MaterialApp(
          navigatorKey: Push.navigatorKey,
          navigatorObservers: [RouteTracker.instance],
          scaffoldMessengerKey: Push.messengerKey,
          title: tr('لاقينو'),
          debugShowCheckedModeBanner: false,
          locale: s.locale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: s.dark ? ThemeMode.dark : ThemeMode.light,
          // الاتجاه بيتبع اللغة: عربي RTL وإنجليزي LTR، لكل الراوتس.
          builder: (context, child) {
            gTextScale = MediaQuery.textScalerOf(context).scale(1);
            return Directionality(
              textDirection: s.direction,
              child: child!,
            );
          },
          home: const RootShell(),
        );
      },
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  bool _loggedIn = false;
  // اختيار المنطقة إجباري: البوابة مشتقة من الحالة (مفيش منطقة = شاشة الاختيار)،
  // مش علم بيتظبط مرة واحدة وقت الدخول، فأي مسار يوصل لمنطقة فاضية بيقع عليها.
  bool get _regionGate => _loggedIn && !live.hasRegion;
  bool _hadRegion = live.hasRegion;

  void _onLive() {
    final has = live.hasRegion;
    if (has != _hadRegion) {
      _hadRegion = has;
      if (mounted) setState(() {});
    }
  }
  int _tab = 0;
  // التابات اللي اتفتحت مرة: الباقي مبنتبنيهوش، فالتبديل بين اللغة/الوضع
  // مش بيعيد بناء الخمس تابات مرة واحدة (IndexedStack بيبني كل الأبناء).
  final Set<int> _visited = {0};
  final CartModel _cart = CartModel.shared;

  static const _navItems = [
    ('الرئيسية', Icons.home_outlined),
    ('المحلات', Icons.restaurant_outlined),
    ('السوق', Icons.storefront_outlined),
    ('الصحة', Icons.health_and_safety_outlined),
    ('حسابي', Icons.person_outlined),
  ];
  List<({String label, IconData icon})> get _nav => [
        for (final n in _navItems) (label: tr(n.$1), icon: n.$2),
      ];

  // الوضع/اللغة اتغيروا: الشجرة تحت RootShell لازم تتبني تاني، وإلا الشاشة
  // اللي انت واقف عليها تفضل بألوان الوضع القديم (const RootShell مش بيتبني).
  void _onSettings() {
    // البالِت لازم يتظبط قبل إعادة البناء: لو استنينا AnimatedBuilder اللي
    // فوق، الشجرة دي ممكن تتبني الأول بالألوان القديمة وتفضل كده.
    AppColors.use(AppSettings.instance.dark ? darkPalette : lightPalette);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    AppSettings.instance.addListener(_onSettings);
    live.addListener(_onLive);
    unauthorizedTick.addListener(_onUnauthorized);
    // Preview deep links (dev only): ?tab=2&page=cart
    final qp = Uri.base.queryParameters;
    // جلسة اتسترجعت في live.init (توكن محفوظ + /me نجح) → ندخل على طول من غير شاشة الدخول
    if (live.active && live.client.token != null) {
      _loggedIn = true;
    }
    final tab = int.tryParse(qp['tab'] ?? '');
    if (tab != null && tab >= 0 && tab <= 4) {
      _tab = tab;
      _visited.add(tab);
    }
    final page = qp['page'];
    if (page != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        switch (page) {
          case 'cart':
            Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => CartPage(cart: _cart)));
          // a6 deep links (dev only): delivery request screen
          // (?page=delivery&map=canvas forces the canvas map), the
          // drug-availability search (?page=drugsearch&q=بانادول)
          // and the pharmacy storefront (?page=storefront).
          case 'delivery':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => DeliveryPage(
                    forceCanvas: qp['map'] == 'canvas',
                    regionName: live.regionCenterName,
                    regionSlug: live.regionCenterSlug)));
          case 'drugsearch':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    DrugSearchPage(initialQuery: qp['q'] ?? '')));
          // a7 deep link (dev only): region screen
          // (?page=region&gps=clear|ambiguous|unspecified|denied).
          case 'region':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RegionScreen(
                      onSaved: () => Navigator.of(context).maybePop(),
                      onUnauthorized: () =>
                          Navigator.of(context).maybePop(),
                    )));
          // asm1 deep links (dev only): the 5 circle screens
          // (?page=circle | circle-invite | circle-new |
          //  circle-request | circle-code).
          case 'circle':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CircleHomePage()));
          case 'circle-invite':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CircleInvitePage()));
          case 'circle-new':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const NewCircleRequestPage()));
          case 'circle-request':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CircleRequestDetailPage()));
          case 'circle-code':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CircleDeliveryCodePage()));
          // asm2 deep links (dev only): (?page=circle-penalties |
          //  circle-trust | circle-verify). «circle-members» اتشال: كان
          // بينادي GET /community/members اللي مش موجود على السيرفر.
          case 'circle-penalties':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const PenaltiesScreen()));
          case 'circle-trust':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const TrustPointsScreen()));
          case 'circle-verify':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const VerificationScreen()));
          // a8-merged deep links (dev only): the two dashboards
          // (?page=courier-dashboard | pharmacy-dashboard, with
          //  &demo=error | &demo=empty to preview the 3 states).
          // a13 adds the third dashboard (?page=shop-dashboard).
          case 'courier-dashboard':
            // وضع متصل: اللوحة للمؤهلين بس (زي النسخة الحقيقية)
            if (live.active && !live.canCourier) break;
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const CourierDashboardScreen()));
          case 'pharmacy-dashboard':
            if (live.active && !live.canPharmacy) break;
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const PharmacyDashboardScreen()));
          case 'shop-dashboard':
            if (live.active && !live.canShop) break;
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ShopDashboardScreen()));
          // a15b deep link (dev only): the minimal add-listing
          // screen (?page=add-listing). Demo mode only — in live
          // mode the market button keeps the old SnackBar.
          case 'add-listing':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const AddListingScreen()));
          // a15 deep links (dev only): the in-app buyer↔seller chat
          // (?page=chat-list | chat-thread&listing=<ad title>, with
          //  &demo=error | &demo=empty to preview the 3 states).
          // An unknown listing falls back to the chat list.
          case 'chat-list':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ChatListScreen()));
          case 'chat-thread':
            {
              MarketAd? ad;
              for (final a in marketAds) {
                if (a.title == qp['listing']) {
                  ad = a;
                  break;
                }
              }
              final thread =
                  ad == null ? null : chatStore.threadForListing(ad);
              Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => thread == null
                      ? const ChatListScreen()
                      : ChatThreadScreen(thread: thread)));
            }
        }
      });
    }
  }

  /// الجلسة وقعت من كود مش شاشة (401 في دفع المنطقة بعد الدخول): بنرجّع
  /// العميل لشاشة الدخول بدل ما يفضل على التابات من غير جلسة.
  void _onUnauthorized() {
    if (!mounted) return;
    setState(() => _loggedIn = false);
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_onSettings);
    live.removeListener(_onLive);
    unauthorizedTick.removeListener(_onUnauthorized);
    _cart.dispose();
    super.dispose();
  }

  /// الجرس بيفتح شاشة الإشعارات من أي شاشة، وبيرجع يحدّث عدّاد غير المقروء.
  Future<void> _openNotifications() async {
    await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const NotificationsScreen()));
    live.refreshNotifCount();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loggedIn) {
      return LoginScreen(onLogin: () {
        _cart.dropDemoLines(); // demo lines (itemId 0) must not reach live checkout
        setState(() {
          _loggedIn = true;
          // a7 — location-first: no region = the region screen before
          // the tabs (see _regionGate), no skip.
        });
      });
    }

    // a7 — region gate (first-time mode, full-screen instead of the
    // tabs, no skip) until onSaved fires.
    if (_regionGate) {
      return RegionScreen(
        onSaved: () => setState(() {}),
        onUnauthorized: () => setState(() {
          live.signOut();
          _loggedIn = false;
        }),
      );
    }

    final tabs = [
      HomeTab(
          cart: _cart,
          onBell: _openNotifications,
          onGoToTab: (i) => setState(() {
                _tab = i;
                _visited.add(i);
              }),
          onUnauthorized: () => setState(() {
            live.signOut();
            _loggedIn = false;
          })),
      RestaurantsTab(cart: _cart),
      // السوق = الإعلانات فقط (قرار المالك 14:54): بحث، إضافة إعلان، إعلاناتي. مفيش مطاعم ولا متاجر جواه.
      MarketTab(cart: _cart),
      PharmacyTab(
          cart: _cart,
          onBell: _openNotifications,
          onUnauthorized: () => setState(() {
                live.signOut();
                _loggedIn = false;
              })),
      ProfileTab(onLogout: () => setState(() => _loggedIn = false)),
    ];

    // Android back: a pushed route pops first (Navigator default); on a
    // tab other than الرئيسية, back returns to الرئيسية instead of
    // dropping the user out of the app — same expectation as the main
    // web app's browser-back.
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != 0) setState(() => _tab = 0);
      },
      child: Scaffold(
      backgroundColor: AppColors.navy,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          color: AppColors.bg,
          child: Stack(
            children: [
              IndexedStack(index: _tab, children: [
                for (var i = 0; i < tabs.length; i++)
                  _visited.contains(i) ? tabs[i] : const SizedBox.shrink(),
              ]),
              // فتح التطبيق والنت مقطوع: العميل بيفضل جوه حسابه، وبنعرض
              // تحذير واضح بزرار إعادة محاولة بدل ما نطلّعه بره.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ListenableBuilder(
                  listenable: live,
                  builder: (_, __) => !live.sessionOffline
                      ? const SizedBox.shrink()
                      : Material(
                          color: AppColors.orange,
                          child: SafeArea(
                            bottom: false,
                            child: Padding(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 6, 8, 6),
                              child: Row(
                                children: [
                                  const Icon(Icons.wifi_off,
                                      color: Colors.white, size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                        tr('مفيش نت — إنت لسه جوه حسابك'),
                                        key: const Key('offline_banner_text'),
                                        style: t(12,
                                            weight: FontWeight.w700,
                                            color: Colors.white)),
                                  ),
                                  TextButton(
                                    key: const Key('offline_retry'),
                                    onPressed: () => live.retrySession(),
                                    child: Text(tr('إعادة المحاولة'),
                                        style: t(12,
                                            weight: FontWeight.w800,
                                            color: Colors.white)),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              // اقتراح المنطقة من الـGPS: بيظهر بس لما القراءة تبقى مستقرة
              // ومختلفة عن الحالية، والتحويل بالضغط مش لوحده.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ListenableBuilder(
                  listenable: live,
                  builder: (_, __) {
                    final s = live.regionSuggestion;
                    if (s == null || live.sessionOffline) {
                      return const SizedBox.shrink();
                    }
                    return RegionSuggestionBar(suggested: s.localizedName);
                  },
                ),
              ),
              // بعد التحويل باقتراح الـGPS: رجوع للمنطقة السابقة بضغطة.
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: ListenableBuilder(
                  listenable: live,
                  builder: (_, __) {
                    final back = live.regionRevertTo;
                    if (back == null || live.sessionOffline) {
                      return const SizedBox.shrink();
                    }
                    return RegionRevertBar(previous: back.localizedName);
                  },
                ),
              ),
              // Floating cart bar with live count badge (tabs 0-2 only)
              if (_tab <= 3)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: ListenableBuilder(
                    listenable: _cart,
                    builder: (_, __) {
                      if (_cart.count == 0) return const SizedBox.shrink();
                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => CartPage(cart: _cart))),
                          borderRadius: BorderRadius.circular(16),
                          child: Ink(
                            height: 56,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: AppColors.orange,
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.orange
                                      .withValues(alpha: 0.4),
                                  blurRadius: 14,
                                  offset: const Offset(0, 6),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Badge.count(
                                  count: _cart.count,
                                  backgroundColor: AppColors.card,
                                  textColor: AppColors.orange,
                                  textStyle: t(11,
                                      weight: FontWeight.w800,
                                      color: AppColors.orange),
                                  child: const Icon(
                                      Icons.shopping_cart_outlined,
                                      color: Colors.white,
                                      size: 22),
                                ),
                                const SizedBox(width: 12),
                                Text('عرض السلة',
                                    style: t(15,
                                        weight: FontWeight.w800,
                                        color: Colors.white)),
                                const Spacer(),
                                priceText(_cart.payableProductsTotal,
                                    size: 15, color: Colors.white),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
      // Real Material 3 NavigationBar, floating navy pill.
      // NOTE: must NOT be wrapped in Center — Scaffold gives the bar loose
      // height constraints, so Center expands to full height and crushes
      // the body. Column(min) sizes to the bar instead.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            constraints: const BoxConstraints(maxWidth: 480),
            color: AppColors.navy,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(33),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() {
                      _tab = i;
                      _visited.add(i);
                    }),
                labelBehavior:
                    NavigationDestinationLabelBehavior.alwaysShow,
                destinations: _nav
                    .map((item) => NavigationDestination(
                          icon: Icon(item.icon),
                          selectedIcon: Icon(item.icon),
                          label: item.label,
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }
}
