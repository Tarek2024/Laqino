// Connected check for group 5 (customer side of the pharmacy):
// pharmacy page with real offers, ordering from it, and my product orders.
//   API_URL=http://127.0.0.1:8099 flutter test test/pharmacy_live_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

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
  testWidgets('صفحة صيدلية حقيقية: منتجاتها تظهر والطلب منها يوصل كطلب منتجات', (t) async {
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
    const pid = 246; // صيدلية اختبار أ
    late api.LaqinoApi cust;
    await t.runAsync(() async {
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      final at = adm['token'] as String;
      // المنتجات لازم تكون مفعّلة من الإدارة
      await raw(url, 'POST', '/admin/features', token: at, body: {'products': true});
      final ph = await raw(url, 'POST', '/login', body: {'phone': '01199200011', 'password': 'password1'}) as Map;
      final pt = ph['token'] as String;
      await raw(url, 'POST', '/admin/products/seed-categories', token: at);
      final cats = await raw(url, 'GET', '/medical/product-categories?region_id=3', token: pt) as List;
      print('categories: ${cats.length}');
      final cid = (cats.isNotEmpty ? (cats.first as Map)['id'] : null) as int?;
      final made = await raw(url, 'POST', '/provider/products', token: pt, body: {
        'title': 'بانادول ٥٠٠ مجم',
        'brand': 'اختبار',
        'description': 'علبة ٢٠ قرص',
        'price': 55,
        'category_id': cid,
      }) as Map;
      final oid = made['id'] as int;
      await raw(url, 'POST', '/admin/products/$oid/review', token: at, body: {'status': 'approved'});
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      live.currentRegion = const Region(3, "الجيزة", level: 3);
    });
    final page = await t.runAsync(() => cust.pharmacyPage(pid)) ?? {};
    final items = (page['items'] as List?) ?? const [];
    print('pharmacy items: ${items.length}');
    expect(items, isNotEmpty, reason: 'الصيدلية ليها عروض منشورة');
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(
            textDirection: TextDirection.rtl,
            child: LivePharmacyPage(pharmacyId: pid, name: 'صيدلية اختبار أ'))));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('بانادول ٥٠٠ مجم'), findsWidgets);
    await t.tap(find.byIcon(Icons.add_circle_outline).first);
    await t.pump();
    await t.tap(find.byKey(const Key('nav_cart')));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const Key('cart_delivery_address')), 'شارع الاختبار 12');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final mine = await cust.myProductOrders();
      print('my product orders: ${mine.length}');
      expect(mine, isNotEmpty);
      final first = mine.first as Map;
      expect(first['status'], 'new');
      await cust.cancelProductOrder((first['id'] as num).toInt());
      final after = await cust.myProductOrders();
      expect((after.first as Map)['status'], 'cancelled');
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
