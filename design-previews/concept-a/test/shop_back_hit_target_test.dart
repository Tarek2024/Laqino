// صفحة المحل: سهم الرجوع لازم هدف لمس 48×48 على الأقل (زي سهم «إعلاناتي»
// في lib/page.dart:67) ويرجّع فعلاً لما يتضغط في مكانه الصح في RTL.
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// تحميل الخطوط مرة واحدة قبل أي تست — مش جوه جسم التست، وإلا فلاتر بترمي
/// «An animation is still running even after the widget tree was disposed».
Future<void> _loadFonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> _pump(WidgetTester t) async {
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.active = true;
  live.activeRegion = const Region(3, 'الرياض', level: 1);
  RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async => (
        categories: <api.MenuCategory>[api.MenuCategory(29, 'قسم الفطير', null, 1)],
        items: <MenuItem>[
          MenuItem('فطيرة صغيرة', '', 25, Icons.lunch_dining,
              const Color(0xFFFFE0B2), const Color(0xFFFFB74D),
              id: 1, categoryId: 29)
        ],
      );
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    builder: (c, w) =>
        Directionality(textDirection: TextDirection.rtl, child: w!),
    home: Builder(
      builder: (c) => Scaffold(
        body: Center(
          child: TextButton(
            key: const Key('open-shop'),
            onPressed: () => Navigator.of(c).push(MaterialPageRoute(
                builder: (_) => RestaurantPage(
                    cart: CartModel(),
                    restaurant: const Restaurant('الإيمان', 'مخبوزات', 'الرياض',
                        'شارع', 5, Icons.bakery_dining, Color(0xFF1B2A4A),
                        Color(0xFF2E4A7D),
                        id: 7)))),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await t.tap(find.byKey(const Key('open-shop')));
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(_loadFonts);
  tearDown(() => RestaurantPage.debugMenuLoader = null);

  testWidgets('سهم الرجوع في صفحة المحل هدفه 48×48 على الأقل', (t) async {
    await _pump(t);
    final back = find.widgetWithIcon(IconButton, Icons.arrow_back_outlined);
    expect(back, findsOneWidget);
    final r = t.getRect(back);
    debugPrint('BACK RECT: $r size=${r.size}');
    expect(r.width, greaterThanOrEqualTo(48),
        reason: 'عرض هدف اللمس ${r.width} أقل من 48');
    expect(r.height, greaterThanOrEqualTo(48),
        reason: 'ارتفاع هدف اللمس ${r.height} أقل من 48');
  });

  testWidgets('الضغط في نص السهم بيرجّع من صفحة المحل (RTL)', (t) async {
    await _pump(t);
    final back = find.widgetWithIcon(IconButton, Icons.arrow_back_outlined);
    final r = t.getRect(back);
    // في RTL السهم على يمين الشاشة — نتأكد قبل ما نضغط.
    final w = t.view.physicalSize.width / t.view.devicePixelRatio;
    expect(r.center.dx, greaterThan(w / 2), reason: 'السهم مش على اليمين في RTL');
    await t.tapAt(r.center);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byType(RestaurantPage), findsNothing);
  });
}
