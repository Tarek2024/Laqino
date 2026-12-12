// منيو المحل في التطبيق: الأصناف اللي من غير قسم (categoryId=0) ما تختفيش.
// نفس عيب الويب: الشرايط كانت من أقسام السيرفر بس، فالصنف من غير قسم مالوش شريحة،
// ولما تختار قسم السيرفر بيرجّع صفر. هنا شريحة «بدون قسم» (id=-1) بتجيب الكل
// وتفلتر محليًا، والطلب للسيرفر بيروح من غير category_id.
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Future<void> _loadFonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> _boot(WidgetTester t) async {
  t.view.physicalSize = const Size(430, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.active = true;
  live.activeRegion = const Region(3, 'الرياض', level: 1);
}

Restaurant _shop({int id = 7}) => Restaurant('الإيمان', 'مخبوزات', 'الرياض',
    'شارع', 5, Icons.bakery_dining, const Color(0xFF1B2A4A),
    const Color(0xFF2E4A7D),
    id: id);

MenuItem _item(String name, {int cat = 0}) => MenuItem(name, '', 12,
    Icons.lunch_dining, const Color(0xFFFFE0B2), const Color(0xFFFFB74D),
    id: name.hashCode.abs() % 1000, categoryId: cat);

Future<void> _pump(WidgetTester t, {int id = 7}) async {
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: RestaurantPage(cart: CartModel(), restaurant: _shop(id: id)))));
  await t.pump(const Duration(milliseconds: 50));
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(_loadFonts);
  tearDown(() => RestaurantPage.debugMenuLoader = null);

  testWidgets('شريحة «بدون قسم» بتظهر وتفلتر الصنف من غير قسم محليًا',
      (t) async {
    await _boot(t);
    final asked = <int?>[];
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async {
      asked.add(categoryId);
      final cats = [
        api.MenuCategory(29, 'قسم الفطير', null, 1),
        api.MenuCategory(30, 'مشروبات', null, 2),
      ];
      final all = [
        _item('فطيرة صغيرة', cat: 29),
        _item('شاي', cat: 30),
        _item('صنف من غير قسم', cat: 0),
      ];
      final items = categoryId == 29
          ? [for (final m in all) if (m.categoryId == 29) m]
          : categoryId == 30
              ? [for (final m in all) if (m.categoryId == 30) m]
              : all;
      return (categories: cats, items: items);
    };
    await _pump(t);

    // «الكل» بيعرض الصنف من غير قسم زي الويب
    expect(find.text('صنف من غير قسم'), findsOneWidget);
    expect(find.byKey(const Key('menu_cat_-1')), findsOneWidget,
        reason: 'شريحة «بدون قسم» لازم تظهر لما فيه صنف categoryId=0');

    await t.tap(find.byKey(const Key('menu_cat_-1')));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));

    // الطلب للسيرفر من غير category_id (زي الويب: -1 مش بتتبعت)
    expect(asked.last, isNull,
        reason: '«بدون قسم» بتتفلتر محليًا، مفيش category_id=-1 للسيرفر');
    expect(find.text('صنف من غير قسم'), findsOneWidget);
    expect(find.text('فطيرة صغيرة'), findsNothing);
    expect(find.text('شاي'), findsNothing);

    // بعد ما نختار قسم حقيقي، شريحة «بدون قسم» تفضل موجودة
    await t.tap(find.byKey(const Key('menu_cat_29')));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(asked.last, 29);
    expect(find.text('فطيرة صغيرة'), findsOneWidget);
    expect(find.text('صنف من غير قسم'), findsNothing);
    expect(find.byKey(const Key('menu_cat_-1')), findsOneWidget,
        reason: 'الشريحة ما تختفيش لما نختار قسم');
  });

  testWidgets('محل مفيهوش أصناف من غير قسم: مفيش شريحة «بدون قسم»',
      (t) async {
    await _boot(t);
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async {
      final cats = [
        api.MenuCategory(29, 'قسم الفطير', null, 1),
        api.MenuCategory(30, 'مشروبات', null, 2),
      ];
      final all = [_item('فطيرة صغيرة', cat: 29), _item('شاي', cat: 30)];
      final items = categoryId == 29
          ? [for (final m in all) if (m.categoryId == 29) m]
          : categoryId == 30
              ? [for (final m in all) if (m.categoryId == 30) m]
              : all;
      return (categories: cats, items: items);
    };
    await _pump(t);
    expect(find.byKey(const Key('menu_cat_-1')), findsNothing);
  });
}
