import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'data.dart';
import 'screens/auth.dart';
import 'screens/home.dart';
import 'screens/market.dart';
import 'screens/notifications.dart';
import 'screens/pharmacy.dart';
import 'screens/profile.dart';
import 'screens/restaurants.dart';
import 'screens/tracking.dart';
import 'theme.dart';

void main() {
  runApp(const LaqinoConceptB());
}

/// Concept B — "نضيف وفاتح": UI preview only, no backend, no Gradle.
class LaqinoConceptB extends StatelessWidget {
  const LaqinoConceptB({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'لاقينو — Concept B',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const AuthGate(),
    );
  }
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  // Preview deep-link: ?autologin=1&tab=0..4 skips auth and opens a tab.
  // ?screen=menu|cart|tracking|notifications opens that screen directly.
  bool _loggedIn = Uri.base.queryParameters['autologin'] == '1';
  final int _initialTab =
      int.tryParse(Uri.base.queryParameters['tab'] ?? '0') ?? 0;
  final String _screen = Uri.base.queryParameters['screen'] ?? '';

  @override
  Widget build(BuildContext context) {
    if (!_loggedIn) {
      return AuthScreen(onEnter: () => setState(() => _loggedIn = true));
    }
    switch (_screen) {
      case 'menu':
        return MenuScreen(restaurant: restaurants[0]);
      case 'cart':
        return const CartScreen();
      case 'tracking':
        return const TrackingScreen();
      case 'notifications':
        return const NotificationsScreen();
    }
    return HomeShell(
      initialTab: _initialTab.clamp(0, 4),
      onLogout: () => setState(() => _loggedIn = false),
    );
  }
}

class HomeShell extends StatefulWidget {
  final VoidCallback onLogout;
  final int initialTab;
  const HomeShell({super.key, required this.onLogout, this.initialTab = 0});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = widget.initialTab;

  void _openCart() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const CartScreen()));
  }

  void _openTracking() {
    Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const TrackingScreen()));
  }

  void _openFirstRestaurant() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => MenuScreen(restaurant: restaurants[0])));
  }

  @override
  Widget build(BuildContext context) {
    final tabs = <Widget>[
      HomeTab(
        onGoRestaurants: () => setState(() => _index = 1),
        onGoMarket: () => setState(() => _index = 2),
        onGoPharmacy: () => setState(() => _index = 3),
        onGoCart: _openCart,
        onGoTracking: _openTracking,
        onOpenRestaurant: _openFirstRestaurant,
      ),
      const RestaurantsTab(),
      const MarketTab(),
      const PharmacyTab(),
      ProfileTab(onLogout: widget.onLogout),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: tabs),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        items: const [
          BottomNavigationBarItem(
              icon: Icon(Icons.home_outlined),
              activeIcon: Icon(Icons.home),
              label: 'الرئيسية'),
          BottomNavigationBarItem(
              icon: Icon(Icons.restaurant_outlined),
              activeIcon: Icon(Icons.restaurant),
              label: 'المطاعم'),
          BottomNavigationBarItem(
              icon: Icon(Icons.storefront_outlined),
              activeIcon: Icon(Icons.storefront),
              label: 'المتاجر'),
          BottomNavigationBarItem(
              icon: Icon(Icons.local_pharmacy_outlined),
              activeIcon: Icon(Icons.local_pharmacy),
              label: 'الصيدلية'),
          BottomNavigationBarItem(
              icon: Icon(Icons.person_outline),
              activeIcon: Icon(Icons.person),
              label: 'حسابي'),
        ],
      ),
    );
  }
}
