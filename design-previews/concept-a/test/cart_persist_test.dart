// F-01: السلة بتتحفظ محليًا (SharedPreferences) بنفس سلوك الويب (static/cart-store.js):
// سطور المحلات الحقيقية بس (itemId>0)، مفتاح flutter_cart_v1، وصلاحية 12 ساعة.
//   flutter test test/cart_persist_test.dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';

MenuItem item(int id, String name, int price) => MenuItem(
    name, 'وصف', price, Icons.fastfood_outlined, Colors.orange, Colors.red,
    id: id);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('السلة بتتحفظ وبتترجع بعد ما التطبيق يقفل ويفتح', () async {
    SharedPreferences.setMockInitialValues({});
    final a = CartModel();
    await a.load();
    a.add(item(11, 'برجر', 50), shop: 'محل أ', shopId: 7);
    a.add(item(12, 'بيتزا', 70), shop: 'محل أ', shopId: 7);
    // الـ persist شغال على غير المتزامن: نستنى الـ microtask.
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final b = CartModel();
    await b.load();
    expect(b.count, 2, reason: 'السلة اترجعت من التخزين المحلي');
    expect(b.qtyOf('برجر', shopId: 7), 1);
    expect(b.qtyOf('بيتزا', shopId: 7), 1);
    expect(b.lines.length, 2);
  });

  test('سطور الديمو (itemId=0) مابتتحفظش — زي الويب', () async {
    SharedPreferences.setMockInitialValues({});
    final a = CartModel();
    await a.load();
    a.add(item(0, 'صنف ديمو', 20), shop: 'ديمو', shopId: 0);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final b = CartModel();
    await b.load();
    expect(b.count, 0);
  });

  test('سلة أقدم من 12 ساعة بتترمي', () async {
    final old = jsonEncode({
      'v': 1,
      'at': DateTime.now().millisecondsSinceEpoch - 13 * 60 * 60 * 1000,
      'lines': [
        {
          'name': 'برجر',
          'desc': 'وصف',
          'price': 50,
          'shop': 'محل أ',
          'shopId': 7,
          'itemId': 11,
          'qty': 2,
          'optionIds': <int>[],
        }
      ],
    });
    SharedPreferences.setMockInitialValues({'flutter_cart_v1': old});
    final b = CartModel();
    await b.load();
    expect(b.count, 0, reason: 'صلاحية السلة 12 ساعة زي الويب');
    final p = await SharedPreferences.getInstance();
    expect(p.getString('flutter_cart_v1'), isNull);
  });

  test('من غير load() مفيش أي كتابة على التخزين (التستات والديمو)', () async {
    SharedPreferences.setMockInitialValues({});
    final a = CartModel();
    a.add(item(11, 'برجر', 50), shop: 'محل أ', shopId: 7);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final p = await SharedPreferences.getInstance();
    expect(p.getString('flutter_cart_v1'), isNull);
  });
}
