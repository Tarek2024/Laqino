// Connected check for «اسأل عن دواء»: the search must hit /api/medical/search.
//   API_URL=http://127.0.0.1:8099 flutter test test/drug_search_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/drug_search.dart';

Future<dynamic> raw(String url, String m, String p, {String? token, Map? body}) async {
  final c = HttpClient();
  final req = await c.openUrl(m, Uri.parse('$url/api$p'));
  req.headers.set('Content-Type', 'application/json');
  if (token != null) req.headers.set('Authorization', 'Bearer $token');
  if (body != null) {
    final b = utf8.encode(jsonEncode(body));
    req.contentLength = b.length;
    req.add(b);
  }
  final res = await req.close();
  final txt = await res.transform(utf8.decoder).join();
  c.close();
  if (res.statusCode >= 400) throw StateError('$m $p -> ${res.statusCode}: $txt');
  return txt.trim().isEmpty ? null : jsonDecode(txt);
}

void main() {
  final url = Platform.environment['API_URL'];
  final skip = url == null;
  testWidgets('بحث الدواء بيكلم السيرفر ويعرض النتيجة والحالة الفاضية', (t) async {
    if (skip) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    await t.runAsync(() async {
      final ph = api.LaqinoApi(base: url);
      final pt = (await ph.login('01199200011', 'password1'))['token'] as String;
      await raw(url, 'POST', '/provider/stock',
          token: pt, body: {'medicine_name': 'بانادول اختبار', 'available': true, 'price': 42});
      final cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      live.currentRegion = const Region(3, "الجيزة", level: 3);
      live.userPhone = '01199200001';
    });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(textDirection: TextDirection.rtl, child: DrugSearchPage())));
    await t.pump();
    await t.enterText(find.byType(TextField), 'بانادول');
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('بانادول اختبار'), findsWidgets, reason: 'نتيجة السيرفر لازم تظهر');
    expect(find.textContaining('تجريبي'), findsNothing, reason: 'مفيش علامة ديمو وهو متصل');
    await t.enterText(find.byType(TextField), 'دواءمش موجود');
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.textContaining('لا يوجد تأكيد حديث'), findsOneWidget);
    expect(find.text('ابعت استعلام للصيدليات المشاركة'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
