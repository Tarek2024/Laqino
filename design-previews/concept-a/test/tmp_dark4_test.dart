import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/login.dart';
import 'package:concept_a/theme.dart';

Widget wrap(Widget w) => MaterialApp(
      theme: AppTheme.build(darkPalette),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: w),
      ),
    );

Future<void> fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  setUp(() {
    AppSettings.instance.resetForTest(lang: AppLang.ar, dark: true);
    AppColors.use(darkPalette);
  });
  testWidgets('market dark', (t) async {
    await fonts();
    await t.binding.setSurfaceSize(const Size(430, 932));
    await t.pumpWidget(wrap(MarketTab(cart: CartModel())));
    await settle(t);
    await expectLater(find.byType(MarketTab), matchesGoldenFile('goldens/tmp_market_dark.png'));
    await t.binding.setSurfaceSize(null);
  });
  testWidgets('notifications dark', (t) async {
    await fonts();
    await t.binding.setSurfaceSize(const Size(430, 932));
    await t.pumpWidget(wrap(const NotificationsScreen()));
    await settle(t);
    await expectLater(find.byType(NotificationsScreen), matchesGoldenFile('goldens/tmp_notif_dark.png'));
    await t.binding.setSurfaceSize(null);
  });
}
