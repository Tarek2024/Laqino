// المندوب بيقبل طلب من «متاح»: الشاشة لازم تنتقل لـ«طلبي الحالي» وتبرزه فورًا
// بدل ما تفضل واقفة على «متاح» كأن الطلب اختفى.
//   flutter test test/courier_auto_switch_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakeCourierApi extends api.LaqinoApi {
  FakeCourierApi() : super(base: 'http://127.0.0.1:9');
  bool accepted = false;
  int acceptedId = 0;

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
          {'id': 77, 'status': 'assigned', 'region_name': 'الجيزة', 'fee': 25}
        ]
      : const [];

  @override
  Future<Map> courierAcceptOrder(int id, {bool counter = false}) async {
    acceptedId = id;
    accepted = true;
    return {'ok': true};
  }

  @override
  Future<Map> courierWallet() async => {'balance': 0};
  @override
  Future<Map> courierStats() async => const {};
  @override
  Future<List> courierRatings() async => const [];
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> settle(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('قبول الطلب بينقل التاب لـ«طلبي الحالي» ويبرز الطلب',
      (t) async {
    await boot(t);
    final f = FakeCourierApi();
    live.client = f;
    live.active = true;
    live.canCourier = true;

    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 10);

    // الطلب ظاهر في «متاح» — الشاشة مفتوحة على التاب الأول.
    expect(find.text('قبول'), findsOneWidget);
    expect(find.byKey(const Key('courier_current_focus')), findsNothing);

    await t.tap(find.text('قبول'));
    await settle(t, 14);

    expect(f.acceptedId, 77, reason: 'القبول اتبعت للسيرفر');
    expect(find.byKey(const Key('courier_current_focus')), findsOneWidget,
        reason: 'الشاشة انتقلت لتاب «طلبي الحالي» والطلب مبروز فيه');
    expect(find.text('قبول'), findsNothing,
        reason: 'الطلب خرج من «متاح» بعد القبول');

    // الإبراز مؤقت
    await settle(t, 50);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
