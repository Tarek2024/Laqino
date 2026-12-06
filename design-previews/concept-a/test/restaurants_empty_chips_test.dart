// عيب من دورة المناطق: لما مفيش نتايج، شرائح الأقسام (الكل/سوبر ماركت/مطاعم…)
// كانت بتختفي، فالعميل مش قادر يبدّل القسم. المطلوب: الشرائح تفضل ظاهرة فوق
// الحالة الفاضية زي ما هي مع النتائج.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

http.Response _j(String b) => http.Response(b, 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

void main() {
  tearDown(() {
    live.active = false;
    restaurants = [];
    live.shopTypeList = [];
  });

  testWidgets('مفيش نتايج: شرائح الأقسام بتفضل ظاهرة فوق الحالة الفاضية',
      (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/shop-types')) {
            return _j('{"enabled":true,"items":['
                '{"id":1,"slug":"restaurants","name_ar":"مطاعم"},'
                '{"id":2,"slug":"supermarket","name_ar":"سوبر ماركت"},'
                '{"id":4,"slug":"clothing","name_ar":"محلات ملابس"}]}');
          }
          // المنطقة مفعّلة بس مفيش ولا محل فيها: نتايج فاضية.
          if (p.endsWith('/shops')) return _j('{"items":[]}');
          return _j('{"items":[]}');
        }));

    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await t.pump(const Duration(milliseconds: 100));

    // الحالة الفاضية ظاهرة…
    expect(find.byKey(const Key('shops_empty_state'), skipOffstage: false),
        findsOneWidget);
    // …والشرائح فوقها زي ما هي مع النتائج
    expect(find.byKey(const Key('shop_type_bar'), skipOffstage: false),
        findsOneWidget,
        reason: 'شريط الأقسام بيفضل ظاهر لما النتايج تبقى فاضية');
    expect(find.byKey(const Key('shop_chip_all'), skipOffstage: false),
        findsOneWidget);
    expect(find.byKey(const Key('shop_chip_type:1'), skipOffstage: false),
        findsOneWidget);
    expect(find.byKey(const Key('shop_chip_type:2'), skipOffstage: false),
        findsOneWidget);
    expect(find.byKey(const Key('shop_chip_type:4'), skipOffstage: false),
        findsOneWidget);

    // والعميل يقدر يبدّل القسم فعليًا من فوق الحالة الفاضية
    await t.tap(find.byKey(const Key('shop_chip_type:2'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('shop_type_bar'), skipOffstage: false),
        findsOneWidget,
        reason: 'الشريط بيفضل موجود بعد تبديل القسم');
    expect(
        t
            .widget<ChoiceChip>(
                find.byKey(const Key('shop_chip_type:2'), skipOffstage: false))
            .selected,
        isTrue);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('نوع واحد بس في النتايج: الشريط لسه مخفي زي الأول', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    live.shopTypeList = [
      {'id': 7, 'slug': 'supermarket', 'name_ar': 'سوبر ماركت'},
    ];
    restaurants = [
      Restaurant('سوبر النور', 'سوبر ماركت', 'الجيزة', 'شارع', 5,
          Icons.storefront, const Color(0xFF1B2A4A), const Color(0xFF2E4A7D),
          typeId: 7, typeSlug: 'supermarket'),
    ];
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
    await t.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const Key('shop_type_bar'), skipOffstage: false),
        findsNothing,
        reason: 'نوع واحد مفيش حاجة تفلتر بينها');
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
