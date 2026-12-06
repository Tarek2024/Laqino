// صورة الصنف في صفحة المطعم: الضغط عليها بيفتح العارض ملء الشاشة (نفس عارض
// السوق/الصيدلية) بدل ما تكون صورة ساكنة.
//   flutter test test/menu_photo_viewer_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';

class FakeShopApi extends api.LaqinoApi {
  FakeShopApi() : super(base: 'http://127.0.0.1:9');

  @override
  Future<Map> shopProfile(int shopId) async => {'id': shopId};

  @override
  Future<List<api.MenuItem>> menu(int shopId) async => [
        api.MenuItem(7, 'بيتزا مارجريتا', 'وصف', 120, [11, 12]),
        api.MenuItem(8, 'فطيرة مش', 'وصف', 60, []),
      ];

  // الشاشة بتحمّل المنيو بالأقسام من menuPage — بنفس الأصناف بتاعة menu().
  @override
  Future<api.MenuPage> menuPage(int shopId,
          {int? categoryId,
          String q = '',
          int limit = api.LaqinoApi.menuMaxLimit,
          int offset = 0,
          bool allPages = true}) async =>
      api.MenuPage(
          categories: const [],
          items: await menu(shopId),
          total: 2,
          hasMore: false);

  @override
  String shopImageUrl(int shopId, int fileId) =>
      'http://127.0.0.1:9/shops/$shopId/images/$fileId';
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('ضغطة صورة الصنف بتفتح العارض', (t) async {
    await fonts(t);
    live.client = FakeShopApi();
    live.active = true;
    addTearDown(() => live.active = false);
    await t.pumpWidget(host(RestaurantPage(
        cart: CartModel(),
        restaurant: const Restaurant('مطعم تجريبي', 'مطاعم', 'الجيزة', 'شارع',
            3, Icons.restaurant_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
            id: 7, typeId: 1, typeSlug: 'restaurants'))));
    await settle(t);

    final photo = find.byKey(const Key('menu_photo_7'));
    expect(photo, findsOneWidget);
    await t.tap(photo);
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsOneWidget);
    expect(find.byKey(const Key('viewer_close')), findsOneWidget);
    // صنف من غير صور: الضغطة مش بتفتح حاجة.
    await t.tap(find.byKey(const Key('viewer_close')));
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsNothing);
    expect(find.byKey(const Key('menu_photo_8')), findsOneWidget);
  });
}
