// حارس شريط الفلتر: لو السيرفر مش فيه نوع slug='restaurants' (اسم/سلَج متغيّر عند الإدارة)
// التاب لازم يعرض المحلات كلها — مش تاب فاضي. ده اللي المالك شكا منه («المطاعم مش شغالة خالص»).
// التست ده بيفشل لو رجعنا _bar لغير شرط _hasRestaurantsSlug.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

void main() {
  testWidgets('من غير نوع slug=restaurants التاب بيعرض المحلات كلها (مش فاضي)', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    // الإدارة سمّت النوع بسلَج تاني: مفيش 'restaurants' خالص
    live.shopTypeList = [
      {'id': 4, 'slug': 'matam', 'name_ar': 'مطاعم', 'name_en': 'Restaurants'}
    ];
    restaurants = [
      const Restaurant('مطعم الأمل', 'مطاعم', 'الجيزة', 'شارع النصر 5', 3,
          Icons.storefront, Color(0xFF1B2A4A), Color(0xFF2E4A7D),
          typeId: 4, typeSlug: 'matam'),
    ];

    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: RestaurantsTab(cart: CartModel())))));
    await t.pump(const Duration(milliseconds: 400));

    expect(find.text('مطعم الأمل', skipOffstage: false), findsWidgets,
        reason: 'مفيش نوع اسمه restaurants: التاب لازم يعرض المحلات بدل ما يفضل فاضي');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
