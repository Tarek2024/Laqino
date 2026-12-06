// شريط السلة العايم في الشل الرئيسي لازم يشمل ردود الروشتات في العدد
// والمجموع، زي CartBar بتاع المطعم.
//   flutter test test/shell_cart_bar_rx_total_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart';
import 'package:concept_a/i18n.dart';

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

void main() {
  testWidgets('الشل: رد روشتة بس في السلة = الشريط ظاهر بعدده ومجموعه',
      (t) async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((r) async => http.Response('{"items":[]}', 200)));
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });

    await t.pumpWidget(const LaqinoConceptA());
    await t.pump(const Duration(seconds: 1));
    await t.ensureVisible(find.text('تصفح كضيف'));
    await t.tap(find.text('تصفح كضيف'));
    await _settle(t);
    expect(find.byKey(const Key('cart_bar')), findsNothing,
        reason: 'السلة فاضية = مفيش شريط');

    CartModel.shared.setRxReplies([
      {'total': 100, 'lines': []}
    ]);
    await _settle(t);
    expect(find.byKey(const Key('cart_bar')), findsOneWidget,
        reason: 'رد صيدلية بس لازم يظهّر الشريط');
    expect(
        find.descendant(
            of: find.byKey(const Key('cart_bar')), matching: find.byWidgetPredicate(
                (w) => w is Text && (w.data ?? '').startsWith('100'))),
        findsWidgets,
        reason: 'مجموع الشريط يشمل الرد');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  });
}
