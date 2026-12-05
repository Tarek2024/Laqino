import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery.dart';

/// مفتاح الطلب في شاشة الدليفري: نفس المفتاح على إعادة المحاولة، ومفتاح جديد
/// لأي طلب تاني من نفس الشاشة (الشاشة بتفضل في الستاك بعد فتح التتبع).
class KeyFake extends api.LaqinoApi {
  KeyFake() : super(base: 'http://127.0.0.1:1');
  final requestKeys = <String>[];
  final idemKeys = <String?>[];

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
    requestKeys.add(requestKey);
    idemKeys.add(idempotencyKey);
    return {'id': 900 + requestKeys.length};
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

Future<void> sendOnce(WidgetTester t) async {
  final sendBtn = find.text('تأكيد الطلب');
  await t.ensureVisible(sendBtn);
  await settle(t);
  await t.tap(sendBtn);
  await settle(t);
  await t.tap(find.byKey(const Key('confirm_send')));
  await settle(t);
}

void main() {
  testWidgets('طلبين من نفس الشاشة بمفتاحين مختلفين', (t) async {
    await fonts(t);
    final fake = KeyFake();
    live.client = fake;
    live.active = true;
    live.activeRegion = const Region(3, 'الرياض', level: 1);

    await t.pumpWidget(wrap(const DeliveryPage(forceCanvas: true)));
    await settle(t);
    await t.enterText(find.byKey(const Key('delivery_pickup')), 'شارع الجمهورية 5');
    await t.enterText(find.byKey(const Key('delivery_address')), 'شارع سعد زغلول 12');
    await settle(t);

    await sendOnce(t);
    expect(fake.requestKeys.length, 1);
    final first = fake.requestKeys.first;

    // الرجوع من صفحة التتبع: الشاشة لسه في الستاك
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await settle(t);
    await t.enterText(find.byKey(const Key('delivery_address')), 'شارع سعد زغلول 20');
    await settle(t);

    await sendOnce(t);
    expect(fake.requestKeys.length, 2);
    expect(fake.requestKeys[1], isNot(first),
        reason: 'طلب تاني = مفتاح جديد، وإلا السيرفر بيرجّع رد الطلب القديم');
    // والهيدر ماشي مع المفتاح نفسه في المحاولتين
    expect(fake.idemKeys[0], first);
    expect(fake.idemKeys[1], fake.requestKeys[1]);
  });
}
