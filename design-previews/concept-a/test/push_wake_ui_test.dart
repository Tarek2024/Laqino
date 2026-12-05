// بوش السيرفر لازم يوقّظ الشاشة حتى لو البيانات المخزّنة بتقول مفيش حاجة لايف.
// السيناريو اللي الحارس ده بيمنعه: كل الطلبات خلصت → المؤقت وقف → بوش وصل →
// الشاشة فضلت نايمة لأن القرار اتاخد من الحالة القديمة.
//   flutter test test/push_wake_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';

class FakeDoneApi extends api.LaqinoApi {
  FakeDoneApi() : super(base: 'http://127.0.0.1:9');
  int calls = 0;

  @override
  Future<List> deliveryOrders() async {
    calls++;
    // طلب واحد خلص (completed): مفيش حاجة لايف على الشاشة.
    return [
      {'id': 501, 'status': 'completed', 'fee': 30, 'dropoff_text': 'شارع الهرم', 'created_at': 1}
    ];
  }

  @override
  Future<List<api.CartOrder>> cartOrders() async => const [];
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

void main() {
  testWidgets('المؤقت وقف والطلبات كلها خلصت: البوش بيرجّع القراءة',
      (t) async {
    final f = FakeDoneApi();
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyDeliveryOrdersPage()));
    // القراءة الأولى + دورات المؤقت (2 ثانية) لحد ما يقف.
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(seconds: 2));
    }
    final stopped = f.calls;
    expect(stopped, greaterThanOrEqualTo(1));

    // المؤقت واقف: مفيش قراءات جديدة على طول.
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(seconds: 3));
    }
    expect(f.calls, stopped, reason: 'المؤقت وقف خلاص ومفيش لايف');

    // بوش وصل (طلبات اتغيّرت على السيرفر): لازم الشاشة تقرا تاني فورًا.
    bumpOrders();
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 50));
    expect(f.calls, greaterThan(stopped),
        reason: 'البوش وقّظ الشاشة رغم إن الحالة القديمة بتقول مفيش لايف');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
