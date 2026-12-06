// Connected check for group 6: pharmacy owner manages products and product orders.
//   API_URL=http://127.0.0.1:8099 flutter test test/pharmacy_products_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_products_live.dart';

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
  testWidgets('الصيدلية: تضيف منتج، الإدارة توافق، وتقبل طلب منتجات', (t) async {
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
    const pid = 246;
    late api.LaqinoApi prov, cust;
    await t.runAsync(() async {
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      final at = adm['token'] as String;
      await raw(url, 'POST', '/admin/features', token: at, body: {'products': true});
      await raw(url, 'POST', '/admin/products/seed-categories', token: at);
      prov = api.LaqinoApi(base: url);
      await prov.login('01199200011', 'password1');
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = prov;
      live.active = true;
      live.currentRegion = const Region(3, "الجيزة", level: 3);
    });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: PharmacyProductsTab())))));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('منتجاتي'), findsWidgets);
    // إضافة منتج من الشاشة
    await t.tap(find.byKey(const Key('provider_products_add_btn')));
    // الشيت بيفتح بعد تحميل التصنيفات من السيرفر
    for (var i = 0; i < 10 && find.byType(TextField).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).at(0), 'فيتامين سي اختبار');
    await t.enterText(find.byType(TextField).at(1), 'اختبار');
    await t.enterText(find.byKey(const Key('pp_price')), '70');
    await t.tap(find.byKey(const Key('pp_cat')));
    await t.pumpAndSettle();
    await t.tap(find.byType(DropdownMenuItem<int>).last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('provider_add_product')));
    await t.pump();
    await t.tap(find.byKey(const Key('provider_add_product')));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    late int newId;
    await t.runAsync(() async {
      final list = await prov.providerProducts();
      final made = list.whereType<Map>().firstWhere((x) => '${x['title']}' == 'فيتامين سي اختبار');
      newId = (made['id'] as num).toInt();
      print('created product $newId status=${made['status']}');
      expect(made['status'], 'pending');
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      await raw(url, 'POST', '/admin/products/$newId/review', token: adm['token'] as String, body: {'status': 'approved'});
      // العميل يطلب المنتج → الصيدلية تقبله من نفس الشاشة
      final p = await cust.pharmacyPage(pid);
      final items = (p['items'] as List).whereType<Map>().toList();
      expect(items.any((x) => (x['id'] as num).toInt() == newId), isTrue);
      final ord = await cust.orderFromPharmacy(pid,
          items: [{'offer_id': newId, 'qty': 1}], dropoffText: 'شارع اختبار المنتجات 5',
          requestKey: 'po-${DateTime.now().microsecondsSinceEpoch}');
      print('ORDER RESP $ord');
    });
    // الشاشة تعيد التحميل وتقبل الطلب
    await t.tap(find.text('منتجاتي'));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.runAsync(() async {
      final orders = await prov.providerProductOrders();
      final mine = orders.whereType<Map>().firstWhere((o) => '${o['status']}' == 'new', orElse: () => {});
      expect(mine, isNotEmpty, reason: 'الطلب وصل للصيدلية');
      await prov.providerProductOrderAct((mine['id'] as num).toInt(), 'accept');
      final after = await prov.providerProductOrders();
      final acc = after.whereType<Map>().firstWhere((o) => (o['id'] as num) == (mine['id'] as num));
      print('accepted order ${acc['id']} status=${acc['status']} delivery=${acc['delivery_status']}');
      expect(acc['status'], 'accepted');
      expect(acc['delivery_status'], 'searching', reason: 'الطلب بقى طلب توصيل');
      // تنظيف: حذف المنتج
      await prov.providerDeleteProduct(newId);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
