// عدّاد السلة لازم يعدّ محطات الروشتات زي أي صنف تاني (عيب المالك 8 ديسمبر 2026:
// الروشتة بتتضاف للسلة بس الرقم مايزيدش، وأي صنف تاني بيزيد).
//   flutter test test/rx_cart_badge_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/app_nav_bar.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              body: Align(alignment: Alignment.bottomCenter, child: w))),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

const pizza = MenuItem('بيتزا مارجريتا', 'جبنة وريحان', 145,
    Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
    id: 7);

Map<String, dynamic> rxStation() => {
      'prescription_id': 3,
      'provider_id': 5,
      'pharmacy_name': 'النور',
      'orderable': true,
      'total': 60,
      'lines': [
        {'name': 'أموكسيل', 'qty': 1, 'unit_price': 60, 'line_total': 60},
      ],
    };

String? badgeText(WidgetTester t) {
  final f = find.byKey(const Key('nav_cart_badge'));
  if (f.evaluate().isEmpty) return null;
  return t.widget<Text>(find.descendant(of: f, matching: find.byType(Text))).data;
}

void main() {
  testWidgets('رد صيدلية لوحده: بادج شريط التنقل بيعدّه', (t) async {
    await fonts(t);
    final cart = CartModel();
    addTearDown(cart.clear);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);
    expect(badgeText(t), isNull, reason: 'سلة فاضية = مفيش بادج');

    cart.setRxReplies([rxStation()]);
    await settle(t);
    expect(badgeText(t), '1',
        reason: 'الروشتة بقت في السلة — لازم تتعد زي أي صنف');
  });

  testWidgets('صنف + رد صيدلية: البادج بيجمع الاتنين', (t) async {
    await fonts(t);
    final cart = CartModel();
    addTearDown(cart.clear);
    cart.add(pizza, shop: 'مطعم العمده', shopId: 9);
    cart.add(pizza, shop: 'مطعم العمده', shopId: 9);
    cart.setRxReplies([rxStation()]);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);
    expect(badgeText(t), '3', reason: '2 صنف + محطة روشتة');
  });
}
