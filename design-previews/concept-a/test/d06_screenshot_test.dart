// لقطة من التشغيل الفعلي (D-06): لوحة المندوب في حالة arrived، كود التسليم
// مكتوب بأرقام عربية-هندية ٦٩٩٥٢٢ واتوحّد لـ 699522. بتتولد بـ --update-goldens.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true};
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};
  @override
  Future<List> courierAvailable() async => const [];
  @override
  Future<List> courierOrders() async => const [];
  @override
  Future<Map> courierWallet() async => {'balance': 0};
  @override
  Future<Map> courierStats() async => const {};
  @override
  Future<List> courierRatings() async => const [];
  @override
  Future<List> cartCourierAvailable() async => const [];
  @override
  Future<List> cartCourierMine() async => [
        {
          'id': 5,
          'status': 'arrived',
          'fare_status': 'approved',
          'fee': 30,
          'items_total': 100,
          'stops': [
            {
              'id': 1,
              'seq': 1,
              'shop_id': 3,
              'stop_type': 'shop',
              'shop_name': 'مطعم العمدة',
              'stop_status': 'picked'
            }
          ],
        }
      ];
  @override
  Future<Map> cartCourierHandover(int id, String code) async => {'ok': true};
}

void main() {
  testWidgets('لقطة: كود التسليم ٦٩٩٥٢٢ → 699522', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    live.client = FakeApi();
    live.active = true;
    live.canCourier = true;
    t.view.physicalSize = const Size(430, 1200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(
          textDirection: TextDirection.rtl, child: CourierDashboardScreen()),
    ));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    await t.tap(find.textContaining('طلبي الحالي').first);
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    final field = find.byKey(const Key('cart_code_5'));
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pump(const Duration(milliseconds: 50));
    await t.enterText(field, '٦٩٩٥٢٢');
    await t.pump(const Duration(milliseconds: 80));
    final ed = t.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)));
    expect(ed.controller.text, '699522');
    await expectLater(find.byType(MaterialApp),
        matchesGoldenFile('goldens/d06_arrived_code.png'));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
