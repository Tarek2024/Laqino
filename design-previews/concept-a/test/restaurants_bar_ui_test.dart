// شريط أنواع المحلات على السيرفر الحقيقي: «الكل» افتراضي، وشرائح بالـtypeId.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('الشريط بيفلتر بالـtypeId من بيانات السيرفر', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01199200001', 'password1');
      live.client = c;
      live.active = true;
      await live.loadShops();
    });
    final rest = restaurants.where((r) => r.typeSlug == 'restaurants').toList();
    final other = restaurants.where((r) => r.typeSlug != 'restaurants').toList();
    debugPrint('restaurants=${rest.length} other=${other.length} types=${live.shopTypeList.length}');
    expect(rest, isNotEmpty);
    expect(other, isNotEmpty);
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
    await t.pump(const Duration(milliseconds: 500));
    // الافتراضي «الكل»: مفيش تصنيف مخفي، والشريحة الأولى «الكل»
    expect(find.byKey(const Key('shop_chip_all')), findsOneWidget);
    expect(find.byKey(const Key('shop_chip_restaurants')), findsNothing);
    expect(find.byKey(const Key('shop_chip_shops')), findsNothing);
    expect(find.byKey(Key('shop_chip_type:${rest.first.typeId}')), findsOneWidget);
    expect(find.byKey(Key('shop_chip_type:${other.first.typeId}')), findsOneWidget);
    expect(find.text(rest.first.name), findsWidgets);
    expect(find.text(other.first.name), findsWidgets);
    // نوع تاني بيفلتر على نوعه
    await t.tap(find.byKey(Key('shop_chip_type:${other.first.typeId}')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(other.first.name), findsWidgets);
    expect(find.text(rest.first.name), findsNothing);
    // نوع المطاعم بيفلتر على المطاعم
    await t.tap(find.byKey(Key('shop_chip_type:${rest.first.typeId}')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(rest.first.name), findsWidgets);
    expect(find.text(other.first.name), findsNothing);
    // رجوع للكل
    await t.tap(find.byKey(const Key('shop_chip_all')));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text(rest.first.name), findsWidgets);
    expect(find.text(other.first.name), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
