// دكاترة ومعامل كشريط أفقي بنفس شكل صيدليات قريبة، و«كل ...» بيفتح القايمة الكاملة.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/directory_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('شريط الدكاترة والمعامل', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    late List docs, labs;
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01199200001', 'password1');
      docs = await c.doctors();
      labs = await c.labs();
    });
    print('doctors=${docs.length} labs=${labs.length}');
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 3200);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: MedTopSections(cart: CartModel()))))));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('كل الدكاترة'), findsOneWidget);
    expect(find.text('كل المعامل'), findsOneWidget);
    if (docs.isNotEmpty) expect(find.byKey(const Key('doctors_strip')), findsOneWidget);
    if (labs.isNotEmpty) expect(find.byKey(const Key('labs_strip')), findsOneWidget);
    await t.tap(find.text('كل الدكاترة'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(DirectoryLivePage), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 25));
  });
}
