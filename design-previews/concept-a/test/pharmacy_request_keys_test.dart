// سلة فيها صيدليتين: كل صيدلية بتاخد مفتاح طلب لوحدها.
// قبل كده كان فيه مفتاح واحد للسلة كلها، والسيرفر (UNIQUE(customer_id,
// request_key) على product_orders) كان بيرد «مكرر» للصيدلية التانية، فطلبها
// ما كانش بيتعمل والتطبيق كان بيفضّي سطورها ويقول نجح.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';

class _FakeApi extends api.LaqinoApi {
  _FakeApi() : super(base: 'http://127.0.0.1:9');

  /// كل نداء: 'providerId:requestKey'
  final calls = <String>[];
  /// الطلبات اللي اتعملت فعلًا: orderId -> requestKey
  final orders = <int, String>{};
  final _byKey = <String, int>{};
  int _next = 500;
  int failTimes = 0;
  /// صيدلية معيّنة تفشل مرة واحدة (نت قطع) — عشان نجرّب إعادة المحاولة.
  int failProviderOnce = 0;
  /// الرد ضاع بعد ما السيرفر سجّل الطلب فعلًا (شبكة/timeout).
  bool loseResponseOnce = false;
  /// أول مفتاح يتقال عليه «مستخدم لطلب تاني» — زي السيرفر بالظبط:
  /// المفتاح ده يفضل مرفوض بعد كده.
  bool conflictOnce = false;
  final _blockedKeys = <String>{};

  List<String> get requestKeys =>
      [for (final c in calls) c.split(':').skip(1).join(':')];

  @override
  Future<List<api.CartOrder>> cartOrders() async => const <api.CartOrder>[];

  @override
  Future<api.Cart> cart() async => throw api.ApiError(404, 'no cart');

  @override
  Future<void> clearCart() async {}

  @override
  Future<void> addToCart(int shopId, int itemId,
      {int qty = 1, List<int> optionIds = const [], int? regionId}) async {}

  /// السلة الموحّدة مقفولة على السيرفر (404) => التطبيق بيرجع لمسار الصيدلية
  /// المباشر بمفتاح لكل صيدلية. ده اللي التستات دي بتحميه.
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
    calls.add('$providerId:${requestKey ?? ''}');
    if (failTimes > 0) {
      failTimes--;
      throw api.ApiError(500, 'النت قطع');
    }
    if (failProviderOnce != 0 && failProviderOnce == providerId) {
      failProviderOnce = 0;
      throw api.ApiError(500, 'النت قطع');
    }
    final k = requestKey ?? '';
    if (conflictOnce) {
      conflictOnce = false;
      _blockedKeys.add(k);
      throw api.ApiError(409, 'مفتاح الطلب ده مستخدم لطلب تاني');
    }
    if (_blockedKeys.contains(k)) {
      throw api.ApiError(409, 'مفتاح الطلب ده مستخدم لطلب تاني');
    }
    final dup = _byKey[k];
    if (dup != null) return {'id': dup, 'status': 'new', 'duplicate': true};
    final id = _next++;
    _byKey[k] = id;
    orders[id] = k;
    if (loseResponseOnce) {
      loseResponseOnce = false;
      throw api.ApiError(500, 'النت قطع بعد ما الطلب اتسجل');
    }
    return {'id': id, 'status': 'new'};
  }
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _open(WidgetTester t, CartModel cart, _FakeApi fake) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 3000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.client = fake;
  live.active = true;
  live.activeRegion = const Region(3, 'الجيزة', level: 1);
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl, child: LiveCartPage(cart: cart))));
  await _settle(t);
  await t.enterText(
      find.byKey(const Key('cart_delivery_address')), 'شارع ١٠ الجيزة');
  await t.pump();
}

Future<void> _tapSend(WidgetTester t) async {
  await t.tap(find.text('اطلب توصيل'));
  await _settle(t);
}

