// Group 9a: shop page reads GET /shops/<id>/profile.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('صفحة المحل بتقرأ البروفايل الحالي من السيرفر', (t) async {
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
      await c.login('01199200001', 'password1');
      final p = await c.shopProfile(48);
      expect(p['name_ar'], 'مطعم سلة أ');
    });
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    // بيانات قديمة عمدًا في الكارت: العنوان لازم يتصلّح من البروفايل
    const stale = Restaurant('مطعم سلة أ', 'قديم', 'قديمة', 'عنوان قديم', 0, Icons.restaurant, Colors.red, Colors.blue, id: 48, open: false);
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: RestaurantPage(cart: CartModel(), restaurant: stale))));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.textContaining('شارع الاختبار 1'), findsWidgets);
    expect(find.textContaining('عنوان قديم'), findsNothing);
    expect(find.text('مفتوح الآن'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
