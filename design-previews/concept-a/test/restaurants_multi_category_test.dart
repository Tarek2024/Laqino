// فلترة شريط الأنواع لكل التصنيفات (مش المطاعم بس): سوبر ماركت، أدوات منزلية،
// وأي نوع جديد بيتضاف بعدين — الشرائح بالـid، والفلترة بـtypeId.
// أوفلاين بالكامل: مفيش سيرفر، الحالة بتتظبط على live مباشرة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

void main() {
  testWidgets('شريط الأنواع بيفلتر كل التصنيفات: مطاعم/سوبر ماركت/نوع من غير سلَج', (t) async {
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
      {'id': 1, 'slug': 'restaurants', 'name_ar': 'مطاعم'},
      {'id': 2, 'slug': 'supermarket', 'name_ar': 'سوبر ماركت'},
      {'id': 3, 'slug': '', 'name_ar': 'أدوات منزلية'}, // نوع جديد لسه من غير سلَج
    ];
    restaurants = [
      const Restaurant('مطعم الأمل', 'مطاعم', 'الجيزة', 'شارع 1', 3,
          Icons.storefront, Color(0xFF1B2A4A), Color(0xFF2E4A7D),
          typeId: 1, typeSlug: 'restaurants'),
      const Restaurant('سوبر النور', 'سوبر ماركت', 'الجيزة', 'شارع 2', 9,
          Icons.local_grocery_store, Color(0xFF1B2A4A), Color(0xFF2E4A7D),
          typeId: 2, typeSlug: 'supermarket'),
      const Restaurant('بيت الأدوات', 'أدوات منزلية', 'الجيزة', 'شارع 3', 5,
          Icons.home_outlined, Color(0xFF1B2A4A), Color(0xFF2E4A7D),
          typeId: 3, typeSlug: ''),
    ];

    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
    await t.pump(const Duration(milliseconds: 400));

    // الافتراضي: مطاعم بس
    expect(find.text('مطعم الأمل', skipOffstage: false), findsWidgets);
    expect(find.text('سوبر النور', skipOffstage: false), findsNothing);

    // سوبر ماركت (نوع تاني، مش مطاعم)
    await t.ensureVisible(find.byKey(const Key('shop_chip_type:2'), skipOffstage: false));
    await t.tap(find.byKey(const Key('shop_chip_type:2'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets,
        reason: 'شريحة السوبر ماركت بتفلتر على نوعه');
    expect(find.text('مطعم الأمل', skipOffstage: false), findsNothing);
    expect(find.text('بيت الأدوات', skipOffstage: false), findsNothing);

    // نوع جديد من غير سلَج
    await t.ensureVisible(find.byKey(const Key('shop_chip_type:3'), skipOffstage: false));
    await t.tap(find.byKey(const Key('shop_chip_type:3'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets,
        reason: 'النوع من غير سلَج بيظهر كشريحة وبيفلتر');
    expect(find.text('سوبر النور', skipOffstage: false), findsNothing);

    // «محلات» = كل اللي مش مطاعم
    await t.tap(find.byKey(const Key('shop_chip_shops'), skipOffstage: false));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('سوبر النور', skipOffstage: false), findsWidgets);
    expect(find.text('بيت الأدوات', skipOffstage: false), findsWidgets);
    expect(find.text('مطعم الأمل', skipOffstage: false), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
