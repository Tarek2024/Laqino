// عيبان من تقرير المالك (7 ديسمبر 2026):
//  1) الفشل الصامت في «اطلب دليفري» لما مفيش مندوب مغطي المنطقة.
//  2) الخريطة بتفتح على مركز مصر بدل الحي المختار.
// الاختبار بيمشي على الشاشة الحقيقية بنقر فعلي وعلى رد السيرفر الحقيقي
// (201 + courier_coverage) ومفيش سيرفر شغال.
//   flutter test test/delivery_coverage_and_region_center_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/app_cause_log.dart';
import 'package:concept_a/screens/delivery.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Fake extends api.LaqinoApi {
  Fake(this.reply) : super(base: 'http://127.0.0.1:1');
  final Map reply;
  int created = 0;

  @override
  Future<Map> createDeliveryOrder({
    required int regionId,
    required String pickupText,
    required String dropoffText,
    String? idempotencyKey,
    String details = '',
    double? offerFee,
    double? dropoffLat,
    double? dropoffLng,
    String vehicleType = 'motorcycle',
    required String requestKey,
    bool confirmMismatch = false,
  }) async {
    created++;
    return reply;
  }
}

Widget wrap(Widget w) => MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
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

Future<void> fillAndSend(WidgetTester t) async {
  await t.enterText(find.byKey(const Key('delivery_pickup')), 'شارع الجمهورية 5');
  await t.enterText(find.byKey(const Key('delivery_address')), 'شارع سعد زغلول 12');
  await settle(t);
  final sendBtn = find.text('تأكيد الطلب');
  await t.ensureVisible(sendBtn);
  await settle(t);
  await t.tap(sendBtn);
  await settle(t);
  await t.tap(find.byKey(const Key('confirm_send')));
  await settle(t);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppCauseLog.reset();
    AppCauseLog.poster = (_) async => true;
    live.active = true;
    live.activeRegion = const Region(29, 'الدقي - تجربة',
        level: 2, lat: 30.0384, lng: 31.2116);
  });

  testWidgets('مفيش مندوب مغطي المنطقة: رسالة صريحة بدل السكوت', (t) async {
    await fonts(t);
    final fake = Fake({
      'id': 77,
      'status': 'searching',
      'delivery_code': '123456',
      'courier_coverage': {
        'code': 'NO_COURIER_COVERAGE',
        'region_id': 29,
        'region_name': 'الدقي - تجربة',
      },
    });
    live.client = fake;
    await t.pumpWidget(wrap(const DeliveryPage(forceCanvas: true)));
    await settle(t);
    await fillAndSend(t);

    expect(fake.created, 1, reason: 'الطلب اتبعت للسيرفر فعلًا');
    expect(find.byKey(const Key('courier_coverage_notice')), findsOneWidget,
        reason: 'العميل لازم يشوف سبب عدم وجود مندوب، مش شاشة ساكتة');
    expect(find.textContaining('مفيش مندوب'), findsWidgets);
    expect(find.textContaining('الدقي - تجربة'), findsWidgets,
        reason: 'الرسالة بتسمّي المنطقة');
    expect(find.textContaining('٥ دقايق'), findsWidgets,
        reason: 'نص قرار المالك: يتلغي بعد ٥ دقايق');
    expect(AppCauseLog.recent.map((c) => c.code), contains('NO_COURIER_COVERAGE'),
        reason: 'كل فشل بيتسجل في لوج الأسباب');
  });

  testWidgets('مندوب موجود: مفيش رسالة تغطية', (t) async {
    await fonts(t);
    final fake = Fake({'id': 78, 'status': 'searching', 'delivery_code': '654321'});
    live.client = fake;
    await t.pumpWidget(wrap(const DeliveryPage(forceCanvas: true)));
    await settle(t);
    await fillAndSend(t);

    expect(fake.created, 1);
    expect(find.byKey(const Key('courier_coverage_notice')), findsNothing);
  });

  testWidgets('الخريطة بتفتح على الحي المختار مش على مركز مصر', (t) async {
    await fonts(t);
    live.client = Fake({'id': 79});
    // نفس اللي بتعمله الشاشات: بتمرّر إحداثيات المنطقة من السيرفر.
    expect(live.regionCenterLat, 30.0384,
        reason: 'إحداثيات المنطقة المختارة موجودة في live');
    expect(live.regionCenterLng, 31.2116);
    await t.pumpWidget(wrap(DeliveryPage(
        forceCanvas: true,
        regionName: live.regionCenterName,
        regionSlug: live.regionCenterSlug,
        regionLat: live.regionCenterLat,
        regionLng: live.regionCenterLng)));
    await settle(t);

    final addr = t.widget<TextField>(find.byKey(const Key('delivery_address')));
    expect(addr.controller!.text, contains('30.04'),
        reason: 'خانة العنوان بتتحسب من الدبوس — لازم تكون الدقي مش 26.82');
    expect(addr.controller!.text, contains('31.21'));
    expect(addr.controller!.text, isNot(contains('26.82')));
  });
}
