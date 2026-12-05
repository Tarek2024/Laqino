// Group 10b: live pharmacy products browse (search + categories) on the real server.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/medical_products_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('منتجات الصيدليات: عرض + بحث', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    late Map all;
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01199200001', 'password1');
      all = await c.medicalProducts();
    });
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: const MedicalProductsPage())));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    expect(find.byKey(const Key('prod_error')), findsNothing);
    final items = (all['items'] as List).whereType<Map>().toList();
    if (items.isNotEmpty) {
      expect(find.byKey(Key('prod_${items.first['id']}')), findsOneWidget);
      expect(find.byKey(const Key('prod_count')), findsOneWidget);
      // بحث بالعنوان
      await t.enterText(find.byKey(const Key('prod_search')), '${items.first['title']}');
      await t.tap(find.byKey(const Key('prod_search_btn')));
      await settle();
      expect(find.byKey(Key('prod_${items.first['id']}')), findsOneWidget);
    }
    // بحث مفيش له نتيجة
    await t.enterText(find.byKey(const Key('prod_search')), 'zzzxxqq');
    await t.tap(find.byKey(const Key('prod_search_btn')));
    await settle();
    expect(find.byKey(const Key('prod_empty')), findsOneWidget);
    debugPrint('PRODUCTS_SEEN=${items.length}');
  });
}
