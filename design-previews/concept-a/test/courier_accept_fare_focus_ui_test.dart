// بعد ما المندوب يقبل طلب، لازم يلاقي مكان تحديد السعر قدامه على طول:
// انتقال لتاب «طلبي الحالي» + تمرير لكارت الأجرة نفسه + تركيز على الحقل.
// نفس المسار للتوصيل (قبول عادي وقبول بأجرة مختلفة) وللسلة.
//   flutter test test/courier_accept_fare_focus_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  bool accepted = false;
  bool cartAccepted = false;
  double? fareSent;

  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true};
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};

  @override
  Future<List> courierAvailable() async => accepted
      ? const []
      : [
          {'id': 77, 'region_name': 'الجيزة', 'offer_fee': 25, 'expires_in': 300}
        ];

  @override
  Future<List> courierOrders() async => accepted
      ? [
          {
            'id': 77,
            'status': 'assigned',
            'region_name': 'الجيزة',
            'fare_status': 'none',
            'customer_name': 'عميل',
          }
        ]
      : const [];

  @override
  Future<Map> courierAcceptOrder(int id, {bool counter = false}) async {
    accepted = true;
    return {'ok': true};
  }

  @override
  Future<Map> courierProposeFare(int id, double fee) async {
    fareSent = fee;
    return {'ok': true};
  }

  @override
  Future<Map> courierWallet() async => {'balance': 0};
  @override
  Future<Map> courierStats() async => const {};
  @override
  Future<List> courierRatings() async => const [];

  // ---- طلبات السلة ----
  Map myCartOrder() => {
        'id': 5,
        'status': 'assigned',
        'fare_status': 'draft',
        'fee': 30,
        'items_total': 100,
        'stops': [
          {
            'id': 1,
            'seq': 1,
            'shop_id': 3,
            'shop_name': 'مطعم العمدة',
            'stop_status': 'accepted'
          }
        ],
      };

  @override
  Future<List> cartCourierAvailable() async => cartAccepted
      ? const []
      : [
          {
            'id': 5,
            'items_total': 100,
            'reference_fee': 30,
            'stops': [
              {
                'id': 1,
                'seq': 1,
                'shop_id': 3,
                'shop_name': 'مطعم العمدة',
                'stop_status': 'accepted'
              }
            ],
          }
        ];

  @override
  Future<List> cartCourierMine() async => cartAccepted ? [myCartOrder()] : const [];

  @override
  Future<Map> cartCourierAccept(int id) async {
    cartAccepted = true;
    return {'ok': true};
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

/// شاشة قصيرة عن قصد: من غير التمرير حقل الأجرة بيقع تحت الشاشة.
Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> settle(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// الحقل ظاهر جوه الشاشة (مش تحت في القايمة) وواخد تركيز.
void expectFareReady(WidgetTester t, Finder field, {required String reason}) {
  expect(field, findsOneWidget, reason: reason);
  final rect = t.getRect(field);
  expect(rect.top, greaterThanOrEqualTo(0), reason: 'الحقل فوق حدود الشاشة');
  expect(rect.bottom, lessThanOrEqualTo(800),
      reason: 'الحقل ظاهر على الشاشة، مش محتاج المندوب يدوّر عليه');
  expect(t.widget<TextField>(field).focusNode?.hasFocus, isTrue,
      reason: 'الحقل واخد تركيز عشان المندوب يكتب الأجرة على طول');
}

Future<FakeApi> setup(WidgetTester t) async {
  await boot(t);
  final f = FakeApi();
  live.client = f;
  live.active = true;
  live.canCourier = true;
  return f;
}

void main() {
  testWidgets('قبول عادي: انتقال لـ«طلبي الحالي» + وصول لكارت الأجرة + تركيز',
      (t) async {
    final f = await setup(t);
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 12);

    expect(find.text('قبول'), findsOneWidget, reason: 'الطلب ظاهر في «متاح»');
    // الشاشة قصيرة: زرار القبول تحت — بننزل له زي ما المندوب بيعمل.
    await t.ensureVisible(find.text('قبول'));
    await settle(t, 3);
    await t.tap(find.text('قبول'));
    await settle(t, 26);

    expect(f.accepted, isTrue, reason: 'القبول اتبعت للسيرفر');
    expect(find.byKey(const Key('courier_tab_current')), findsOneWidget,
        reason: 'الشاشة انتقلت لتاب «طلبي الحالي»');
    expectFareReady(t, find.byKey(const Key('courier_fare_input')),
        reason: 'كارت الأجرة ظاهر في «طلبي الحالي»');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('قبول بأجرة مختلفة: نفس الانتقال ونفس التركيز على حقل الأجرة',
      (t) async {
    final f = await setup(t);
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 12);

    await t.ensureVisible(find.text('قبول بأجرة مختلفة'));
    await settle(t, 3);
    await t.tap(find.text('قبول بأجرة مختلفة'));
    await settle(t, 6);
    await t.enterText(find.byKey(const Key('counter_fare')), '40');
    await t.tap(find.byKey(const Key('counter_fare_ok')));
    await settle(t, 26);

    expect(f.fareSent, 40, reason: 'الأجرة اتبعتت مع القبول');
    expect(find.byKey(const Key('courier_tab_current')), findsOneWidget,
        reason: 'الشاشة انتقلت لتاب «طلبي الحالي»');
    expectFareReady(t, find.byKey(const Key('courier_fare_input')),
        reason: 'كارت الأجرة ظاهر في «طلبي الحالي»');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('قبول طلب سلة: انتقال لـ«طلبي الحالي» + وصول لحقل أجرة السلة',
      (t) async {
    final f = await setup(t);
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 14);

    expect(find.text('قبول الطلب واقتراح أجرة'), findsOneWidget,
        reason: 'طلب السلة ظاهر في «متاح»');
    await t.ensureVisible(find.text('قبول الطلب واقتراح أجرة'));
    await settle(t, 3);
    await t.tap(find.text('قبول الطلب واقتراح أجرة'));
    await settle(t, 30);

    expect(f.cartAccepted, isTrue, reason: 'قبول السلة اتبعت للسيرفر');
    expect(find.byKey(const Key('courier_tab_current')), findsOneWidget,
        reason: 'الشاشة انتقلت لتاب «طلبي الحالي»');
    expectFareReady(t, find.byKey(const Key('cart_fare_5')),
        reason: 'حقل أجرة السلة ظاهر في «طلبي الحالي»');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('إشعار متأخر لطلب توصيل بقى معايا: اللوحة تفتح على كارت الأجرة',
      (t) async {
    final f = await setup(t);
    f.accepted = true; // الطلب بقى معايا قبل ما الإشعار يوصل
    await t.pumpWidget(
        host(const CourierDashboardScreen(initialTab: 0, focusOrderId: 77)));
    await settle(t, 26);

    expect(find.byKey(const Key('courier_tab_current')), findsOneWidget,
        reason: 'الطلب معايا فمكانه «طلبي الحالي»');
    expectFareReady(t, find.byKey(const Key('courier_fare_input')),
        reason: 'كارت الأجرة هو وجهة الإشعار المتأخر، مش أول البلوك');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('إشعار طلب سلة بقى معايا: اللوحة تفتح على حقل أجرة السلة',
      (t) async {
    final f = await setup(t);
    f.cartAccepted = true;
    await t.pumpWidget(host(
        const CourierDashboardScreen(initialTab: 1, focusCartOrderId: 5)));
    await settle(t, 26);

    expect(find.byKey(const Key('courier_tab_current')), findsOneWidget);
    expectFareReady(t, find.byKey(const Key('cart_fare_5')),
        reason: 'حقل أجرة السلة هو وجهة إشعار السلة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  // تسريب المؤقت: إبراز كارت السلة كان بـFuture.delayed(2.5s)، فلو المندوب قفل
  // الشاشة قبل ما يخلص، المؤقت يفضل شغّال بعد الـdispose. الاختبار ده بيقفل الشاشة
  // والمؤقت لسه شغّال (26×60ms = 1.56s < 2.5s) ويسيبه للمحرك: من غير إلغاء في
  // dispose، flutter_test بيفشل بـ«A Timer is still pending».
  testWidgets('مؤقت إبراز كارت السلة بيتلغي مع dispose (مفيش مؤقت معلّق)',
      (t) async {
    final f = await setup(t);
    f.cartAccepted = true;
    await t.pumpWidget(host(
        const CourierDashboardScreen(initialTab: 1, focusCartOrderId: 5)));
    await settle(t, 26); // المؤقت اشتغل ولسه ما خلصش
    expect(find.byKey(const Key('cart_fare_5')), findsOneWidget,
        reason: 'الكارت ظهر والمؤقت شغّال');
    // نقفل الشاشة قبل الـ2.5 ثانية — أي مؤقت مش ملغي هيفضل معلّق ويفشّل الاختبار.
    await t.pumpWidget(const SizedBox());
  });
}
