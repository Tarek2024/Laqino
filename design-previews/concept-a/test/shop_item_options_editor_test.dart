// Connected check: the shop owner can create item options from the app.
//   API_URL=http://127.0.0.1:8099 CART_SEED=/tmp/cartseed.json flutter test test/shop_item_options_editor_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/shop_item_options_editor.dart';

void main() {
  final url = Platform.environment['API_URL'];
  final seedPath = Platform.environment['CART_SEED'] ?? '/tmp/cartseed.json';
  testWidgets('صاحب المحل يضيف خيارات صنف من التطبيق وبتتحفظ على السيرفر', (t) async {
    if (url == null || !File(seedPath).existsSync()) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final seed = jsonDecode(File(seedPath).readAsStringSync()) as Map;
    final shop = (seed['shops'] as List).first as Map;
    final shopId = shop['shop_id'] as int, itemId = shop['item_id'] as int;
    late api.LaqinoApi owner;
    await t.runAsync(() async {
      owner = api.LaqinoApi(base: url);
      await owner.login(shop['phone'] as String, shop['password'] as String);
      live.client = owner;
      live.active = true;
      await owner.ownerShopSetItemOptions(shopId, itemId, []);
    });
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: ShopItemOptionsScreen(
                shopId: shopId, itemId: itemId, itemName: '${shop['item_name']}'))));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 80));
    }
    expect(find.text('أضف مجموعة اختيارات'), findsOneWidget);
    await t.tap(find.text('أضف مجموعة اختيارات'));
    await t.pump();
    await t.enterText(find.byType(TextField).at(0), 'الحجم');
    await t.enterText(find.byType(TextField).at(1), 'وسط');
    await t.enterText(find.byType(TextField).at(2), '0');
    await t.pump();
    await t.tap(find.text('حفظ الخيارات'));
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 200)));
      await t.pump(const Duration(milliseconds: 80));
    }
    await t.runAsync(() async {
      final got = await owner.ownerShopItemOptions(shopId, itemId);
      print('saved groups: ${jsonEncode(got)}');
      expect(got.length, 1);
      final g = got.first as Map;
      expect(g['name_ar'], 'الحجم');
      expect((g['values'] as List).first['name_ar'], 'وسط');
      await owner.ownerShopSetItemOptions(shopId, itemId, []);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
