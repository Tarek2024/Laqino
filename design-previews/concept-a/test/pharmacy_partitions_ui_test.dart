// كل صيدلية معتمدة ليها قسم باسمها، وجواه شريط تصنيفات.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('صفحة الصيدلية: منتجاتها + تصنيفات', (t) async {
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
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: LivePharmacyPage(pharmacyId: 246, name: 'صيدلية a'))));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('صيدلية a'), findsWidgets);
    expect(find.byKey(const Key('ph_cat_all')), findsOneWidget);
    expect(find.text('منتج اختبار تصنيف'), findsOneWidget);
    final before = find.byType(Card).evaluate().length;
    await t.tap(find.byKey(const Key('ph_cat_مستحضرات تجميل')));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('منتج اختبار تصنيف'), findsNothing);
    debugPrint('cards before=$before');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
