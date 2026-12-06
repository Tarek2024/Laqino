// البحث الشامل: نتايج أصناف المحلات والمطاعم (shop_items) بتتعرض في قسم
// خاص، والضغط عليها بيفتح المحل، ومفيش «مفيش نتايج» لما دي النتيجة الوحيدة.
//   flutter test test/search_shop_items_ui_test.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/screens/search_live.dart';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

const _search = '{"q":"بيتزا","needs_region":false,"medicines":[],"pharmacies":[],'
    '"shop_items":[{"id":5,"name_ar":"بيتزا مارجريتا","name_en":"Margherita Pizza",'
    '"price":120,"shop_id":6,"shop_name":"بيتزا كينج","shop_name_en":"Pizza King",'
    '"address":"شارع ١","is_open":1}],'
    '"listings":[],"specialties":[],"products":[]}';

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 80));
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
}

void main() {
  testWidgets('shop_items بس: القسم بيظهر، مفيش حالة فاضية، والضغط يفتح المحل',
      (t) async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/search')) return _j(_search);
          if (p.endsWith('/profile')) {
            return _j('{"id":6,"name_ar":"بيتزا كينج","is_open":true}');
          }
          if (p.endsWith('/menu')) {
            return _j('{"enabled":true,"categories":[],"items":[],"total_items":0,"has_more":false}');
          }
          return _j('{"items":[]}');
        }));
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(
            textDirection: TextDirection.rtl, child: SearchLivePage())));
    await t.enterText(find.byKey(const Key('global_search')), 'بيتزا');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await _settle(t);

    expect(find.text('أصناف المحلات والمطاعم'), findsOneWidget,
        reason: 'قسم أصناف المحلات بيظهر');
    expect(find.textContaining('بيتزا مارجريتا'), findsOneWidget);
    expect(find.text('مفيش نتايج'), findsNothing,
        reason: 'shop_items نتيجة، فمفيش حالة فاضية');

    await t.tap(find.textContaining('بيتزا مارجريتا'));
    await _settle(t);
    expect(find.byType(RestaurantPage), findsOneWidget,
        reason: 'الضغط على الصنف بيفتح المحل');
    expect(t.widget<RestaurantPage>(find.byType(RestaurantPage)).restaurant.id, 6);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
