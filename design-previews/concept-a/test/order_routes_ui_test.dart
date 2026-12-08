// السلة الموحّدة: محل وصيدلية بيروحوا نفس السلة على السيرفر (addToCart /
// cartPharmacyItem) وبعدها checkout واحد — طلب واحد بمحطتين. مفيش سطر بيتسيب
// في السلة المحلية ومفيش مسار صيدلية مباشر غير كـfallback لما السلة تكون مقفولة.
//   flutter test test/order_routes_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakeRoutesApi extends api.LaqinoApi {
  FakeRoutesApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];
  final shopItems = <Map>[];
  final pharmacyItems = <Map>[];
  /// لما تبقى true الـcheckout بيرد 409 (محل مقفول / حد المحطات / تغيّر سعر).
  bool checkout409 = false;

  @override
  Future<List<api.CartOrder>> cartOrders() async => [];

  @override
  Future<api.Cart> cart() async => api.Cart(false, 3, 0, null, const []);

  @override
  Future<void> clearCart() async {
    calls.add('clearCart');
  }

  @override
  Future<void> addToCart(int shopId, int itemId,
      {int qty = 1, List<int> optionIds = const [], int? regionId}) async {
    calls.add('addToCart:$shopId:$itemId:$qty');
  }

  @override
  Future<Map> cartPharmacyItem(int providerId, int offerId,
      {required int qty, int? regionId}) async {
    calls.add('cartPharmacyItem:$providerId:$offerId:$qty');
    pharmacyItems.add({'offer_id': offerId, 'qty': qty});
    return {'ok': true};
  }

  @override
  Future<Map> checkout(String dropoffText, String requestKey,
      {String? note, int? regionId, String? idempotencyKey}) async {
    calls.add('checkout:$dropoffText');
    if (checkout409) {
      throw api.ApiError(409, 'المحل «مطعم العمده» مقفول حاليًا', 'conflict',
          {'error': 'conflict', 'shop_id': 9});
    }
    return {'id': 42};
  }

  @override
  Future<Map> orderFromShop(int shopId,
      {required List<Map> items,
      required String dropoffText,
      String? note,
      String? requestKey,
      double? dropoffLat,
      double? dropoffLng,
      int? regionId,
      String vehicleType = 'motorcycle'}) async {
    calls.add('orderFromShop:$shopId');
    shopItems.addAll(items);
    return {'id': 43};
  }

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {
        'id': id,
        'name_ar': 'صيدلية النور',
        'address': 'شارع النصر 10',
        'items': [
          {'id': 101, 'title': 'بانادول 500', 'price': 45, 'image_ids': <int>[]},
        ],
      };

  @override
  Future<Map> orderFromPharmacy(int providerId,
      {required List<Map<String, dynamic>> items,
      required String dropoffText,
      String? note,
      String? requestKey,
      int? regionId}) async {
    calls.add('orderFromPharmacy:$providerId');
    pharmacyItems.addAll(items);
    return {'id': 44};
  }

  @override
  Future<api.CartOrder> cartOrder(int id) async => throw api.ApiError(404, 'x');
}

