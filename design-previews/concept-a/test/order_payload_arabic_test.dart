// قيد المالك: الأوردر اللي بيروح للمطعم/المحل/الصيدلية يفضل عربي مهما كانت
// لغة الواجهة. التست ده بيثبت إن إصلاح اللغة لمس الواجهة بس:
//
//  1) مسار الطلب بيبعت معرّفات بس (item_id/qty/option_ids) + النص اللي المستخدم
//     كتبه — مفيش أسماء أصناف ولا نص مترجم جوه الـpayload.
//  2) الاسم المخزَّن في السلة عربي دايمًا؛ الترجمة بتحصل في العرض (displayName).
//  3) حارس على الكود: أي حد يضيف name/tr جوه payload الطلب بيفشّل التست.
//
//   flutter test test/order_payload_arabic_test.dart
import 'dart:io';
import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/i18n.dart';

final _ar = RegExp(r'[\u0600-\u06FF]');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('الاسم المخزَّن في السلة عربي في وضع en، والترجمة في العرض بس', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final line = CartLine('شاورما لحم', 'ساندوتش', 90,
        shopId: 3, itemId: 12, nameAr: 'شاورما لحم', nameEn: 'Meat shawarma', shop: 'مطعم الأصيل');
    expect(line.name, 'شاورما لحم', reason: 'الاسم المخزَّن لازم يفضل عربي');
    expect(_ar.hasMatch(line.displayName), isFalse,
        reason: 'العرض بس هو اللي بيتترجم: ${line.displayName}');
  });

  test('payload الطلب مبيعتهوش أسماء ولا نص مترجم', () {
    // نفس الشكل اللي live_screens.dart بيبعته لـorderFromShop.
    final line = CartLine('شاورما لحم', 'ساندوتش', 90,
        shopId: 3, itemId: 12, optionIds: const [7], shop: 'مطعم الأصيل');
    final items = [
      {'item_id': line.itemId, 'qty': line.qty, 'option_ids': line.optionIds}
    ];
    expect(items.single.keys.toSet(), {'item_id', 'qty', 'option_ids'});
    final body = '$items';
    expect(_ar.hasMatch(body), isFalse, reason: 'مفيش نص عربي في الـpayload: $body');
    expect(body.contains('shawarma'), isFalse, reason: 'ومفيش نص مترجم كمان');
  });

  test('حارس: باني payload الطلب في الكود مبيمررش أسماء ولا tr', () {
    final src = File('lib/screens/live_screens.dart').readAsLinesSync();
    final bad = <String>[];
    for (var i = 0; i < src.length; i++) {
      final l = src[i];
      if (!l.contains("'item_id'") && !l.contains("'items'")) continue;
      // بنبص على السطرين اللي حواليه: أي name أو tr جوه الـpayload = تسريب.
      final window = src.sublist(i, (i + 3).clamp(0, src.length)).join(' ');
      if (RegExp(r"'name'\s*:|tr\(|displayName").hasMatch(window)) {
        bad.add('${i + 1}: ${l.trim()}');
      }
    }
    expect(bad, isEmpty, reason: 'payload الطلب فيه نص مترجم: $bad');
    // ولازم يكون فيه مكان واحد على الأقل بيتكلم عن items (الحارس مش فاضي).
    expect(src.any((l) => l.contains("'item_id'")), isTrue);
  });
}
