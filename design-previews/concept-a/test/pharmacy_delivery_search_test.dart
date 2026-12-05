// Group 9c: pharmacy delivery search by customer phone (main: /provider/delivery-search).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('لوحة الصيدلية: البحث برقم عميل في طلبات المندوب', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final ph = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url);
      await adm.login('01000000001', 'adminpass1');
      await adm.raw('POST', '/admin/provider-delivery', {'enabled': true, 'commission': 5});
      await ph.login('01199200011', 'password1');
      await ph.providerDeliveryRequest(
          dropoffText: 'شارع البحث 9', customerPhone: '01155550001', requestKey: 'srch-${DateTime.now().microsecondsSinceEpoch}');
    });
    live.client = ph;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: const PharmacyDashboardScreen())));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle();
    await t.enterText(find.byKey(const Key('pd_search_q'), skipOffstage: false), '01155550001');
    await t.tap(find.byKey(const Key('pd_search_phone'), skipOffstage: false));
    await settle();
    final sm = find.byKey(const Key('pd_search_summary'), skipOffstage: false);
    expect(sm, findsOneWidget);
    expect((t.widget(sm) as Text).data, contains('الإجمالي 1'));
    expect(find.textContaining('شارع البحث 9', skipOffstage: false), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
