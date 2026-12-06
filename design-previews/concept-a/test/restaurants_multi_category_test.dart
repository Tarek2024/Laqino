// شريط أنواع المحلات بيفلتر كل التصنيفات (مش المطاعم بس): سوبر ماركت، أدوات
// منزلية، وأي نوع جديد بيتضاف بعدين — الشرائح بالـid، والفلترة بـtypeId.
// أوفلاين بالكامل: مفيش سيرفر، الحالة بتتظبط على live مباشرة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

Future<void> _boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.active = true;
  live.activeRegion = const Region(3, 'الجيزة', level: 1);
}

Future<void> _pumpTab(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
  await t.pump(const Duration(milliseconds: 400));
}

Restaurant _shop(String name, String typeName, int typeId, String slug) =>
    Restaurant(name, typeName, 'الجيزة', 'شارع', 5, Icons.storefront,
        const Color(0xFF1B2A4A), const Color(0xFF2E4A7D),
        typeId: typeId, typeSlug: slug);

void main() {
  testWidgets('شريط الأنواع بيفلتر كل التصنيفات: مطاعم/سوبر ماركت/نوع من غير سلَج',
      (t) async {
    await _boot(t);
    live.shopTypeList = [
      {'id': 1, 'slug': 'restaurants', 'name_ar': 'مطاعم'},
      {'id': 2, 'slug': 'supermarket', 'name_ar': 'سوبر ماركت'},
      {'id': 3, 'slug': '', 'name_ar': 'أدوات منزلية'}, // نوع جديد لسه من غير سلَج
    ];
    restaurants = [
      _shop('مطعم الأمل', 'مطاعم', 1, 'restaurants'),
      _shop('سوبر النور', 'سوبر ماركت', 2, 'supermarket'),
      _shop('بيت الأدوات', 'أدوات منزلية', 3, ''),
    ];
    await _pumpTab(t);

    final seen = <String>[];
    for (final e in find.byWidgetPredicate((w) => w.runtimeType.toString() == 'Text', skipOffstage: false).evaluate()) {
      final d = (e.widget as dynamic).data;
      if (d is String) seen.add(d);
    }
    // الافتراضي: نوع التاب نفسه (مطاعم) — التاب بيفتح على المطاعم مش على كل الأنواع
    expect(find.byKey(const Key('shop_chip_all'), skipOffstage: false),
        findsOneWidget);
    expect(
        t.widget<ChoiceChip>(
            find.byKey(const Key('shop_chip_type:1'), skipOffstage: false)).selected,
        isTrue,
        reason: 'الافتراضي شريحة نوع التاب (مطاعم)');
    expect(
        t.widget<ChoiceChip>(
            find.byKey(const Key('shop_chip_all'), skipOffstage: false)).selected,
        isFalse);
    expect(find.byKey(const Key('shop_chip_restaurants'), skipOffstage: false),
        findsNothing,
        reason: 'مفيش شريحة مبنية على السلَج «restaurants»');
    expect(find.byKey(const Key('shop_chip_shops'), skipOffstage: false),
        findsNothing,
        reason: 'مفيش شريحة «محلات» = كل اللي مش مطاعم');
    expect(find.text('مطعم الأمل', skipOffstage: false), findsWidgets);
    expect(find.text('سوبر النور', skipOffstage: false), findsNothing,
        reason: 'التاب بيفتح على المطاعم بس');
    expect(find.text('بيت الأدوات', skipOffstage: false), findsNothing);

    // سوبر ماركت (نوع تاني، مش مطاعم)
    await t.ensureVisible(
        find.byKey(const Key('shop_chip_type:2'), skipOffstage: false));
    await t.tap(find.byKey(const Key('shop_chip_type:2'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets,
        reason: 'شريحة السوبر ماركت بتفلتر على نوعه');
    expect(find.text('مطعم الأمل', skipOffstage: false), findsNothing);
    expect(find.text('بيت الأدوات', skipOffstage: false), findsNothing);

    // نوع جديد من غير سلَج
    await t.ensureVisible(
        find.byKey(const Key('shop_chip_type:3'), skipOffstage: false));
    await t.tap(find.byKey(const Key('shop_chip_type:3'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets,
        reason: 'النوع من غير سلَج بيظهر كشريحة وبيفلتر');
    expect(find.text('سوبر النور', skipOffstage: false), findsNothing);

    // رجوع لـ«الكل»
    await t.ensureVisible(
        find.byKey(const Key('shop_chip_all'), skipOffstage: false));
    await t.pump();
    await t.tap(find.byKey(const Key('shop_chip_all'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('مطعم الأمل', skipOffstage: false), findsWidgets);
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets);
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الشريط بيظهر حتى لو مفيش ولا محل من نوع اسمه restaurants',
      (t) async {
    await _boot(t);
    live.shopTypeList = [
      {'id': 7, 'slug': 'supermarket', 'name_ar': 'سوبر ماركت'},
      {'id': 8, 'slug': '', 'name_ar': 'أدوات منزلية'},
    ];
    restaurants = [
      _shop('سوبر النور', 'سوبر ماركت', 7, 'supermarket'),
      _shop('بيت الأدوات', 'أدوات منزلية', 8, ''),
    ];
    await _pumpTab(t);

    expect(find.byKey(const Key('shop_type_bar'), skipOffstage: false),
        findsOneWidget,
        reason: 'أكتر من نوع موجود = الشريط يظهر، من غير أي شرط على سلَج restaurants');
    // مفيش نوع اسمه مطاعم: الافتراضي بيرجع لـ«الكل» بدل قايمة فاضية
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets);
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets);
    await t.tap(find.byKey(const Key('shop_chip_type:8'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets);
    expect(find.text('سوبر النور', skipOffstage: false), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('نوع واحد بس = مفيش شريط', (t) async {
    await _boot(t);
    live.shopTypeList = [
      {'id': 7, 'slug': 'supermarket', 'name_ar': 'سوبر ماركت'},
    ];
    restaurants = [
      _shop('سوبر النور', 'سوبر ماركت', 7, 'supermarket'),
      _shop('سوبر الفجر', 'سوبر ماركت', 7, 'supermarket'),
    ];
    await _pumpTab(t);
    expect(find.byKey(const Key('shop_type_bar'), skipOffstage: false),
        findsNothing,
        reason: 'نوع واحد مفيش حاجة تفلتر بينها');
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets);
    expect(find.text('سوبر الفجر', skipOffstage: false), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
