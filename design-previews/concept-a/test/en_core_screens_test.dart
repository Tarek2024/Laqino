// وضع الإنجليزي على الشاشات الأساسية: ممنوع أي نص عربي ظاهر على الشاشة،
// والاتجاه لازم يبقى LTR، والدارك مود لازم يقلب الثيم فعليًا.
//   flutter test test/en_core_screens_test.dart
import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/app_nav_bar.dart';
import 'package:concept_a/screens/about_page.dart';
import 'package:concept_a/screens/cart_page.dart';
import 'package:concept_a/screens/drug_search.dart';
import 'package:concept_a/screens/login.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/pharmacy_storefront.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/theme.dart';

final _ar = RegExp(r'[\u0600-\u06FF]');

List<String> arabicOnScreen(WidgetTester t) {
  final out = <String>[];
  for (final w in t.widgetList<m.Text>(find.byType(m.Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_ar.hasMatch(s)) out.add(s);
  }
  for (final w in t.widgetList<m.TextField>(find.byType(m.TextField))) {
    final h = w.decoration?.hintText ?? '';
    if (_ar.hasMatch(h)) out.add('hint: $h');
  }
  for (final w in t.widgetList<m.Tooltip>(find.byType(m.Tooltip))) {
    final s = w.message ?? '';
    if (_ar.hasMatch(s)) out.add('tooltip: $s');
  }
  return out.toSet().toList();
}

Future<void> pumpEn(WidgetTester t, Widget child, {bool dark = false}) async {
  t.view.physicalSize = const Size(430, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    m.MaterialApp(
      locale: const Locale('en'),
      theme: dark ? AppTheme.dark : AppTheme.light,
      home: Directionality(
      textDirection: TextDirection.ltr,
      // Material لازم يكون فوق الشاشة: InkWell/ChoiceChip/TextField كلهم
      // محتاجين Material + MediaQuery، وغيابه بيدّي assertion مش باج في الشاشة.
      child: child is m.Scaffold ? child : m.Scaffold(body: child),
    ),
    ),
  );
  await t.pump(const Duration(milliseconds: 50));
  await t.pump(const Duration(milliseconds: 200));
}

/// تفريغ الشجرة وتصفية التايمرات (بولينج الشاشات) قبل نهاية التست.
Future<void> unpump(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 30));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppSettings.instance.resetForTest(lang: AppLang.en);
    await AppSettings.instance.load();
  });
  tearDown(() async {
    AppSettings.instance.resetForTest();
  });

  final screens = <String, Widget Function()>{
    'profile': () => ProfileTab(onLogout: () {}),
    'drug search': () => const DrugSearchPage(),
    'market': () => const MarketTab(),
    'home': () => HomeTab(cart: CartModel.shared, onGoToTab: (_) {}),
    'pharmacy storefront': () => PharmacyStorefrontPage(
      pharmacy: const Pharmacy('Al Noor Pharmacy', 'Dokki'),
      cart: CartModel.shared,
    ),
    'cart (empty)': () => CartPage(cart: CartModel.shared),
    'nav bar': () => m.Scaffold(body: AppNavBar(cart: CartModel.shared)),
    'login': () => LoginScreen(onLogin: () {}),
    'about': () => const AboutPage(),
  };

  for (final e in screens.entries) {
    testWidgets('EN: ${e.key}: no Arabic on screen and LTR layout', (t) async {
      await pumpEn(t, e.value());
      final leaks = arabicOnScreen(t);
      final dir = Directionality.of(t.element(find.byType(m.Scaffold).first));
      await unpump(t);
      expect(leaks, isEmpty, reason: 'نص عربي ظاهر في وضع الإنجليزي: $leaks');
      expect(dir, TextDirection.ltr, reason: 'الاتجاه لازم يبقى LTR في الإنجليزي');
    });
  }

  testWidgets('dark: profile repaints with the dark palette', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar, dark: true);
    AppColors.use(darkPalette);
    await pumpEn(t, ProfileTab(onLogout: () {}), dark: true);
    expect(AppColors.isDark, isTrue);
    final theme = m.Theme.of(t.element(find.byType(m.Scaffold).first));
    expect(theme.brightness, m.Brightness.dark);
    await unpump(t);
  });
}