void main() {
  testWidgets('صيدليتين في سلة واحدة: مفتاحين مختلفين وطلبين', (t) async {
    final cart = CartModel();
    cart.setPharmacyQty(
        providerId: 11, providerName: 'صيدلية النور', offerId: 101,
        name: 'بنادول', price: 20, qty: 1);
    cart.setPharmacyQty(
        providerId: 22, providerName: 'صيدلية الشفا', offerId: 201,
        name: 'فيتامين سي', price: 30, qty: 2);
    final fake = _FakeApi();
    await _open(t, cart, fake);
    await _tapSend(t);

    expect(fake.calls.length, 2, reason: 'نداء لكل صيدلية');
    expect(fake.requestKeys.toSet().length, 2,
        reason: 'مفتاح مختلف لكل صيدلية');
    expect(fake.requestKeys[0].startsWith('ph-11-'), isTrue,
        reason: 'المفتاح مبني على رقم الصيدلية');
    expect(fake.requestKeys[1].startsWith('ph-22-'), isTrue);
    expect(fake.orders.length, 2, reason: 'طلبين فعلًا على السيرفر');
    expect(cart.pharmacyLines, isEmpty, reason: 'السلة اتفضّت بعد النجاح');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('إعادة المحاولة: الصيدلية اللي فشلت بتعيد بمفتاحها هي', (t) async {
    final cart = CartModel();
    cart.setPharmacyQty(
        providerId: 11, providerName: 'صيدلية النور', offerId: 101,
        name: 'بنادول', price: 20, qty: 1);
    cart.setPharmacyQty(
        providerId: 22, providerName: 'صيدلية الشفا', offerId: 201,
        name: 'فيتامين سي', price: 30, qty: 2);
    final fake = _FakeApi()..failProviderOnce = 22;
    await _open(t, cart, fake);
    await _tapSend(t);

    expect(fake.orders.length, 1, reason: 'الصيدلية الأولى اتبعتت');
    expect(cart.pharmacyLines.length, 1, reason: 'سطور اللي فشلت بس');
    expect(cart.pharmacyLines.single.providerId, 22);
    final firstB = fake.requestKeys.last;

    await _tapSend(t);
    expect(fake.requestKeys.last, firstB,
        reason: 'نفس الصيدلية ونفس المحتوى = نفس المفتاح (مفيش طلب مكرر)');
    expect(fake.orders.length, 2, reason: 'طلب الصيدلية التانية اتعمل فعلًا');
    expect(cart.pharmacyLines, isEmpty);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('409: رسالة واضحة والسطور بتفضل في السلة', (t) async {
    final cart = CartModel();
    cart.setPharmacyQty(
        providerId: 11, providerName: 'صيدلية النور', offerId: 101,
        name: 'بنادول', price: 20, qty: 1);
    final fake = _FakeApi()..conflictOnce = true;
    await _open(t, cart, fake);
    await _tapSend(t);

    expect(fake.orders, isEmpty, reason: 'ما اتعملش طلب');
    expect(cart.pharmacyLines.length, 1, reason: 'السطور لسه في السلة');
    expect(find.textContaining('مفتاح الطلب ده مستخدم لطلب تاني'),
        findsOneWidget,
        reason: 'رسالة السيرفر بتوصل للمستخدم');

    // العقد الجديد: الـ409 مابيمسحش المفتاح لوحده. الدايالوج فاتح، والمفتاح
    // مابيتجدد غير بضغطة «ابعت طلب جديد بدل ده» الصريحة.
    final blocked = fake.requestKeys.single;
    expect(find.text('ابعت طلب جديد بدل ده'), findsOneWidget);
    await t.tap(find.text('ابعت طلب جديد بدل ده'));
    await _settle(t);
    await _tapSend(t);
    expect(fake.orders.length, 1,
        reason: 'بعد الضغطة الصريحة المفتاح بيتجدد فإعادة المحاولة بتنجح');
    expect(fake.requestKeys.last, isNot(blocked),
        reason: 'المفتاح الجديد مختلف عن المرفوض');
    expect(cart.pharmacyLines, isEmpty);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('رد ضايع + تعديل الكمية: نفس المفتاح ومفيش طلب تاني', (t) async {
    final cart = CartModel();
    cart.setPharmacyQty(
        providerId: 11, providerName: 'صيدلية النور', offerId: 101,
        name: 'بنادول', price: 20, qty: 1);
    final fake = _FakeApi()..loseResponseOnce = true;
    await _open(t, cart, fake);
    await _tapSend(t);

    // السيرفر سجّل الطلب والرد ضاع: السطور لسه في السلة والمفتاح لسه متسجل
    expect(fake.orders.length, 1, reason: 'الطلب اتعمل على السيرفر');
    expect(cart.pharmacyLines.length, 1, reason: 'التطبيق فاكره فشل');
    final first = fake.requestKeys.single;

    // المستخدم زوّد الكمية قبل ما يعيد المحاولة
    cart.setPharmacyQty(
        providerId: 11, providerName: 'صيدلية النور', offerId: 101,
        name: 'بنادول', price: 20, qty: 3);
    await t.pump();
    await _tapSend(t);

    expect(fake.requestKeys.length, 2);
    expect(fake.requestKeys[1], first,
        reason: 'تغيير المحتوى مش بيلفّ المفتاح: نفس المفتاح لحد ما النتيجة تبان');
    expect(fake.orders.length, 1,
        reason: 'مفيش طلب تاني اتخلق — السيرفر رد «مكرر» على نفس المفتاح');
    expect(cart.pharmacyLines, isEmpty, reason: 'اتعامل كطلب موجود');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
