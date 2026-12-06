// تبويب «توصيلات» في لوحة الصيدلية لازم يعرض محطات السلة (GET /cart/provider/stops).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakeStopsApi extends api.LaqinoApi {
  FakeStopsApi() : super(base: 'http://127.0.0.1:9');
  int stopsCalls = 0;
  @override
  Future<List> cartProviderStops() async {
    stopsCalls++;
    return [
      {'stop_id': 7, 'status': 'new', 'items': [], 'cart_order_id': 3}
    ];
  }
  @override
  Future<List> providerInquiries() async => [];
  @override
  Future<List> providerPrescriptions() async => [];
  @override
  Future<List> providerDeliveries() async => [];
  @override
  Future<List> providerStockList() async => [];
  @override
  Future<Map> providerDeliveryRequests() async => {
        'enabled': true,
        'items': [
          {'id': 11, 'status': 'searching', 'dropoff_text': 'شارع أ'},
          {'id': 12, 'status': 'picked_up', 'dropoff_text': 'شارع ب'},
        ]
      };
}

void main() {
  testWidgets('تبويب توصيلات الصيدلية بيعرض محطات السلة', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeStopsApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(textDirection: TextDirection.rtl, child: PharmacyDashboardScreen())));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle();
    expect(f.stopsCalls, greaterThan(0));
    expect(find.text('طلبات السلة', skipOffstage: false), findsOneWidget);
    expect(find.text('قبول المحطة', skipOffstage: false), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
