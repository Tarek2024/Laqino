// مندوب تاني سبقني على الطلب: السيرفر بيرجّع 409 «لم يعد متاحًا». الرسالة الحقيقية
// لازم تظهر (مش «بيتنفذ على السيرفر») والقايمة تتحدث وتشيل الطلب.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakeCourierApi extends api.LaqinoApi {
  FakeCourierApi({this.errorCode}) : super(base: 'http://127.0.0.1:9');
  /// كود السيرفر على الـ409. null = السيرفر مش بيبعت كود مميّز (الحالة الحقيقية).
  final String? errorCode;
  bool accepted = false;
  int availCalls = 0;
  int acceptedId = 0;

  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true};
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};

  @override
  Future<List> courierAvailable() async {
    availCalls++;
    return accepted
      ? const []
      : [
          {'id': 77, 'region_name': 'الجيزة', 'offer_fee': 25, 'expires_in': 300}
        ];
  }

  @override
  Future<List> courierOrders() async => accepted
      ? [
          {'id': 77, 'status': 'assigned', 'region_name': 'الجيزة', 'fee': 25}
        ]
      : const [];

  @override
  Future<Map> courierAcceptOrder(int id, {bool counter = false}) async {
    acceptedId = id;
    accepted = true; // مندوب تاني خد الطلب
    throw api.ApiError(409, 'الطلب لم يعد متاحًا', errorCode);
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
  testWidgets('409 لم يعد متاحًا: رسالة حقيقية وتحديث القايمة', (t) async {
    await boot(t);
    final f = FakeCourierApi();
    live.client = f;
    live.active = true;
    live.canCourier = true;
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 10);
    expect(find.text('قبول'), findsOneWidget);
    final before = f.availCalls;
    await t.tap(find.text('قبول'));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.textContaining('لم يعد متاحًا'), findsWidgets);
    expect(find.textContaining('بيتنفذ'), findsNothing);
    expect(f.availCalls, greaterThan(before));
    expect(find.text('قبول'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });

  testWidgets('409 بكود IDEMPOTENCY_BUSY: رسالة الانتظار ومن غير تحديث القايمة', (t) async {
    await boot(t);
    final f = FakeCourierApi(errorCode: 'IDEMPOTENCY_BUSY');
    live.client = f;
    live.active = true;
    live.canCourier = true;
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 10);
    expect(find.text('قبول'), findsOneWidget);
    final before = f.availCalls;
    await t.tap(find.text('قبول'));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.textContaining('بيتنفذ'), findsWidgets,
        reason: 'كود السيرفر هو اللي بيحدد رسالة الانتظار، مش النص');
    expect(f.availCalls, before, reason: 'مفيش تحديث قوايم في حالة «بيتنفذ»');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
