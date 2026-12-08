// شيت اختيارات الصنف (v2) وربطه في صفحة المحل.
// كل تست هنا بيثبت سلوك من السلوك اللي المالك طلبه:
//   - صنف من غير groups بيتضاف مباشرة من غير شيت
//   - صنف عنده groups بيفتح الشيت
//   - السعر المعروض لكل حجم هو السعر النهائي (مفيش أي «+»)
//   - الزرار مقفول لحد ما كل الإلزامي يتختار، وبيتفعل بعده
//   - الإجمالي صح مع الإضافات، والاختيار بيوصل للسلة بالمعرّفات الصح
//   - شغل الشيت مش مربوط بنوع المحل (نفس التست على سوبر ماركت)
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/screens/item_options_sheet_v2.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// صنف مطعم: حجم إلزامي + إضافات اختيارية.
MenuItem _burger() => MenuItem(
      'برجر دبل تشيز',
      'لحم مشوي طازة مع جبنة شيدر',
      60,
      Icons.lunch_dining,
      const Color(0xFFFFE0B2),
      const Color(0xFFFFB74D),
      id: 1,
      groups: [
        api.OptGroup('الحجم', 'variant', true, [
          api.OptValue(11, 'صغير', 15),
          api.OptValue(12, 'وسط', 0),
          api.OptValue(13, 'كبير', 45),
        ]),
        api.OptGroup('إضافات', 'addon', false, [
          api.OptValue(14, 'جبنة زيادة', 10),
          api.OptValue(15, 'بطاطس مقلية', 20),
        ]),
      ],
    );

/// صنف سوبر ماركت: نفس المكوّن، أنواع المحل مش مطعم.
MenuItem _milk() => MenuItem(
      'لبن جهينة',
      'لبن طويل الأمد',
      25,
      Icons.local_drink,
      const Color(0xFFE3F2FD),
      const Color(0xFF90CAF9),
      id: 2,
      groups: [
        api.OptGroup('الحجم', 'variant', true, [
          api.OptValue(21, '1 لتر', 0),
          api.OptValue(22, '2 لتر', 20),
          api.OptValue(23, '3 لتر', 40),
        ]),
      ],
    );

/// صنف من غير أي اختيارات (زي أي صنف في منيو).
MenuItem _plain() => MenuItem(
      'بيبسي',
      'مشروب غازي',
      15,
      Icons.local_drink,
      const Color(0xFFE3F2FD),
      const Color(0xFF90CAF9),
      id: 3,
    );

Restaurant _shop({String slug = 'supermarket', String name = 'سوبر ماركت النور'}) =>
    Restaurant(name, 'بقالة', 'الجيزة', 'شارع الهرم', 40, Icons.storefront,
        const Color(0xFFE8F5E9), const Color(0xFFA5D6A7),
        id: 7, typeSlug: slug);

Widget _host(Widget child) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(body: child),
    );

/// زرار بيفتح المسار الحقيقي اللي صفحة المحل بتستخدمه.
Widget _addButton(Future<bool> Function(BuildContext) onTap) => Builder(
      builder: (ctx) => Center(
        child: TextButton(
          onPressed: () => onTap(ctx),
          child: const Text('add'),
        ),
      ),
    );

