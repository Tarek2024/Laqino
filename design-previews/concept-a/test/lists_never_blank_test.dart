// أي شاشة قايمة بعد اختيار المنطقة: ماتبقاش فاضية بيضاء أبدًا. بعد التحميل
// لازم يبقى فيه محتوى أو رسالة صريحة (فاضي / خطأ)، ومفيش لودر عالق.
// السيناريوهات: قايمة فاضية، رد خطأ 500، وتغيير المنطقة والقايمة مفتوحة.
//   flutter test test/lists_never_blank_test.dart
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
import 'package:concept_a/i18n.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/screens/market.dart';

final calls = <Uri>[];
int status = 200;

void wire() {
  calls.clear();
  final c = MockClient((req) async {
    calls.add(req.url);
    if (status != 200) {
      return http.Response.bytes(utf8.encode('{"error":"خطأ"}'), status,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }
    final p = req.url.path;
    final body = (p.endsWith('/doctors') || p.endsWith('/labs')) ? '[]' : '{"items":[]}';
    return http.Response(body, 200,
        headers: {'content-type': 'application/json; charset=utf-8'});
  });
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: c);
  live.active = true;
  live.gpsRegionTried = true;
}

Widget host(Widget w) => MaterialApp(
    key: UniqueKey(),
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)));

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> setup(WidgetTester t) async {
  status = 200;
  live.active = false; // الحفظ محلي بس، من غير تأثر برد الاختبار اللي قبله
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.runAsync(() => live.saveRegion(const Region(3, 'الجيزة', level: 3)));
}

List<String> texts(WidgetTester t) => [
      for (final w in t.widgetList<Text>(find.byType(Text)))
        if ((w.data ?? '').trim().isNotEmpty) w.data!
    ];

void notBlank(WidgetTester t, String name) {
  final tx = texts(t);
  expect(live.activeRegion, isNotNull, reason: '$name: المنطقة لازم تكون مختارة قبل الفحص');
  expect(find.textContaining('محتاجين منطقتك'), findsNothing,
      reason: '$name: بيطلب المنطقة رغم إنها مختارة');
  expect(find.byType(CircularProgressIndicator), findsNothing,
      reason: '$name: لودر عالق بعد التحميل');
  expect(tx.length >= 2, isTrue,
      reason: '$name: الشاشة فاضية — النصوص الظاهرة: $tx');
  // ignore: avoid_print
  print('NONBLANK $name -> ${tx.take(6).toList()}');
}

final screens = <String, Widget Function()>{
  'doctors': () => const DirectoryLivePage(kind: DirectoryKind.doctors),
  'labs': () => const DirectoryLivePage(kind: DirectoryKind.labs),
  'pharmacies': () => const AllPharmaciesPage(items: []),
  'restaurants+shops': () => RestaurantsTab(cart: CartModel()),
  'market': () => const MarketTab(),
};

void main() {
  for (final e in screens.entries) {
    for (final st in [200, 500]) {
      testWidgets('${e.key} ${st == 200 ? "قايمة فاضية" : "خطأ سيرفر"}: مش فاضية بيضا',
          (t) async {
        await setup(t);
        status = st;
        wire();
        await t.pumpWidget(host(e.value()));
        await settle(t);
        notBlank(t, '${e.key}/$st');
        if (st == 500) {
          expect(find.textContaining('إعادة المحاولة').evaluate().length + find.textContaining('جرّب تاني').evaluate().length,
              greaterThan(0),
              reason: '${e.key}: رد 500 لازم يظهر خطأ صريح وزرار إعادة محاولة، مش قايمة فاضية');
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        live.currentRegion = null;
      });
    }
  }

  for (final k in ['doctors', 'labs']) {
    testWidgets('$k: تغيير المنطقة والقايمة مفتوحة بيعيد التحميل من غير شاشة بيضا',
        (t) async {
      await setup(t);
      status = 200;
      wire();
      await t.pumpWidget(host(screens[k]!()));
      await settle(t);
      notBlank(t, '$k/before');
      final before = calls.length;
      await t.runAsync(() => live.saveRegion(const Region(9, 'المعادي', level: 3)));
      await settle(t);
      notBlank(t, '$k/after-change');
      expect(
          calls.skip(before).any((u) => u.queryParameters['region_id'] == '9'),
          isTrue,
          reason: '$k: القايمة المفتوحة ماعادتش التحميل بالمنطقة الجديدة 9: ${calls.skip(before).toList()}');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      live.currentRegion = null;
    });
  }
}
