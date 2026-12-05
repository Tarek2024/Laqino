// أيقونة السلة في شريط التنقل: البادج بيوري عدد الأصناف الحقيقي —
// بيزيد لما يتحط صنف، بيقل لما يتشال، وبيفضل مخفي على صفر.
//   flutter test test/nav_cart_badge_test.dart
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
          child: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: w))),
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

String? badgeText(WidgetTester t) {
  final f = find.byKey(const Key('nav_cart_badge'));
  if (f.evaluate().isEmpty) return null;
  return (t.widget<Text>(find.descendant(of: f, matching: find.byType(Text)))
          .data);
}

void main() {
  testWidgets('البادج بيزيد وينقص ويختفي مع عدد الأصناف', (t) async {
    await fonts(t);
    final cart = CartModel();
    addTearDown(cart.clear);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);

    // سلة فاضية: مفيش رقم ومفيش بادج.
    expect(find.byKey(const Key('nav_cart')), findsOneWidget);
    expect(badgeText(t), isNull, reason: 'على صفر مفيش بادج');

    // صنف واحد => 1
    cart.add(pizza, shop: 'مطعم العمده', shopId: 9);
    await settle(t);
    expect(badgeText(t), '1', reason: 'البادج بيزيد لما يتحط صنف');

    // نفس الصنف تاني => 2
    cart.add(pizza, shop: 'مطعم العمده', shopId: 9);
    await settle(t);
    expect(badgeText(t), '2', reason: 'العدد بيتبع الكمية');

    // نشيل واحد => 1
    final line = cart.shopLines.single;
    cart.setQtyLine(line, 1);
    await settle(t);
    expect(badgeText(t), '1', reason: 'البادج بيقل لما يتشال صنف');

    // نشيل الكل => يختفي
    cart.setQtyLine(line, 0);
    await settle(t);
    expect(badgeText(t), isNull, reason: 'رجوع للصفر = مفيش بادج');
  });
}
