// Connected check for group 3: admin-managed home campaigns and sections.
//   API_URL=http://127.0.0.1:8099 flutter test test/home_campaigns_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/screens/home.dart';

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
  testWidgets('حملات الرئيسية تظهر لما الإدارة تضبطها، وأقسامها بتمشي على إعداد الإدارة', (t) async {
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
    int cid = 0;
    late api.LaqinoApi cust;
    await t.runAsync(() async {
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      final at = adm['token'] as String;
      // نضّف أي حملات قديمة من تشغيل سابق عشان الاختبار يبقى حتمي
      for (final old in (await raw(url, 'GET', '/admin/home-campaigns', token: at) as List)) {
        await raw(url, 'POST', '/admin/home-campaigns/${(old as Map)['id']}/delete', token: at);
      }
      final r = await raw(url, 'POST', '/admin/home-campaigns', token: at, body: {
        'title': 'عرض اختبار الرئيسية',
        'description': 'خصم على المطاعم',
        'destination_type': 'market',
        'sort_order': 1,
        'is_active': true,
      }) as Map;
      cid = r['id'] as int;
      await raw(url, 'POST', '/home-sections', token: at, body: {
        'sections': [
          {'key': 'dlv', 'name': 'التوصيل السريع', 'description': 'وصّل أي حاجة', 'visible': true, 'order': 1},
          {'key': 'med', 'name': 'صحة', 'description': 'روشتتك وصيدلياتك', 'visible': true, 'order': 2},
          {'key': 'souq', 'name': 'السوق', 'description': 'متاجر', 'visible': false, 'order': 3},
          {'key': 'svc', 'name': 'المطاعم', 'description': 'منيو قريب', 'visible': true, 'order': 4},
        ],
      });
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      await live.loadShops();
    });
    final camps = await t.runAsync(() => cust.homeCampaigns()) ?? [];
    expect(camps.length, greaterThanOrEqualTo(1));
    expect((camps.first as Map)['title'], 'عرض اختبار الرئيسية');
    final secs = await t.runAsync(() => cust.homeSections()) ?? [];
    expect(secs.length, 4);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {})))));
    for (var i = 0; i < 14; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    // الحملة ظاهرة
    expect(find.text('عروض'), findsOneWidget);
    expect(find.text('عرض اختبار الرئيسية'), findsOneWidget);
    // ننزل لحد مدخلات الوصول السريع (الليست بيبني الظاهر بس)
    await t.drag(find.byType(ListView).first, const Offset(0, -420));
    await t.pump(const Duration(milliseconds: 100));
    await t.drag(find.byType(ListView).first, const Offset(0, -300));
    await t.pump(const Duration(milliseconds: 100));
    // الأقسام: اسم الإدارة ظاهر، والمخفي مش موجود
    // الوصول السريع بقى دواير بأسماء ثابتة: إخفاء الإدارة للسوق بيخفي دايرة السوق، والباقي ظاهر
    expect(find.byKey(const Key('qa_dlv')), findsOneWidget);
    expect(find.text('اطلب دليفري'), findsOneWidget);
    expect(find.byKey(const Key('qa_market')), findsNothing, reason: 'قسم السوق مخفي في إعداد الإدارة');
    await t.runAsync(() async {
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      await raw(url, 'POST', '/admin/home-campaigns/$cid/delete', token: adm['token'] as String);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
