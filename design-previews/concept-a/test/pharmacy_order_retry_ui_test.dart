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
  /// true = السيرفر بيرد 409 تعارض: الطلب اللي قبله اتعمل فعلاً والرد ضاع.
  bool conflict409 = false;
  /// عدد الطلبات اللي اتعملت فعلاً على السيرفر.
  int created = 0;

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {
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
      // عقد السيرفر (cbf1c350): 409 + code + error + existing{id,status,items_total}.
      throw api.ApiError(
          409,
          'الطلب ده اتبعت خلاص — لو عايز طلب جديد اضغط «ابعت طلب جديد»',
          'conflict',
          {
            'code': 'conflict',
            'error': 'الطلب ده اتبعت خلاص',
            'existing': {'id': 77, 'status': 'new', 'items_total': 125},
          });
    }
    if (failures > 0) {
      failures--;
      throw Exception('network lost after the server accepted it');
    }
    created++;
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

  testWidgets('409: الطلب اللي قبله اتعمل — المفتاح ثابت ومفيش طلب تاني',
      (t) async {
    await fonts(t);
    final f = FakePharmacyApi()..conflict409 = true..failures = 0;
    live.client = f;
    live.active = true;
    CartModel.shared.clear();

    await t.pumpWidget(
        host(const LivePharmacyPage(pharmacyId: 3, name: 'صيدلية النور')));
    await settle(t);
    await t.tap(find.byKey(const Key('ph_qty_add_11')));
    await t.pump();

    Future<void> openCartAndSend() async {
      await t.tap(find.byKey(const Key('nav_cart')));
      await settle(t);
      await t.enterText(
          find.byKey(const Key('cart_delivery_address')), 'شارع الهرم 15، الجيزة');
      await t.pump();
      await t.tap(find.text('اطلب توصيل'));
      await settle(t);
    }

    Future<void> backToPharmacy() async {
      final cart = find.byType(LiveCartPage);
      if (cart.evaluate().isNotEmpty) {
        Navigator.of(t.element(cart)).pop();
        await settle(t);
      }
    }

    // محاولة 1: السيرفر بيقول الطلب اتعمل قبل كده.
    await openCartAndSend();
    expect(f.keys.length, 1);
    final k0 = f.keys.single;
    expect(k0.isNotEmpty, isTrue);
    expect(find.byKey(const Key('dup_order_dialog')), findsOneWidget,
        reason: 'الحقيقة بتتعرض في حوار مش توست');
    expect(find.textContaining('77'), findsOneWidget, reason: 'رقم الطلب');
    expect(find.textContaining('125'), findsOneWidget, reason: 'إجمالي الطلب');
    expect(find.text('الطلب ده اتبعت خلاص'), findsOneWidget);
    expect(CartModel.shared.pharmacyLines.length, 1,
        reason: 'السطور لسه في السلة والطلب اللي اتعمل مش بيتلمس');

    // العميل يقفل الحوار ويبعت تاني: نفس المفتاح => مفيش طلب تاني.
    await t.tap(find.text('تمام'));
    await settle(t);
    await backToPharmacy();
    await openCartAndSend();
    expect(f.keys.length, 2);
    expect(f.keys[1], k0,
        reason: '409 مش بيلفّ المفتاح: إعادة الإرسال مش طلب جديد');
    expect(f.created, 0, reason: 'مفيش طلب تاني اتعمل');

    // اختيار صريح: «ابعت طلب جديد بدل ده» => ساعتها بس المفتاح بيتغيّر.
    await t.tap(find.byKey(const Key('dup_order_new')));
    await settle(t);
    await backToPharmacy();
    f.conflict409 = false;
    await openCartAndSend();
    expect(f.keys.length, 3);
    expect(f.keys[2], isNot(k0), reason: 'المفتاح بيتغيّر بالاختيار الصريح بس');
    expect(f.created, 1, reason: 'طلب واحد جديد بعد ما العميل اختار');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
