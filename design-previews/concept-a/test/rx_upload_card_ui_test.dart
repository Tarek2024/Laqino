// البانر الكبير «ارفع روشتتك» في أول صفحة الصحة بيفتح شاشة رفع الروشتة (نفس الزرار الصغير).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/rx_customer.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('كارت ارفع روشتتك الكبير بيفتح RxUploadScreen', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01199200001', 'password1');
    });
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: MedTopSections(cart: CartModel()))))));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(RxUploadScreen), findsNothing);
    await t.tap(find.byKey(const Key('rx_upload_card')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(RxUploadScreen), findsOneWidget);
    expect(find.textContaining('مش متوصل'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