void main() {
  testWidgets('صنف من غير groups: إضافة مباشرة من غير شيت', (t) async {
    final cart = CartModel();
    final shop = _shop();
    bool? added;
    await t.pumpWidget(_host(_addButton((ctx) async =>
        added = await chooseAndAddMenuItem(ctx, _plain(), cart, shop))));

    await t.tap(find.text('add'));
    await t.pumpAndSettle();

    expect(added, isTrue, reason: 'الإضافة المباشرة لازم ترجع true');
    expect(find.byType(ItemOptionsSheetV2), findsNothing,
        reason: 'صنف من غير اختيارات مابيفتحش شيت');
    expect(cart.lines.length, 1);
    expect(cart.lines.single.price, 15);
    expect(cart.lines.single.optionIds, isEmpty);
    expect(cart.lines.single.shop, 'سوبر ماركت النور');
  });

  testWidgets('صنف عنده groups: بيفتح الشيت ومابيضيفش قبل الاختيار', (t) async {
    final cart = CartModel();
    final shop = _shop(slug: 'restaurants', name: 'بيتزا كينج');
    bool? added;
    await t.pumpWidget(_host(
        _addButton((ctx) async => added = await chooseAndAddMenuItem(ctx, _burger(), cart, shop))));

    await t.tap(find.text('add'));
    await t.pumpAndSettle();

    expect(find.byType(ItemOptionsSheetV2), findsOneWidget);
    expect(find.text('الحجم'), findsOneWidget);
    expect(find.text('إضافات'), findsOneWidget);

    // قفل الشيت من غير اختيار: مفيش إضافة
    await t.tapAt(const Offset(10, 10));
    await t.pumpAndSettle();
    expect(added, isFalse);
    expect(cart.lines, isEmpty);
  });

  testWidgets('سوبر ماركت: كل حجم بسعره النهائي ومفيش أي علامة زائد', (t) async {
    final cart = CartModel();
    final shop = _shop();
    await t.pumpWidget(_host(
        _addButton((ctx) async => chooseAndAddMenuItem(ctx, _milk(), cart, shop))));

    await t.tap(find.text('add'));
    await t.pumpAndSettle();

    // الأساس 25 → 1 لتر = 25، 2 لتر = 45، 3 لتر = 65 (نهائي، مش فرق)
    expect(find.text('45 ج'), findsOneWidget);
    expect(find.text('65 ج'), findsOneWidget);
    expect(find.textContaining('+'), findsNothing,
        reason: 'المالك رفض صيغة «+45»: السعر لازم يظهر نهائي');
    expect(find.text('اختار الحجم الأول'), findsOneWidget,
        reason: 'الزرار المقفول بيقول المطلوب بوضوح');
  });

  testWidgets('الزرار بيتفعل بعد اختيار كل الإلزامي', (t) async {
    final cart = CartModel();
    final shop = _shop();
    await t.pumpWidget(_host(
        _addButton((ctx) async => chooseAndAddMenuItem(ctx, _milk(), cart, shop))));

    await t.tap(find.text('add'));
    await t.pumpAndSettle();

    FilledButton btn() => t.widget<FilledButton>(find.byKey(const Key('item_options_add')));
    expect(btn().onPressed, isNull, reason: 'مفيش اختيار لسه');

    await t.tap(find.text('3 لتر'));
    await t.pumpAndSettle();

    expect(btn().onPressed, isNotNull, reason: 'بعد اختيار الحجم الزرار يشتغل');
    expect(find.text('أضف للسلة · 65 ج'), findsOneWidget);
  });

  testWidgets('الإجمالي صح مع الإضافات والاختيار بيوصل للسلة', (t) async {
    final cart = CartModel();
    final shop = _shop(slug: 'restaurants', name: 'بيتزا كينج');
    bool? added;
    await t.pumpWidget(_host(
        _addButton((ctx) async => added = await chooseAndAddMenuItem(ctx, _burger(), cart, shop))));

    await t.tap(find.text('add'));
    await t.pumpAndSettle();

    await t.tap(find.text('كبير')); // 60 + 45 = 105
    await t.tap(find.text('جبنة زيادة')); // +10 = 115
    await t.pumpAndSettle();

    expect(find.text('الإضافات 10 ج'), findsOneWidget);
    expect(find.text('115 ج'), findsWidgets);
    expect(find.text('أضف للسلة · 115 ج'), findsOneWidget);

    await t.tap(find.byKey(const Key('item_options_add')));
    await t.pumpAndSettle();

    expect(added, isTrue);
    expect(cart.lines.single.price, 115, reason: 'السعر النهائي في السلة');
    expect(cart.lines.single.optionIds, containsAll(<int>[13, 14]));
    expect(cart.lines.single.optionIds.length, 2);
    expect(cart.lines.single.desc.contains('كبير'), isTrue);
    expect(cart.lines.single.desc.contains('جبنة زيادة'), isTrue);
  });
}
