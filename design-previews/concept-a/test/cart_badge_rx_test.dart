// بادج السلة بيعدّ الروشتات كمان (عيب 8 ديسمبر 2026): الشريط العايم كان
// بيعدّ الروشتة والأيقونة لأ. المصدر الواحد بقى CartModel.totalCount.
//   flutter test test/cart_badge_rx_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/app_nav_bar.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/rx_cart_flow.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// سيرفر السلة بيرجّع محطات روشتات بس (من غير سطور محلات).
class FakeCartApi extends api.LaqinoApi {
  FakeCartApi(this.replies) : super(base: 'http://127.0.0.1:9');
  final List<Map> replies;
  int calls = 0;
  @override
  Future<api.Cart> cart() async {
    calls++;
    return api.Cart(true, 3, 0.0, null, const [], replies, true);
  }
}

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

final rx = [
  {'prescription_id': 5, 'provider_id': 9, 'provider_name': 'صيدلية الشفاء'}
];

String? badgeText(WidgetTester t) {
  final f = find.byKey(const Key('nav_cart_badge'));
  if (f.evaluate().isEmpty) return null;
  return t.widget<Text>(find.descendant(of: f, matching: find.byType(Text))).data;
}

void main() {
  testWidgets('سلة فيها روشتة واحدة بس: البادج ظاهر ورقمه 1', (t) async {
    await fonts(t);
    final cart = CartModel()..setRxReplies(rx);
    addTearDown(cart.clear);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);

    expect(cart.count, 0, reason: 'مفيش سطور محلات');
    expect(cart.totalCount, 1, reason: 'الروشتة محطة في السلة');
    expect(badgeText(t), '1', reason: 'الأيقونة بتعدّ الروشتة زي الشريط العايم');
  });

  testWidgets('صنف + روشتة = 2', (t) async {
    await fonts(t);
    final cart = CartModel()..setRxReplies(rx);
    addTearDown(cart.clear);
    cart.add(pizza, shop: 'مطعم العمده', shopId: 9);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);

    expect(cart.totalCount, 2);
    expect(badgeText(t), '2');
  });

  testWidgets('سلة فاضية = مفيش بادج', (t) async {
    await fonts(t);
    final cart = CartModel();
    addTearDown(cart.clear);
    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);

    expect(cart.totalCount, 0);
    expect(badgeText(t), isNull, reason: 'على صفر مفيش بادج');
  });

  testWidgets('إضافة روشتة من شاشة الرد من غير فتح السلة بتزوّد البادج',
      (t) async {
    await fonts(t);
    final cart = CartModel.shared;
    cart.clear();
    addTearDown(cart.clear);
    final f = FakeCartApi(rx);
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(AppNavBar(cart: cart)));
    await settle(t);
    expect(badgeText(t), isNull, reason: 'قبل الإضافة');

    // نفس اللي بيتنفّذ بعد «أضف للسلة» في شاشة الرد: قراءة السلة من السيرفر
    // وتحديث المرآة المحلية — من غير ما شاشة السلة تتفتح.
    await syncRxCartMirror();
    await settle(t);

    expect(f.calls, 1);
    expect(cart.rxCount, 1);
    expect(badgeText(t), '1', reason: 'البادج زاد من غير ما السلة تتفتح');
  });
}
