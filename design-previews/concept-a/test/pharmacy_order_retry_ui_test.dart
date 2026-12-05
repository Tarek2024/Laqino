// طلب الصيدلية: مفتاح لكل صيدلية على حدة، بيفضل ثابت طول ما محاولتها ما اتحلّتش.
// إعادة المحاولة بعد رد ضايع بتبعت نفس الـrequest_key حتى لو المستخدم غيّر
// الكمية (مش طلب وأجرة تانية). وبيتجدد بعد نجاح مؤكد أو بعد 409 بس.
//   flutter test test/pharmacy_order_retry_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  final keys = <String>[];
  int failures = 2; // أول محاولتين الرد ضاع (السيرفر سجّل الطلب)
  /// true = السيرفر بيرد 409 حقيقي (تعارض): الطلب ما اتعملش والمفتاح بيتشال.
  bool conflict409 = false;

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0}) async => {
        'id': id,
        'name': 'صيدلية النور',
        'items': [
          {'id': 11, 'name': 'بنادول 500', 'price': 25},
        ],
      };

  @override
  Future<api.Cart> cart() async => throw api.ApiError(404, 'no cart');

  @override
  Future<void> clearCart() async {}

  @override
  Future<void> addToCart(int shopId, int itemId,
      {int qty = 1, List<int> optionIds = const [], int? regionId}) async {}

  /// السلة الموحّدة مقفولة (404) => التطبيق بيرجع لمسار الصيدلية المباشر،
  /// وهو المسار اللي بيمسك مفتاح لكل صيدلية. التست ده بيحمي المفاتيح.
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
    keys.add(requestKey ?? '');
    if (conflict409) {
      // جسم زي السيرفر: كود ثابت + رسالة عربية + تفاصيل.
      throw api.ApiError(409, 'نفس الطلب اتبعت قبل كده', 'conflict',
          {'error': 'conflict', 'detail': 'duplicate request_key'});
    }
    if (failures > 0) {
      failures--;
      throw Exception('network lost after the server accepted it');
    }
    return {'id': 77};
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

/// محاولة طلب كاملة: زوّد الكمية (لو [add])، افتح شيت الطلب، اكتب العنوان، ابعت.
Future<void> attempt(WidgetTester t, {bool add = true}) async {
  // كارت المنتج في الشبكة الجديدة: زر «+» بمفتاح ph_qty_add_<id>.
  if (add) {
    await t.tap(find.byKey(const Key('ph_qty_add_11')));
    await t.pump();
  }
  await t.tap(find.byKey(const Key('nav_cart')));
  await settle(t);
  await t.enterText(
      find.byKey(const Key('cart_delivery_address')), 'شارع الهرم 15، الجيزة');
  await t.pump();
  await t.tap(find.text('اطلب توصيل'));
  await settle(t);
  // رجوع لصفحة الصيدلية للمحاولة اللي بعدها.
  final cartPage = find.byType(LiveCartPage);
  if (cartPage.evaluate().isNotEmpty) {
    Navigator.of(t.element(cartPage)).pop();
    await settle(t);
  }
}

void main() {
  testWidgets('إعادة المحاولة بعد رد ضايع بتبعت نفس المفتاح، والنجاح بيغيّره',
      (t) async {
    await fonts(t);
    final f = FakePharmacyApi();
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const LivePharmacyPage(pharmacyId: 3, name: 'صيدلية النور')));
    await settle(t);

    await attempt(t); // المحاولة 1: الرد ضاع
    expect(f.keys.length, 1);
    await attempt(t); // المحاولة 2: الكمية اتغيرت، الرد ضاع برضه
    expect(f.keys.length, 2);
    expect(f.keys[1], f.keys[0],
        reason: 'تغيير الكمية مش بيلفّ المفتاح — وإلا السيرفر بيعمل طلب تاني وأجرة تانية');

    await attempt(t); // المحاولة 3: نجحت
    expect(f.keys.length, 3);
    expect(f.keys[2], f.keys[0], reason: 'نفس المحاولة: نفس المفتاح');
    expect(f.keys[2].isNotEmpty, isTrue);

    await attempt(t); // محاولة جديدة بعد النجاح
    expect(f.keys.length, 4);
    expect(f.keys[3], isNot(f.keys[2]),
        reason: 'بعد النجاح: مفتاح جديد لطلب جديد');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('409 من السيرفر: المفتاح بيتغيّر والسطور بتفضل في السلة',
      (t) async {
    await fonts(t);
    final f = FakePharmacyApi()..conflict409 = true;
    live.client = f;
    live.active = true;
    CartModel.shared.clear();

    await t.pumpWidget(
        host(const LivePharmacyPage(pharmacyId: 3, name: 'صيدلية النور')));
    await settle(t);

    await attempt(t); // المحاولة 1: السيرفر رد 409
    expect(f.keys.length, 1);
    final firstKey = f.keys.single;
    expect(firstKey.isNotEmpty, isTrue, reason: 'مفتاح حقيقي مش فاضي');
    expect(CartModel.shared.pharmacyLines.length, 1,
        reason: '409 معناه الطلب ما اتعملش: السطور بتفضل في السلة');
    expect(find.textContaining('ما اتبعتش'), findsOneWidget,
        reason: 'رسالة واضحة للمستخدم');

    await attempt(t, add: false); // المحاولة 2: 409 تاني
    expect(f.keys.length, 2);
    expect(f.keys[1], isNot(firstKey),
        reason: '409 بيشيل المفتاح، فالمحاولة الجاية بمفتاح جديد');
    expect(CartModel.shared.pharmacyLines.length, 1,
        reason: 'ومازالت السطور في السلة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
