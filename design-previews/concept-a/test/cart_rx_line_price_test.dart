// سطر صيدلية في السلة بيعرض سعره بدل «يحتاج مراجعة»:
//   /api/cart بيرجّع للسطر {name, qty, price} (price = سعر الوحدة) وبلا unit_price،
//   والكارت كان بيشترط unit_price → كل سطر يطلع «يحتاج مراجعة» والإجمالي صح.
//   flutter test test/cart_rx_line_price_test.dart
import 'package:concept_a/screens/live_screens.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('سطر /api/cart بـprice بس: بيتقرا كسعر وحدة والإجمالي = price × qty', () {
    final line = {'line_no': 1, 'name': 'بنادول ٥٠٠', 'qty': 3, 'price': 12.5};
    expect(cartLineUnitPrice(line), 12.5);
    expect(cartLineTotalText(line), '37.50',
        reason: '3 × 12.5 — مش «يحتاج مراجعة» ومش فاضي');
  });

  test('ردود فيها unit_price أو line_total: بنفس الأولوية', () {
    expect(cartLineUnitPrice({'unit_price': 10}), 10);
    expect(cartLineUnitPrice({'unit_price': 10, 'price': 99}), 10,
        reason: 'unit_price الأول لو الاتنين موجودين');
    expect(cartLineTotalText({'price': 10, 'qty': 2, 'line_total': 19.99}), '19.99');
    expect(cartLineTotalText({'price': 7, 'qty': 1}), '7');
  });

  test('سطر بلا أي سعر: مفيش نص (الكارت بيعرض «يحتاج مراجعة» زي ما هو)', () {
    expect(cartLineUnitPrice({'name': 'دوا', 'qty': 1}), isNull);
    expect(cartLineTotalText({'name': 'دوا', 'qty': 1}), '');
  });
}
