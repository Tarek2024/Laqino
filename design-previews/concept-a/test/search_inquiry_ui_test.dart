// «دوّر على دواك»: لو مفيش نتيجة يظهر زرار الاستفسار، وبيبعت استفسار حقيقي ويفتح صفحة الاستفسارات.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/search_live.dart';
import 'package:concept_a/screens/inquiries_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('بحث بدون نتيجة -> استفسار للصيدليات', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    final name = 'دواءاختبارغيرموجود${DateTime.now().millisecondsSinceEpoch % 100000}';
    var before = 0;
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01199200001', 'password1');
      before = (await c.myMedicineInquiries()).length;
    });
    live.client = c;
    live.active = true;
    live.currentRegion = const Region(3, "الجيزة", level: 3);
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: SearchLivePage())));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing);
    expect(find.byKey(const Key('search_my_inquiries')), findsOneWidget);
    await t.enterText(find.byKey(const Key('global_search')), name);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await settle();
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
    await t.tap(find.byKey(const Key('search_send_inquiry')));
    await settle();
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(MedicineInquiriesPage), findsOneWidget);
    expect(find.textContaining(name), findsWidgets);
    late List after;
    await t.runAsync(() async { after = await c.myMedicineInquiries(); });
    expect(after.length, before + 1);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
  });
}
