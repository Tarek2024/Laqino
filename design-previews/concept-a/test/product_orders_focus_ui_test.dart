// «طلباتي من الصيدليات»: الفتح من إشعار بيودّي على الطلب نفسه — إعادة قراءة
// سريعة لو مش في أول رد، scroll للكارت، وإبراز مؤقت.
//   flutter test test/product_orders_focus_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/theme.dart';

class FakeProductOrdersApi extends api.LaqinoApi {
  FakeProductOrdersApi({this.appearsOnCall = 1, this.count = 8})
      : super(base: 'http://127.0.0.1:9');
  final int appearsOnCall;
  final int count;
  int calls = 0;

  @override
  Future<List> myProductOrders() async {
    calls++;
    if (calls < appearsOnCall) return const [];
    return [
      for (var i = 1; i <= count; i++)
        {
          'id': i == count ? 88 : 300 + i,
          'status': 'new',
          'pharmacy': 'صيدلية النور',
          'items_total': 40,
        }
    ];
  }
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
  testWidgets('طلب المنتجات المستهدف بينزل عليه ويتبرز', (t) async {
    await boot(t);
    final f = FakeProductOrdersApi(appearsOnCall: 1, count: 8);
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyProductOrdersPage(focusOrderId: 88)));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    final card = find.byKey(const Key('product_order_focus_card'));
    expect(card, findsOneWidget);
    final rect = t.getRect(card);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800), reason: 'الكارت ظاهر على الشاشة');
    final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.pixels, greaterThan(0), reason: 'القايمة اتعملها scroll');
    final box = t.widget<Container>(card).decoration as BoxDecoration;
    expect(box.border?.top.color, AppColors.orange, reason: 'الكارت مبروز');

    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الطلب مش في أول رد: بيعيد القراءة لحد ما يظهر', (t) async {
    await boot(t);
    final f = FakeProductOrdersApi(appearsOnCall: 3, count: 1);
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyProductOrdersPage(focusOrderId: 88)));
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(f.calls, greaterThanOrEqualTo(3), reason: 'اتعملت إعادة قراءة فعلية');
    expect(find.byKey(const Key('product_order_focus_card')), findsOneWidget);
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
