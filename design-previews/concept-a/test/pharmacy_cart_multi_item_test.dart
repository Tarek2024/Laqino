// سلة الصيدلية = نفس سلة التطبيق (CartModel.shared): منتج الصيدلية بيدخلها
// كسطر نوعه 'pharmacy'، وبيظهر في LiveCartPage في مجموعة «صيدلية [الاسم]»
// جنب مجموعات المحلات. ومسار إرسال الصيدلية زي ما هو: طلب واحد بسطر لكل منتج.
//   flutter test test/pharmacy_cart_multi_item_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/cart_bar.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  final orders = <Map>[];

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {
        'id': id,
        'name_ar': 'صيدلية النور',
        'address': 'شارع النصر 10',
        'items': [
          {
            'id': 101,
            'title': 'بانادول 500',
            'brand': 'GSK',
            'price': 45,
            'image_ids': <int>[],
          },
          {
            'id': 102,
            'title': 'فيتامين سي',
            'brand': 'MEPACO',
            'price': 70,
            'image_ids': <int>[],
          },
        ],
      };

  @override
  Future<api.Cart> cart() async => throw api.ApiError(404, 'no cart');

  @override
  Future<void> clearCart() async {}

  @override
  Future<void> addToCart(int shopId, int itemId,
      {int qty = 1, List<int> optionIds = const [], int? regionId}) async {}

  /// السلة الموحّدة مقفولة (404) => مسار الصيدلية المباشر: طلب واحد بسطر
  /// لكل منتج. التست ده بيحمي المسار الاحتياطي.
  @override
  Future<Map> cartPharmacyItem(int providerId, int offerId,
          {required int qty, int? regionId}) async =>
      throw api.ApiError(404, 'السلة مقفولة');

  @override
  Future<Map> orderFromPharmacy(int providerId,
      {required List<Map<String, dynamic>> items,
      required String dropoffText,
      String? note,
      String? requestKey,
      int? regionId}) async {
    orders.add({
      'provider': providerId,
      'items': items,
      'dropoff': dropoffText,
    });
    return {'id': 999};
  }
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

Future<void> openPharmacy(WidgetTester t, FakePharmacyApi fake) async {
  await fonts(t);
  live.client = fake;
  // الإضافة للسلة بقت فعل تنفيذي متبوّب بالدخول (زائر = بوابة دخول)،
  // فالتيستات دي بتشتغل كعميل مسجّل — والـfake بيغطي نداءات السلة.
  live.active = true;
  await t.pumpWidget(
      wrap(const LivePharmacyPage(pharmacyId: 5, name: 'صيدلية النور')));
  await settle(t);
}

