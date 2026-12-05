// زر «اطلب توصيل» في شاشة السلة: الضغطة الحقيقية على الزر الحقيقي هي اللي
// بتعمل الطلب. التست القديم في delivery_cycle كان بيتأكد إن اللافتة
// «جاري الإرسال...» ظهرت وبعدها بيعمل الطلب بنفسه من الـAPI — يعني زر
// بيعرض لافتة ومش بيبعت حاجة كان هيعدّي. ده بيثبت الإرسال عند حدود الـAPI
// من غير سيرفر (fake client).
//   flutter test test/cart_button_creates_order_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/tracking.dart';

class FakeOrderApi extends api.LaqinoApi {
  FakeOrderApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];
  String? checkoutDropoff;
  String? checkoutKey;
  int? checkoutRegion;
  /// نبطّئ الـcheckout شوية عشان نشوف حالة «جاري الإرسال...».
  bool slow = false;

  @override
  Future<api.Cart> cart() async => api.Cart(false, 3, 0, null, const []);

  @override
  Future<void> clearCart() async => calls.add('clearCart');

  @override
  Future<void> addToCart(int shopId, int itemId,
          {int qty = 1, List<int> optionIds = const [], int? regionId}) async =>
      calls.add('addToCart:$shopId:$itemId:$qty');

  @override
  Future<Map> checkout(String dropoffText, String requestKey,
      {String? note, int? regionId, String? idempotencyKey}) async {
    calls.add('checkout');
    checkoutDropoff = dropoffText;
    checkoutKey = requestKey;
    checkoutRegion = regionId;
    if (slow) await Future<void>.delayed(const Duration(milliseconds: 400));
    return {'id': 4242, 'status': 'searching'};
  }

  @override
  Future<api.CartOrder> cartOrder(int id) async =>
      throw api.ApiError(404, 'لا يوجد');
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
  t.view.physicalSize = const Size(430, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('الضغطة على «اطلب توصيل» بتعمل الطلب فعلًا', (t) async {
    await fonts(t);
    final fake = FakeOrderApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });

    final cart = CartModel();
    addTearDown(cart.clear);
    cart.add(
        const MenuItem('بيتزا', '', 90, Icons.local_pizza_outlined,
            Color(0xFFFF6B00), Color(0xFFC2410C),
            id: 7),
        shop: 'مطعم الواجهة',
        shopId: 9);

    await t.pumpWidget(host(LiveCartPage(cart: cart)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع سعد 5 — الدور التاني');
    await t.pump();

    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    // الطلب اتعمل من الضغطة نفسها — مش من كود التست.
    expect(fake.calls, contains('checkout'),
        reason: 'الزر لازم يبعت الطلب عند حدود الـAPI');
    expect(fake.checkoutDropoff, 'شارع سعد 5 — الدور التاني');
    expect(fake.checkoutKey, isNotNull);
    expect((fake.checkoutKey ?? '').length, greaterThan(7));
    expect(fake.checkoutRegion, 3, reason: 'منطقة العميل بتتبعت مع الطلب');
    // نفس تسلسل السلة الموحّدة قبل الـcheckout.
    expect(fake.calls.indexOf('addToCart:9:7:1'),
        lessThan(fake.calls.indexOf('checkout')));
    // والسلة بتفضى بعد النجاح.
    expect(cart.count, 0);
    // والشاشة اللي بعد الطلب بتفتح بالطلب اللي السيرفر رجّعه.
    expect(find.byType(LiveTrackingPage), findsOneWidget);
  });

  testWidgets('وهو شغّال: لافتة «جاري الإرسال...» ظاهرة والطلب بيتم', (t) async {
    await fonts(t);
    final fake = FakeOrderApi()..slow = true;
    live.client = fake;
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });
    final cart = CartModel();
    addTearDown(cart.clear);
    cart.add(
        const MenuItem('بيتزا', '', 90, Icons.local_pizza_outlined,
            Color(0xFFFF6B00), Color(0xFFC2410C),
            id: 7),
        shop: 'مطعم الواجهة',
        shopId: 9);

    await t.pumpWidget(host(LiveCartPage(cart: cart)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع سعد 5');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await t.pump();
    expect(find.text('جاري الإرسال...'), findsOneWidget,
        reason: 'حالة الإرسال بتبان والطلب شغّال');
    await settle(t);
    expect(fake.calls, contains('checkout'));
  });
}
