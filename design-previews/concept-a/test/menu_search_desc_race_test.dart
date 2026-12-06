// بحث المنيو: التطابق على الوصف، وتجاهل الرد القديم المتأخر.
//   flutter test test/menu_search_desc_race_test.dart
import 'dart:async';
import 'dart:convert';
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
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/i18n.dart';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

const _cats = '[{"id":13,"name_ar":"ركن البيتزا","sort":1},'
    '{"id":14,"name_ar":"المشروبات","sort":2}]';

Future<void> _fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 1400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, [int cycles = 10]) async {
  for (var i = 0; i < cycles; i++) {
    await t.pump(const Duration(milliseconds: 80));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
}


String _item(int id, String name, String desc) =>
    '{"id":$id,"name":"$name","name_ar":"$name","description":"$desc","price":50,"category_id":13,"image_ids":[],"options":[]}';

String _menuOf(List<String> items) =>
    '{"enabled":true,"categories":$_cats,"items":[${items.join(',')}],'
    '"total_items":${items.length},"has_more":false}';

Future<void> _mount(WidgetTester t, MockClient c) async {
  await _fonts(t);
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  live.active = true;
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: c);
  addTearDown(() {
    live.active = false;
    live.client = api.LaqinoApi(base: 'http://127.0.0.1:9');
  });
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: RestaurantPage(
          cart: CartModel(),
          restaurant: const Restaurant('بيتزا كينج', 'مطعم', 'كفر الشيخ',
              'شارع ١', 66, Icons.local_pizza_outlined, Color(0xFFFF6B00),
              Color(0xFFC2410C), id: 6)),
    ),
  ));
  await _settle(t);
}

Finder _txt(String v) =>
    find.byWidgetPredicate((w) => w is Text && w.data == v);

void main() {
  testWidgets('صنف اسمه ما فيهوش الكلمة بس وصفه فيها: بيظهر', (t) async {
    await _mount(t, MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/profile')) {
        return _j('{"id":6,"name_ar":"بيتزا كينج","is_open":true}');
      }
      if (p.endsWith('/menu')) {
        final q = req.url.queryParameters['q'] ?? '';
        final all = [
          _item(2, 'مارجريتا', 'جبنة وفلفل ورايحة'),
          _item(3, 'زنجر', 'دجاج مقرمش'),
        ];
        return _j(_menuOf(q.isEmpty ? all : [all[0]]));
      }
      return _j('{"items":[]}');
    }));
    expect(_txt('زنجر'), findsOneWidget);
    await t.enterText(find.byKey(const Key('menu_search')), 'فلفل');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(_txt('مارجريتا'), findsOneWidget,
        reason: 'التطابق على الوصف مش بيتشال محليًا');
    expect(_txt('زنجر'), findsNothing);
  });

  testWidgets('رد بحث قديم بطيء ما بيكتبش فوق الأحدث', (t) async {
    final slow = Completer<void>();
    await _mount(t, MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/profile')) {
        return _j('{"id":6,"name_ar":"بيتزا كينج","is_open":true}');
      }
      if (p.endsWith('/menu')) {
        final q = req.url.queryParameters['q'] ?? '';
        if (q == 'كولا') {
          await slow.future;
          return _j(_menuOf([_item(1, 'كولا', 'مشروب')]));
        }
        if (q == 'زنجر') return _j(_menuOf([_item(3, 'زنجر', 'دجاج')]));
        return _j(_menuOf([_item(1, 'كولا', 'مشروب'), _item(3, 'زنجر', 'دجاج')]));
      }
      return _j('{"items":[]}');
    }));
    final f = find.byKey(const Key('menu_search'));
    await t.enterText(f, 'كولا');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t, 3);
    await t.enterText(f, 'زنجر');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(_txt('زنجر'), findsOneWidget);
    slow.complete();
    await _settle(t);
    expect(_txt('زنجر'), findsOneWidget,
        reason: 'الرد القديم المتأخر ما بيبدّل النتيجة');
    expect(_txt('كولا'), findsNothing);
  });
}
