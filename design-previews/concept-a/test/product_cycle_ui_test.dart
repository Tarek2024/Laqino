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
  testWidgets('دورة المنتج كاملة: نشر من الفورم، موافقة، يظهر عند صيدليته بس، تعديل، سعر، توفر', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    late api.LaqinoApi prov, cust;
    late String at;
    late List cats;
    final name = 'منتج دورة كاملة ${DateTime.now().millisecondsSinceEpoch % 100000}';
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      at = adm['token'] as String;
      await raw(url, 'POST', '/admin/features', token: at, body: {'products': true});
      await raw(url, 'POST', '/admin/products/seed-categories', token: at);
      prov = api.LaqinoApi(base: url);
      await prov.login('01199200011', 'password1');
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = prov;
      live.active = true;
      live.currentRegion = const Region(3, "الجيزة", level: 3);
      cats = await prov.productCategories(regionId: 3);
    });
    final catName = '${(cats.last as Map)['name']}';
    final catId = ((cats.last as Map)['id'] as num).toInt();
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    Future<void> settle([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: PharmacyProductsTab())))));
    await settle(12);
    await t.tap(find.byKey(const Key('provider_products_add_btn')));
    await settle();
    await t.pumpAndSettle();
    for (final k in const ['pp_title', 'pp_brand', 'pp_cat', 'pp_price', 'pp_old_price', 'pp_desc', 'pp_pick_images']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    // التصنيف إجباري: من غير اختيار مفيش إرسال
    await t.enterText(find.byKey(const Key('pp_title')), name);
    await t.enterText(find.byKey(const Key('pp_price')), '100');
    await t.enterText(find.byKey(const Key('pp_old_price')), '120');
    await t.enterText(find.byKey(const Key('pp_desc')), 'وصف اختبار الدورة');
    await t.ensureVisible(find.byKey(const Key('provider_add_product')));
    await t.tap(find.byKey(const Key('provider_add_product')));
    await t.pump();
    expect(find.byKey(const Key('pp_err')), findsOneWidget);
    expect(find.byKey(const Key('provider_add_product')), findsOneWidget, reason: 'الشيت لسه مفتوح بدون تصنيف');
    await t.tap(find.byKey(const Key('pp_cat')));
    await t.pumpAndSettle();
    await t.tap(find.text(catName).last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const Key('provider_add_product')));
    await t.tap(find.byKey(const Key('provider_add_product')));
    await settle(12);
    late int id;
    await t.runAsync(() async {
      final m = (await prov.providerProducts()).whereType<Map>().firstWhere((x) => '${x['title']}' == name);
      id = (m['id'] as num).toInt();
      print('CREATED id=$id status=${m['status']} cat=${m['category']} price=${m['price']} old=${m['old_price']} desc=${m['description']}');
      expect(m['status'], 'pending');
      expect(m['old_price'], 120);
      expect(m['description'], 'وصف اختبار الدورة');
      expect(m['category_id'], catId);
      // قبل الموافقة: مش ظاهر للعميل
      final before = await cust.pharmacyPage(246);
      expect((before['items'] as List).any((x) => (x['id'] as num).toInt() == id), isFalse);
      await raw(url, 'POST', '/admin/products/$id/review', token: at, body: {'status': 'approved'});
      // بعد الموافقة: عند صيدلية 246 وفي تصنيفه، مش عند 247
      final a = await cust.pharmacyPage(246);
      final inA = (a['items'] as List).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == id);
      print('PHARMACY 246 sees id=$id category=${inA['category']} pharmacy=${inA['pharmacy']}');
      expect(inA['category'], catName);
      final b = await cust.pharmacyPage(247);
      expect((b['items'] as List).any((x) => (x['id'] as num).toInt() == id), isFalse, reason: 'مش عند صيدلية تانية');
      // القايمة العامة مطفية افتراضيًا على الفرع (settings.products_global_list): لازم تطلع فاضية
      final shared = await cust.medicalProducts(q: name);
      print('SHARED /medical/products total=${shared['total']} items=${(shared['items'] as List).length}');
      expect(shared['total'], 0, reason: 'مفيش قايمة عامة');
      expect((shared['items'] as List), isEmpty);
    });
    // تغيير السعر بس: يفضل منشور
    await t.runAsync(() async {
      await prov.providerEditProduct(id, title: name, price: 90, brand: '', categoryId: catId, oldPrice: 120, description: 'وصف اختبار الدورة');
      final m = (await prov.providerProducts()).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == id);
      print('PRICE-ONLY EDIT status=${m['status']} price=${m['price']}');
      expect(m['status'], 'approved');
      expect(m['price'], 90);
      // تغيير محتوى: يرجع للمراجعة
      await prov.providerEditProduct(id, title: '$name معدل', price: 90, brand: '', categoryId: catId, oldPrice: 120, description: 'وصف اختبار الدورة');
      final m2 = (await prov.providerProducts()).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == id);
      print('CONTENT EDIT status=${m2['status']}');
      expect(m2['status'], 'pending');
      final a2 = await cust.pharmacyPage(246);
      expect((a2['items'] as List).any((x) => (x['id'] as num).toInt() == id), isFalse, reason: 'راجع للمراجعة فاختفى');
      await raw(url, 'POST', '/admin/products/$id/review', token: at, body: {'status': 'approved'});
    });
    // من الشاشة: تعديل السعر + التوفر
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: SingleChildScrollView(child: PharmacyProductsTab())))));
    await settle(12);
    await t.ensureVisible(find.byKey(Key('pp_price_$id')));
    await t.tap(find.byKey(Key('pp_price_$id')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('pp_new_price')), '80');
    await t.tap(find.byKey(const Key('pp_new_price_ok')));
    await settle(12);
    await t.ensureVisible(find.byKey(Key('pp_avail_$id')));
    await t.tap(find.byKey(Key('pp_avail_$id')));
    await settle(12);
    await t.runAsync(() async {
      final m = (await prov.providerProducts()).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == id);
      print('UI price=${m['price']} available=${m['available']} status=${m['status']}');
      expect(m['price'], 80);
      expect(m['available'] == 0 || m['available'] == false, isTrue);
      final a3 = await cust.pharmacyPage(246);
      expect((a3['items'] as List).any((x) => (x['id'] as num).toInt() == id), isFalse, reason: 'غير متوفر فمش ظاهر للعميل');
      await prov.providerConfirmProduct(id, available: true);
      live.client = cust;
    });
    // صفحة الصيدلية في التطبيق: المنتج + شيب التصنيف عند 246، ومش عند 247
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: LivePharmacyPage(pharmacyId: 246, name: 'صيدلية a'))));
    await settle(10);
    expect(find.text('$name معدل'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: LivePharmacyPage(pharmacyId: 247, name: 'صيدلية b'))));
    await settle(10);
    expect(find.text('$name معدل'), findsNothing);
    await t.runAsync(() async { live.client = prov; await prov.providerDeleteProduct(id); });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
