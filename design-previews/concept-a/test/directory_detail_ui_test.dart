// Connected check for group 7: doctor/lab/service detail page with real data,
// photo url and service ratings.
//   API_URL=http://127.0.0.1:8099 flutter test test/directory_detail_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_detail_live.dart';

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
  testWidgets('تفاصيل طبيب منشور: البيانات الحقيقية + زر الاتصال', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    late api.LaqinoApi cust;
    late int docId;
    await t.runAsync(() async {
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      final at = adm['token'] as String;
      // تخصص + منطقة موجودين من seed الاختبارات
      var specs = await raw(url, 'GET', '/specialties?all=1', token: at) as List;
      if (specs.isEmpty) {
        try {
          await raw(url, 'POST', '/admin/specialties', token: at, body: {'name_ar': 'تخصص اختبار'});
        } catch (_) {} // موجود بالفعل من تشغيل سابق
        specs = await raw(url, 'GET', '/specialties?all=1', token: at) as List;
      }
      final sp = (specs.first as Map)['id'] as int;
      final made = await raw(url, 'POST', '/admin/doctors', token: at, body: {
        'name_ar': 'د. اختبار التوجيه',
        'specialty_id': sp,
        'region_id': 3,
        'clinic_name': 'عيادة الاختبار',
        'address': 'شارع الدكاترة 12',
        'schedule': '٥م — ٩م',
        'phone': '01000000999',
        'bio': 'نبذة اختبارية',
      }) as Map;
      docId = made['id'] as int;
      await raw(url, 'POST', '/admin/doctors/$docId/publish', token: at, body: {'published': true});
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
    });
    await t.runAsync(() async {
      final d = await cust.directoryDetail('doctors', docId);
      print('doctor detail: ${jsonEncode(d).substring(0, 120)}');
      expect('${d['name_ar']}', 'د. اختبار التوجيه');
      expect('${d['address']}', 'شارع الدكاترة 12');
      expect('${d['schedule']}', '٥م — ٩م');
      final list = await cust.doctors(regionId: 3);
      expect(list.whereType<Map>().any((x) => (x['id'] as num).toInt() == docId), isTrue);
    });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: DirectoryDetailPage(kind: 'doctors', id: docId, name: 'د. اختبار التوجيه'))));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('د. اختبار التوجيه'), findsWidgets);
    expect(find.textContaining('شارع الدكاترة 12'), findsWidgets);
    expect(find.textContaining('٥م — ٩م'), findsWidgets);
    expect(find.byKey(const Key('dir_contact_btn')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
