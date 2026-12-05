// Connected check: a shop item with a REQUIRED variant can be ordered from the app.
//   API_URL=http://127.0.0.1:8099 CART_SEED=/tmp/cartseed.json flutter test test/item_options_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/screens/item_options_sheet.dart';

void main() {
  final url = Platform.environment['API_URL'];
  final seedPath = Platform.environment['CART_SEED'] ?? '/tmp/cartseed.json';
  testWidgets('صنف بمقاس إلزامي: الشيت يمنع الإضافة من غير اختيار ويتطلب بالـoption_ids', (t) async {
    if (url == null || !File(seedPath).existsSync()) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final seed = jsonDecode(File(seedPath).readAsStringSync()) as Map;
    final shop = (seed['shops'] as List).first as Map;
    final shopId = shop['shop_id'] as int, itemId = shop['item_id'] as int;
    late api.LaqinoApi cust, owner;
    late dynamic menuItem;
    await t.runAsync(() async {
      owner = api.LaqinoApi(base: url);
      await owner.login(shop['phone'] as String, shop['password'] as String);
      // نخلي الصنف له مقاس إلزامي + إضافة (محرر صاحب المحل في main)
      final c = HttpClient();
      final tok = (await owner.login(shop['phone'] as String, shop['password'] as String))['token'];
      final rq = await c.postUrl(Uri.parse('$url/api/owner/shops/$shopId/items/$itemId/options'));
      rq.headers.set('Content-Type', 'application/json');
      rq.headers.set('Authorization', 'Bearer $tok');
      final body = utf8.encode(jsonEncode({'groups': [
        {'name_ar': 'المقاس', 'kind': 'variant', 'required': true, 'values': [
          {'name_ar': 'وسط', 'price_delta': 0}, {'name_ar': 'كبير', 'price_delta': 20}]},
        {'name_ar': 'إضافات', 'kind': 'addon', 'required': false, 'values': [
          {'name_ar': 'جبنة زيادة', 'price_delta': 10}]}]}));
      rq.contentLength = body.length;
      rq.add(body);
      final rs = await rq.close();
      expect(rs.statusCode, 200, reason: 'حفظ الخيارات');
      await rs.drain();
      c.close();
      cust = api.LaqinoApi(base: url);
      await cust.login((seed['customer'] as Map)['phone'] as String, (seed['customer'] as Map)['password'] as String);
      live.client = cust;
      live.active = true;
      await live.loadShops();
      menuItem = (await live.menu(shopId)).firstWhere((m) => m.id == itemId);
    });
    expect(menuItem.groups.length, 2, reason: 'التطبيق بيقرا الخيارات من المنيو');
    ItemPick? got;
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Builder(builder: (ctx) => Scaffold(body: Center(
            child: TextButton(onPressed: () async => got = await showItemOptionsSheet(ctx, menuItem), child: const Text('open')))))));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // من غير اختيار المقاس: الزرار مقفول
    expect(find.text('اختار الاختيارات الإلزامية'), findsOneWidget);
    await t.tap(find.text('كبير'));
    await t.tap(find.text('جبنة زيادة'));
    await t.pumpAndSettle();
    final base = menuItem.price.round() as int;
    expect(find.text('أضف للسلة · ${base + 30} ج'), findsOneWidget);
    await t.tap(find.byKey(const Key('item_options_add')));
    await t.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.ids.length, 2);
    expect(got!.extra, 30);
    final cart = CartModel();
    cart.add(menuItem as dynamic, shop: shop['name'] as String, shopId: shopId, optionIds: got!.ids, extra: got!.extra, optionsLabel: got!.label);
    expect(cart.lines.single.price, base + 30);
    await t.runAsync(() async {
      await cust.clearCart();
      for (final l in cart.lines) {
        await cust.addToCart(l.shopId, l.itemId, qty: l.qty, optionIds: l.optionIds);
      }
      final r = await cust.checkout('عنوان اختبار الخيارات', 'opt-${DateTime.now().microsecondsSinceEpoch}');
      print('order ${r['id']} items_total=${r['items_total']} expected=${base + 30}');
      expect((r['items_total'] as num).round(), base + 30, reason: 'السيرفر حسب فروق الخيارات');
      await cust.cancelOrder(r['id'] as int);
      // من غير اختيار إلزامي السيرفر بيرفض
      await cust.clearCart();
      try {
        await cust.addToCart(shopId, itemId, qty: 1);
        fail('كان لازم السيرفر يرفض صنف بمقاس إلزامي من غير اختيار');
      } on api.ApiError catch (e) {
        print('server rejects without variant: ${e.message}');
      }
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