Widget wrap(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void shopLine(CartModel cart) => cart.add(
    const MenuItem('بيتزا مارجريتا', 'جبنة وريحان', 145,
        Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
        id: 7),
    shop: 'مطعم العمده',
    shopId: 9);

void pharmacyLine(CartModel cart) => cart.setPharmacyQty(
    providerId: 5,
    providerName: 'صيدلية النور',
    offerId: 101,
    name: 'بانادول 500',
    price: 45);

void main() {
  setUp(() {
    CartModel.shared.clear();
    live.active = true;
  });

  testWidgets('محل بس: الطلب بيروح على /cart/checkout بس', (t) async {
    await fonts(t);
    final fake = FakeRoutesApi();
    live.client = fake;
    shopLine(CartModel.shared);

    await t.pumpWidget(wrap(LiveCartPage(cart: CartModel.shared)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع النصر 10 جيزة');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(fake.calls.where((c) => c.startsWith('checkout')).length, 1);
    expect(fake.calls.where((c) => c.startsWith('orderFromPharmacy')), isEmpty);
    // سطر المحل اتبعت للسلة على السيرفر، وبعدها checkout واحد.
    expect(fake.calls.where((c) => c.startsWith('addToCart')).toList(),
        ['addToCart:9:7:1']);
    expect(CartModel.shared.count, 0);
  });

  testWidgets('صيدلية بس: بتتحط في السلة الموحّدة وبعدها checkout واحد',
      (t) async {
    await fonts(t);
    final fake = FakeRoutesApi();
    live.client = fake;
    pharmacyLine(CartModel.shared);
    await t.pumpWidget(wrap(LiveCartPage(cart: CartModel.shared)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع النصر 10 جيزة');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(fake.calls, contains('cartPharmacyItem:5:101:1'),
        reason: 'منتج الصيدلية بيتحط في السلة الموحّدة على السيرفر');
    expect(fake.calls.where((c) => c.startsWith('checkout')).length, 1,
        reason: 'طلب واحد');
    expect(fake.calls.where((c) => c.startsWith('orderFromPharmacy')), isEmpty,
        reason: 'المسار المباشر بقى fallback بس');
    expect(CartModel.shared.count, 0, reason: 'مفيش سطور بتفضل في السلة');
  });

  testWidgets('مختلط: محل + صيدلية = سلة واحدة وcheckout واحد وطلب بمحطتين',
      (t) async {
    await fonts(t);
    final fake = FakeRoutesApi();
    live.client = fake;
    shopLine(CartModel.shared);
    pharmacyLine(CartModel.shared);

    await t.pumpWidget(wrap(LiveCartPage(cart: CartModel.shared)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع النصر 10 جيزة');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    // السلة على السيرفر اتبنت بسطر المحل ومحطة الصيدلية، وبعدها checkout واحد.
    expect(fake.calls, contains('addToCart:9:7:1'));
    expect(fake.calls, contains('cartPharmacyItem:5:101:1'));
    expect(fake.calls.where((c) => c.startsWith('checkout')).length, 1,
        reason: 'طلب واحد بس');
    expect(fake.calls.where((c) => c.startsWith('orderFromPharmacy')), isEmpty);
    expect(fake.calls.where((c) => c.startsWith('orderFromShop')), isEmpty);
    final ci = fake.calls.indexWhere((c) => c.startsWith('checkout'));
    expect(fake.calls.indexOf('addToCart:9:7:1'), lessThan(ci),
        reason: 'سطر المحل بيتحط قبل الـcheckout');
    expect(fake.calls.indexOf('cartPharmacyItem:5:101:1'), lessThan(ci),
        reason: 'سطر الصيدلية بيتحط قبل الـcheckout');
    // ومفيش حاجة بتفضل في السلة
    expect(CartModel.shared.count, 0);
    expect(CartModel.shared.pharmacyLines, isEmpty,
        reason: 'سطور الصيدلية ما بتفضلش ورا');
  });

  testWidgets('409: رسالة واضحة والسطور بتفضل في السلة', (t) async {
    await fonts(t);
    final fake = FakeRoutesApi()..checkout409 = true;
    live.client = fake;
    shopLine(CartModel.shared);
    pharmacyLine(CartModel.shared);

    await t.pumpWidget(wrap(LiveCartPage(cart: CartModel.shared)));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع النصر 10 جيزة');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(fake.calls.where((c) => c.startsWith('checkout')).length, 1);
    // رسالة واضحة: سبب السيرفر + إن السلة زي ما هي (مش رسالة عامة).
    expect(find.textContaining('الطلب ما اتبعتش'), findsOneWidget,
        reason: 'المستخدم لازم يعرف إن الطلب ما اتبعتش والسلة زي ما هي');
    expect(find.textContaining('مقفول حاليًا'), findsOneWidget,
        reason: 'سبب الرفض من السيرفر لازم يبان');
    // ومفيش طلب اتعمل ولا سطر ضاع.
    expect(fake.calls.where((c) => c.startsWith('orderFromShop')), isEmpty);
    expect(fake.calls.where((c) => c.startsWith('orderFromPharmacy')), isEmpty);
    expect(CartModel.shared.shopLines.length, 1, reason: 'سطر المحل لسه في السلة');
    expect(CartModel.shared.pharmacyLines.length, 1,
        reason: 'سطر الصيدلية لسه في السلة');
  });
}
