// منيو المحل: البحث بيفلتر عربي وإنجليزي، وشرايط الأقسام من أقسام المحل
// نفسه، والاتنين بيشتغلوا مع بعض — مش كنترول ديكور.
//   flutter test test/menu_search_ui_test.dart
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
import 'package:concept_a/theme.dart';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

const _cats = '[{"id":13,"name_ar":"ركن البيتزا","sort":1},'
    '{"id":14,"name_ar":"المشروبات","sort":2}]';

String _menu({bool pizzaOnly = false}) {
  final items = [
    if (!pizzaOnly)
      '{"id":1,"name":"كولا","name_ar":"كولا","name_en":"Cola","price":20,"category_id":14,"image_ids":[],"options":[]}',
    '{"id":2,"name":"بيتزا مارجريتا","name_ar":"بيتزا مارجريتا","name_en":"Margherita Pizza","price":105,"category_id":13,"image_ids":[],"options":[]}',
    '{"id":3,"name":"بيتزا زنجر","name_ar":"بيتزا زنجر","name_en":"Zinger Pizza","price":115,"category_id":13,"image_ids":[],"options":[]}',
  ];
  return '{"enabled":true,"categories":$_cats,"items":[${items.join(',')}],'
      '"total_items":${items.length},"has_more":false}';
}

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

void main() {
  testWidgets('البحث عربي وإنجليزي، والشرايط من أقسام المحل، والاتنين مع بعض',
      (t) async {
    await _fonts(t);
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    final urls = <String>[];
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          final qp = req.url.queryParameters;
          if (p.endsWith('/profile')) {
            return _j('{"id":6,"name_ar":"بيتزا كينج","is_open":true}');
          }
          if (p.endsWith('/menu')) {
            urls.add(req.url.query);
            final onlyPizza = (qp['category_id'] ?? '') == '13';
            return _j(_menu(pizzaOnly: onlyPizza));
          }
          return _j('{"items":[]}');
        }));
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

    // المنيو اتحمّل كامل، والشرايط من أقسام المحل نفسه
    expect(find.text('كولا'), findsOneWidget);
    expect(find.byKey(const Key('menu_cat_13')), findsOneWidget,
        reason: 'شرايط الأقسام من السيرفر مش مخفية');
    expect(find.byKey(const Key('menu_cat_14')), findsOneWidget);

    // ١) بحث عربي: الكلمة بتوصل السيرفر في q والقايمة بتفلتر
    final field = find.byKey(const Key('menu_search'));
    expect(field, findsOneWidget, reason: 'خانة البحث TextField حقيقية');
    await t.enterText(field, 'بيتزا');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(urls.any((u) => u.contains('q=')), isTrue,
        reason: 'الكلمة العربية بتوصل السيرفر في q');
    expect(find.text('كولا'), findsNothing);

    // ٢) بحث إنجليزي: بيتفلتر عندنا (السيرفر مش بيفلتر الإنجليزي)
    final before = urls.length;
    await t.enterText(field, 'zinger');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(find.text('بيتزا زنجر'), findsOneWidget,
        reason: 'الاسم الإنجليزي Zinger Pizza اتلاقى');
    expect(find.text('بيتزا مارجريتا'), findsNothing);
    expect(urls.skip(before).any((u) => u.contains('q=')), isFalse,
        reason: 'الإنجليزي مابيتبعتش للسيرفر كـq (بيرجّع صفر)');

    // ٣) الاتنين مع بعض: قسم + بحث
    Color chipColor(Key k) => (t
            .widget<Container>(
                find.descendant(of: find.byKey(k), matching: find.byType(Container)).first)
            .decoration as BoxDecoration)
        .color!;
    final beforeCat = chipColor(const Key('menu_cat_13'));
    expect(beforeCat, isNot(AppColors.orange), reason: 'القسم مش مختار قبل الضغط');
    await t.tap(find.byKey(const Key('menu_cat_13')));
    await _settle(t);
    expect(urls.any((u) => u.contains('category_id=13')), isTrue,
        reason: 'اختيار القسم بيتبعت للسيرفر');
    expect(find.text('كولا'), findsNothing, reason: 'المشروبات مش في القسم');
    // الشرايط بتعكس الاختيار (كان الهيدر pinned بـshouldRebuild=false فبيفضل قديم)
    expect(chipColor(const Key('menu_cat_13')), AppColors.orange,
        reason: 'الشريط المختار بيبان مختار بعد الضغط');
    expect(chipColor(const Key('menu_cat_0')), isNot(AppColors.orange),
        reason: '«الكل» بيطلع من الاختيار');

    // عدد النتايج بيبان وبيقل مع الفلترة
    expect(find.byKey(const Key('menu_count')), findsOneWidget,
        reason: 'عداد النتايج بيبان لما فيه فلتر');
    expect(find.text('1 صنف'), findsOneWidget,
        reason: 'قسم البيتزا + بحث zinger = صنف واحد');
    // بحث ملهوش نتايج: رسالة الفلترة بس، مش كارت «المنيو مش متاح»
    await t.enterText(field, 'zzz');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(find.text('مفيش أصناف مطابقة لبحثك'), findsOneWidget);
    expect(find.text('المنيو لسه مش متاح'), findsNothing,
        reason: 'المحل فيه أصناف — الفلترة هي اللي فضّت القايمة');
    await t.enterText(field, '');
    await t.pump(const Duration(milliseconds: 400));
    await _settle(t);
    expect(find.text('2 صنف'), findsOneWidget,
        reason: 'قسم البيتزا لوحده = صنفين');
  });
}
