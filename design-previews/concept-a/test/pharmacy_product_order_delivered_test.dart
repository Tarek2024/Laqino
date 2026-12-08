// طلب منتجات الصيدلية اللي اتسلّم: لازم يظهر عليه ختم «تم التسليم» (السيرفر
// بيرجّع delivered=true)، والطلب اللي لسه ما اتسلّمش من غير ختم.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_products_live.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<List> providerProducts() async => [];
  @override
  Future<List> providerProductOrders() async => [
        {'id': 1, 'status': 'ready', 'items_total': 50, 'items': [], 'delivered': true, 'completed_at': 1733400000},
        {'id': 2, 'status': 'ready', 'items_total': 70, 'items': [], 'delivered': false},
      ];
}

void main() {
  testWidgets('ختم «تم التسليم» على الطلب المسلّم بس', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    live.client = FakeApi();
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: SingleChildScrollView(child: PharmacyProductsTab())))));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.byKey(const Key('pp_delivered_1'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(const Key('pp_delivered_2'), skipOffstage: false), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
