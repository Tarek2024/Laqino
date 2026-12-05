// «طلباتي»: الفتح من إشعار بيودّي على الطلب نفسه — تحديث فوري، إعادة محاولة
// لو مش في أول رد، scroll للكارت، وإبراز مؤقت.
//   flutter test test/my_orders_focus_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/theme.dart';

class FakeOrdersApi extends api.LaqinoApi {
  FakeOrdersApi({this.appearsOnCall = 1, this.count = 8})
      : super(base: 'http://127.0.0.1:9');
  final int appearsOnCall;
  final int count;
  int calls = 0;

  @override
  Future<List> deliveryOrders() async {
    calls++;
    if (calls < appearsOnCall) return const [];
    return [
      for (var i = 1; i <= count; i++)
        {
          'id': i == count ? 77 : 200 + i,
          'status': 'in_transit',
          'fee': 30,
          'dropoff_text': 'شارع الهرم',
          'created_at': 1,
        }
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

Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 800);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('الطلب المستهدف في «طلباتي» بينزل عليه ويتبرز', (t) async {
    await boot(t);
    final f = FakeOrdersApi(appearsOnCall: 1, count: 8);
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyDeliveryOrdersPage(focusOrderId: 77)));
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    final card = find.byKey(const Key('orders_focus_card'));
    expect(card, findsOneWidget, reason: 'كارت الطلب المستهدف موجود');
    final rect = t.getRect(card);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800), reason: 'الكارت ظاهر على الشاشة');
    final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.pixels, greaterThan(0), reason: 'القايمة اتعملها scroll للطلب');

    final box = t.widget<Container>(card).decoration as BoxDecoration;
    expect(box.border?.top.color, AppColors.orange, reason: 'الكارت مبروز');

    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final after = t.widget<Container>(card).decoration as BoxDecoration;
    expect(after.border?.top.color, isNot(AppColors.orange),
        reason: 'الإبراز بيطفي بعد شوية');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الطلب مش في أول رد: بيعيد القراءة لحد ما يظهر', (t) async {
    await boot(t);
    final f = FakeOrdersApi(appearsOnCall: 2, count: 1);
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyDeliveryOrdersPage(focusOrderId: 77)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('orders_focus_card')), findsNothing);

    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(f.calls, greaterThanOrEqualTo(2), reason: 'اتعملت إعادة قراءة');
    expect(find.byKey(const Key('orders_focus_card')), findsOneWidget,
        reason: 'الطلب ظهر بعد المحاولة التانية');

    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