void main() {
  setUp(() => CartModel.shared.clear());

  testWidgets('منتج الصيدلية بيدخل سلة التطبيق ويظهر في شاشة السلة', (t) async {
    final fake = FakePharmacyApi();
    await openPharmacy(t, fake);

    expect(CartModel.shared.pharmacyLines, isEmpty);
    // مفيش شريط سلة قبل ما يتحط حاجة.
    expect(find.byKey(const Key('cart_bar')), findsNothing);

    await t.tap(find.byKey(const Key('ph_qty_add_101')));
    await settle(t);

    // السطر دخل السلة المشتركة نفسها، مش خريطة محلية.
    final lines = CartModel.shared.pharmacyLines;
    expect(lines.length, 1);
    expect(lines.single.kind, 'pharmacy');
    expect(lines.single.offerId, 101);
    expect(lines.single.providerId, 5);
    expect(lines.single.providerName, 'صيدلية النور');
    expect(CartModel.shared.count, 1);

    // نفس شريط السلة العايم بتاع المطاعم: بيظهر أول ما يتحط منتج، وبيفتح
    // نفس شاشة السلة. ومفيش زرار سلة تاني في الهيدر.
    // مفيش شريط سلة عايم في صفحة الصيدلية — مدخل السلة الوحيد هو أيقونة
    // السلة في شريط التنقل.
    expect(find.byKey(const Key('cart_bar')), findsNothing);
    expect(find.byKey(const Key('pharmacy_cart_btn')), findsNothing);
    expect(find.text('عرض السلة'), findsNothing);
    // ونفس شريط التنقل السفلي بتاع المطعم موجود، وأيقونة السلة فيه شغالة.
    expect(find.byKey(const Key('nav_home')), findsOneWidget);
    expect(find.byKey(const Key('nav_search')), findsOneWidget);
    expect(find.byKey(const Key('nav_cart')), findsOneWidget);
    await t.tap(find.byKey(const Key('nav_cart')));
    await settle(t);

    expect(find.byKey(const Key('cart_ph_group_5')), findsOneWidget);
    expect(find.byKey(const Key('cart_ph_line_101')), findsOneWidget);
    expect(find.text('صيدلية صيدلية النور'), findsNothing);
    expect(find.byKey(const Key('cart_ph_total_5')), findsOneWidget);
  });

  testWidgets('سلة واحدة: صنف محل + صنف صيدلية مع بعض', (t) async {
    await fonts(t);
    live.active = true;
    final cart = CartModel.shared;
    cart.add(
        const MenuItem('بيتزا مارجريتا', 'جبنة وريحان', 145,
            Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
            id: 7),
        shop: 'مطعم العمده',
        shopId: 9);
    cart.setPharmacyQty(
        providerId: 5,
        providerName: 'صيدلية النور',
        offerId: 101,
        name: 'بانادول 500',
        price: 45);

    await t.pumpWidget(wrap(LiveCartPage(cart: cart)));
    await settle(t);

    // مجموعتين في نفس السلة.
    expect(find.text('مطعم العمده'), findsWidgets);
    expect(find.byKey(const Key('cart_ph_group_5')), findsOneWidget);
    expect(find.byKey(const Key('cart_ph_line_101')), findsOneWidget);
    expect(find.text('بانادول 500'), findsOneWidget);
    expect(cart.count, 2);

    // تعديل كمية سطر الصيدلية من السلة نفسها.
    await t.tap(find.byKey(const Key('cart_ph_qty_101')));
    await settle(t);
    cart.setPharmacyQty(
        providerId: 5,
        providerName: 'صيدلية النور',
        offerId: 101,
        name: 'بانادول 500',
        price: 45,
        qty: 3);
    await settle(t);
    expect(cart.pharmacyQtyOf(5, 101), 3);
    expect(cart.pharmacySubtotalById(5), 135);

    // الحذف بيشيل سطر الصيدلية من السلة المشتركة.
    await t.tap(find.byKey(const Key('cart_ph_del_101')));
    await settle(t);
    expect(cart.pharmacyLines, isEmpty);
    expect(cart.count, 1);
  });

  testWidgets('إرسال الصيدلية زي ما هو: طلب واحد بسطرين', (t) async {
    final fake = FakePharmacyApi();
    await openPharmacy(t, fake);

    await t.tap(find.byKey(const Key('ph_qty_add_101')));
    await settle(t);
    await t.tap(find.byKey(const Key('ph_card_102')));
    await settle(t);
    await t.tap(find.byKey(const Key('pd_qty_add')));
    await t.pump();
    await t.tap(find.byKey(const Key('pd_add_btn')));
    await settle(t);
    expect(CartModel.shared.pharmacyLines.length, 2);

    // الطلب كله من جوه السلة: أيقونة السلة في شريط التنقل.
    live.active = true; // شاشة السلة بتعرض زرار الإرسال في الوضع المتصل بس
    await t.tap(find.byKey(const Key('nav_cart')));
    await settle(t);
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع النصر 10');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(fake.orders.length, 1, reason: 'لازم يكون طلب واحد مش طلب لكل منتج');
    final items = (fake.orders.single['items'] as List).cast<Map>();
    expect(items.length, 2);
    expect(items.map((e) => e['offer_id']).toSet(), {101, 102});
    expect(fake.orders.single['dropoff'], 'شارع النصر 10');
    // بعد الإرسال الناجح السلة بتتفضّى من سطور الصيدلية دي.
    expect(CartModel.shared.pharmacyLines, isEmpty);
  });

  testWidgets('سلة فيها رد صيدلية بس: الشريط العايم بيظهر ويعدّها', (t) async {
    await fonts(t);
    live.active = true;
    CartModel.shared.setRxReplies([
      {
        'prescription_id': 3,
        'provider_id': 5,
        'pharmacy_name': 'النور',
        'orderable': true,
        'lines': [
          {'name': 'أموكسيل', 'qty': 1, 'unit_price': 60, 'line_total': 60},
          {'name': 'بانادول', 'qty': 2, 'unit_price': 20, 'line_total': 40},
        ],
      }
    ]);
    await t.pumpWidget(wrap(Scaffold(
        body: Center(child: CartBar(cart: CartModel.shared)))));
    await settle(t);
    expect(find.byKey(const Key('cart_bar')), findsOneWidget);
    expect(CartModel.shared.rxCount, 1);
    expect(CartModel.shared.rxTotal, 100);
    expect(find.text('1'), findsOneWidget); // عدد المحطات في الـbadge
    expect(find.textContaining('100'), findsOneWidget);

    // ولما تنشال، الشريط يختفي.
    CartModel.shared.setRxReplies(const []);
    await settle(t);
    expect(find.byKey(const Key('cart_bar')), findsNothing);
  });
}
