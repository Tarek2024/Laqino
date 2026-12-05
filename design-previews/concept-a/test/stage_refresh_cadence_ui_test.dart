// تغيّر مرحلة الطلب من السيرفر لازم يبان على الشاشة لوحده في ثانية/اتنين
// من غير سحب لتحديث.
//   flutter test test/stage_refresh_cadence_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakeOrdersApi extends api.LaqinoApi {
  FakeOrdersApi() : super(base: 'http://127.0.0.1:9');
  int calls = 0;
  String status = 'new';

  @override
  Future<List> myProductOrders() async {
    calls++;
    return [
      {
        'id': 31,
        'status': status,
        'shop_name': 'صيدلية النور',
        'total': 120,
        'items': [
          {'name': 'بنادول', 'qty': 1, 'price': 120}
        ],
      }
    ];
  }
}

class FakeDeliveryApi extends api.LaqinoApi {
  FakeDeliveryApi() : super(base: 'http://127.0.0.1:9');
  int calls = 0;
  String status = 'assigned';

  @override
  Future<List> deliveryOrders() async {
    calls++;
    return [
      {'id': 501, 'status': status, 'region_name': 'الجيزة', 'fee': 30}
    ];
  }

  @override
  Future<List<api.CartOrder>> cartOrders() async => const [];
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

void main() {
  testWidgets('طلبات المنتجات: المرحلة بتتحدث لوحدها في أقل من ثانيتين',
      (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeOrdersApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const MyProductOrdersPage()));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.text('بانتظار رد الصيدلية'), findsOneWidget,
        reason: 'الحالة الأولى ظاهرة');

    final before = f.calls;
    // السيرفر قبل الطلب — من غير أي لمسة من المستخدم.
    f.status = 'accepted';
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 200));

    expect(f.calls, greaterThan(before),
        reason: 'فيه قراءة دورية كل ثانية');
    expect(find.text('الصيدلية قبلت'), findsOneWidget,
        reason: 'الحالة الجديدة ظهرت لوحدها في أقل من ثانيتين');
    expect(find.byKey(const Key('product_order_stage_lit')), findsOneWidget,
        reason: 'الكارت اللي مرحلته اتغيرت مبروز');

    // الإبراز مؤقت: بيروح لوحده بعد شوية
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('product_order_stage_lit')), findsNothing,
        reason: 'الإبراز مش دائم');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('طلباتي (دليفري): المرحلة بتتحدث لوحدها والكارت بيبرز',
      (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeDeliveryApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const MyDeliveryOrdersPage()));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    final before = f.calls;
    f.status = 'picked_up';
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 200));

    expect(f.calls, greaterThan(before), reason: 'قراءة كل ثانية');
    expect(find.byKey(const Key('orders_stage_lit')), findsOneWidget,
        reason: 'الطلب اللي مرحلته اتغيرت ابرز');

    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('orders_stage_lit')), findsNothing,
        reason: 'الإبراز مؤقت');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
