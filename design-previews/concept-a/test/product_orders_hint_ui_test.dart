// طلبات الصيدلية عند العميل: الطلب المقبول بيتحول لطلب توصيل وبيختفي من
// القائمة دي — لازم يبقى فيه لينك واضح لـ«طلباتي» عشان الطلب مايضيعش.
//   flutter test test/product_orders_hint_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakeProductApi extends api.LaqinoApi {
  FakeProductApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<List> myProductOrders() async => [
        {'id': 12, 'status': 'new', 'pharmacy': 'صيدلية النور', 'items_total': 240, 'items': []}
      ];
  @override
  Future<List> deliveryOrders() async => [];
}

Future<void> loadFont() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

void main() {
  testWidgets('طلب جديد + لينك «طلباتي» اللي بيفتح طلبات التوصيل', (t) async {
    await loadFont();
    live.client = FakeProductApi();
    live.active = true;
    t.view.physicalSize = const Size(430, 1600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(textDirection: TextDirection.rtl, child: MyProductOrdersPage()),
    ));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 60));
    }

    expect(find.byKey(const Key('product_orders_track_hint')), findsOneWidget);
    expect(find.textContaining('طلب #12'), findsOneWidget);
    await t.tap(find.byKey(const Key('product_orders_track_btn')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(MyDeliveryOrdersPage), findsOneWidget);
  });
}
