import 'package:flutter/material.dart';
import 'cart.dart';
import 'data.dart';
import 'live.dart';
import 'screens/cart_page.dart';
import 'screens/home.dart';
import 'screens/login.dart';
import 'screens/market.dart';
import 'screens/pharmacy.dart';
import 'screens/profile.dart';
import 'screens/restaurants.dart';
import 'screens/tracking.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await live.init();
  runApp(const LaqinoConceptA());
}

class LaqinoConceptA extends StatelessWidget {
  const LaqinoConceptA({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'لاقينو',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        fontFamily: 'Cairo',
        scaffoldBackgroundColor: AppColors.bg,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.orange,
          primary: AppColors.orange,
          secondary: AppColors.navy,
          surface: Colors.white,
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: AppColors.navy,
          indicatorColor: AppColors.orange,
          labelTextStyle: WidgetStateProperty.resolveWith((states) => t(
              11,
              weight: FontWeight.w700,
              color: states.contains(WidgetState.selected)
                  ? Colors.white
                  : Colors.white60)),
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? Colors.white
                  : Colors.white60,
              size: 22)),
        ),
        snackBarTheme: SnackBarThemeData(
          backgroundColor: AppColors.navy,
          behavior: SnackBarBehavior.floating,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        useMaterial3: true,
      ),
      // RTL for the whole app, including pushed routes.
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child!,
      ),
      home: const RootShell(),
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
  int _tab = 0;
  final CartModel _cart = CartModel();

  static const _navItems = [
    ('الرئيسية', Icons.home_outlined),
    ('المطاعم', Icons.restaurant_outlined),
    ('السوق', Icons.storefront_outlined),
    ('الصيدلية', Icons.local_pharmacy_outlined),
    ('حسابي', Icons.person_outlined),
  ];

  @override
  void initState() {
    super.initState();
    // Preview deep links (dev only): ?skipLogin=1&tab=2&page=cart&demo=1
    final qp = Uri.base.queryParameters;
    if (qp['skipLogin'] == '1') _loggedIn = true;
    final tab = int.tryParse(qp['tab'] ?? '');
    if (tab != null && tab >= 0 && tab <= 4) _tab = tab;
    final page = qp['page'];
    if (page != null) {
      if (qp['demo'] == '1') _cart.fillDemoOrder();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        switch (page) {
          case 'restaurant':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => RestaurantPage(cart: _cart)));
          case 'cart':
            Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => CartPage(cart: _cart)));
          case 'product':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => ProductPage(ad: marketAds[0], cart: _cart)));
          case 'tracking':
            Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const TrackingPage()));
        }
      });
    }
  }

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loggedIn) {
      return LoginScreen(onLogin: () {
        _cart.dropDemoLines(); // demo lines (itemId 0) must not reach live checkout
        setState(() => _loggedIn = true);
      });
    }

    final tabs = [
      HomeTab(cart: _cart, onGoToTab: (i) => setState(() => _tab = i)),
      RestaurantsTab(cart: _cart),
      MarketTab(cart: _cart),
      const PharmacyTab(),
      ProfileTab(onLogout: () => setState(() => _loggedIn = false)),
    ];

    return Scaffold(
      backgroundColor: AppColors.navy,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          color: AppColors.bg,
          child: Stack(
            children: [
              IndexedStack(index: _tab, children: tabs),
              // Floating cart bar with live count badge (tabs 0-2 only)
              if (_tab <= 2)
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
                          borderRadius: BorderRadius.circular(12),
                          child: Ink(
                            height: 56,
                            padding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            decoration: BoxDecoration(
                              color: AppColors.orange,
                              borderRadius: BorderRadius.circular(12),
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
                                  backgroundColor: Colors.white,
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
                onDestinationSelected: (i) => setState(() => _tab = i),
                labelBehavior:
                    NavigationDestinationLabelBehavior.alwaysShow,
                destinations: _navItems
                    .map((item) => NavigationDestination(
                          icon: Icon(item.$2),
                          selectedIcon: Icon(item.$2),
                          label: item.$1,
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
