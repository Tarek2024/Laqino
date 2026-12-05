// إرسال السلة: مفتاح واحد ثابت لكل محاولة — لو الطلب نجح على السيرفر وضاع
// الرد (شبكة/timeout) وإعادة المحاولة بتبعت نفس الـrequest_key، مش طلب تاني
// وأجرة تانية. وكمان رقم واتساب المندوب بيتطبّع لأي شكل.
//   flutter test test/cart_checkout_retry_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/login.dart';

class FakeCheckoutApi extends api.LaqinoApi {
  FakeCheckoutApi() : super(base: 'http://127.0.0.1:9');
  final keys = <String>[];
  final idem = <String?>[];
  int failures = 1; // أول محاولة تفشل (رد ضايع)
  @override
  Future<api.Cart> cart() async => api.Cart(true, 3, 0, null, const [], const [], true);
  @override
  Future<void> clearCart() async {}
  @override
  Future<void> addToCart(int shopId, int itemId, {int qty = 1, List<int> optionIds = const [], int? regionId}) async {}
  @override
  Future<Map> checkout(String address, String requestKey,
      {String? note, int? regionId, String? idempotencyKey}) async {
    keys.add(requestKey);
    idem.add(idempotencyKey);
    if (failures > 0) {
      failures--;
      throw Exception('network lost after the server accepted it');
    }
    return {'id': 55};
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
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

CartModel cartWithOneLine() => CartModel()
  ..add(
      const MenuItem('شاورما', 'ساندوتش', 60, Icons.fastfood_outlined, Color(0xFFFF6B00), Color(0xFFC2410C), id: 5),
      shop: 'محل النور',
      shopId: 7);

void main() {
  test('رقم واتساب: كل الأشكال بتطلع 20xxxxxxxxxx', () {
    expect(waNumber('01012345678'), '201012345678');
    expect(waNumber('1012345678'), '201012345678', reason: 'من غير الصفر');
    expect(waNumber('00201012345678'), '201012345678');
    expect(waNumber('201012345678'), '201012345678');
    expect(waNumber('+20 101 234 5678'), '201012345678');
    expect('https://wa.me/${waNumber('1012345678')}', 'https://wa.me/201012345678');
  });

  testWidgets('إعادة المحاولة بعد رد ضايع بتبعت نفس الـrequest_key', (t) async {
    await fonts(t);
    final f = FakeCheckoutApi();
    live.client = f;
    live.active = true;
    final cart = cartWithOneLine();

    await t.pumpWidget(host(LiveCartPage(cart: cart)));
    await settle(t);

    await t.enterText(find.byKey(const Key('cart_delivery_address')), 'شارع الهرم 15، الجيزة');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(f.keys.length, 1, reason: 'المحاولة الأولى وصلت للسيرفر');
    expect(find.text('اطلب توصيل'), findsOneWidget, reason: 'لسه في السلة بعد الفشل');

    // المستخدم بيدوس تاني بعد ما الرد ضاع
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(f.keys.length, 2);
    expect(f.keys[1], f.keys[0],
        reason: 'نفس المفتاح — وإلا السيرفر بيعمل طلب تاني وأجرة تانية');
    // نفس Idempotency-Key على المحاولتين، وبطول مطابق للعقد (8-96).
    expect(f.idem.length, 2);
    expect(f.idem[1], f.idem[0], reason: 'مفتاح الإعادة ما بيتغيّرش');
    expect(f.idem[0], isNotNull);
    expect(f.idem[0]!.length, inInclusiveRange(8, 96));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الزائر: زرار «سجّل دخول» بيفتح شاشة الدخول', (t) async {
    await fonts(t);
    live.client = FakeCheckoutApi();
    live.active = false;

    await t.pumpWidget(host(LiveCartPage(cart: cartWithOneLine())));
    await settle(t);

    expect(find.byKey(const Key('cart_login_needed')), findsOneWidget);
    expect(find.byKey(const Key('cart_login_btn')), findsOneWidget,
        reason: 'الزائر لازم يلاقي طريق للدخول مش نص بس');

    await t.tap(find.byKey(const Key('cart_login_btn')));
    await settle(t);
    expect(find.byType(LoginScreen), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
