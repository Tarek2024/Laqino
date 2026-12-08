// شاشة المطعم: التابات من أقسام السيرفر، تختفي لو قسم واحد، وحالات
// الخطأ/404/الشبكة الواقعة — أوفلاين بمحمّل منيو محقون.
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// تحميل الخطوط مرة واحدة قبل أي تست — مش جوه جسم التست، وإلا فلاتر بترمي
/// «An animation is still running even after the widget tree was disposed».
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

  testWidgets('محل بأقسام: التابات من السيرفر والفلترة بـcategory_id',
      (t) async {
    await _boot(t);
    final asked = <int?>[];
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async {
      asked.add(categoryId);
      final cats = [
        api.MenuCategory(29, 'قسم الفطير', null, 1),
        api.MenuCategory(30, 'مشروبات', null, 2),
      ];
      final items = categoryId == 29
          ? [_item('فطيرة صغيرة', cat: 29)]
          : categoryId == 30
              ? [_item('شاي', cat: 30)]
              : [_item('فطيرة صغيرة', cat: 29), _item('شاي', cat: 30)];
      return (categories: cats, items: items);
    };
    await _pump(t);
    expect(find.byKey(const Key('menu_cat_0')), findsOneWidget,
        reason: 'تاب «الكل» من السيرفر');
    expect(find.byKey(const Key('menu_cat_29')), findsOneWidget);
    expect(find.byKey(const Key('menu_cat_30')), findsOneWidget);
    expect(find.text('فطيرة صغيرة'), findsOneWidget);
    expect(find.text('شاي'), findsOneWidget);
    // مفيش تابات ثابتة من الكود
    expect(find.text('بيتزا'), findsNothing);
    expect(find.text('فطير'), findsNothing);
    expect(find.text('فراخ'), findsNothing);

    await t.tap(find.byKey(const Key('menu_cat_29')));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(asked.contains(29), isTrue, reason: 'الفلترة بتروح للسيرفر بـ29');
    expect(find.text('فطيرة صغيرة'), findsOneWidget);
    expect(find.text('شاي'), findsNothing, reason: 'صنف قسم تاني مايظهرش');
  });

  testWidgets('محل بقسم واحد: شريط التابات بيختفي', (t) async {
    await _boot(t);
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async =>
        (categories: [api.MenuCategory(29, 'قسم الفطير', null, 1)], items: [
          _item('فطيرة صغيرة', cat: 29)
        ]);
    await _pump(t);
    expect(find.byKey(const Key('menu_cat_0')), findsNothing);
    expect(find.byKey(const Key('menu_cat_29')), findsNothing);
    expect(find.text('فطيرة صغيرة'), findsOneWidget);
  });

  testWidgets('محل مش موجود (404): رسالة مختلفة ومن غير زرار إعادة محاولة',
      (t) async {
    await _boot(t);
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async =>
        throw api.ApiError(404, 'غير موجود');
    await _pump(t, id: 999);
    expect(find.byKey(const Key('menu_error')), findsOneWidget);
    expect(find.text('المحل غير موجود'), findsOneWidget);
    expect(find.byKey(const Key('menu_retry')), findsNothing,
        reason: 'إعادة المحاولة مش هتفيد محل مش موجود');
  });

  testWidgets('شبكة واقعة: رسالة + زرار إعادة محاولة بيشتغل', (t) async {
    await _boot(t);
    var calls = 0;
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async {
      calls++;
      if (calls == 1) throw Exception('SocketException: failed host lookup');
      return (categories: [api.MenuCategory(29, 'قسم الفطير', null, 1)], items: [
        _item('فطيرة صغيرة', cat: 29)
      ]);
    };
    await _pump(t);
    expect(find.byKey(const Key('menu_error')), findsOneWidget);
    expect(find.text('تعذّر تحميل المنيو'), findsOneWidget);
    expect(find.byKey(const Key('menu_retry')), findsOneWidget);
    await t.tap(find.byKey(const Key('menu_retry')));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(calls, 2, reason: 'الزرار بينادي السيرفر تاني');
    expect(find.byKey(const Key('menu_error')), findsNothing);
    expect(find.text('فطيرة صغيرة'), findsOneWidget);
  });
}
