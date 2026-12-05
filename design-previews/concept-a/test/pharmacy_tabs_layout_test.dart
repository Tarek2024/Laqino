// شريط تابات لوحة الصيدلية: 6 تابات على أضيق عرض مدعوم (320px) لازم تفضل
// مقروءة وظاهرة — الشريط بيلف على سطرين بدل ما النصوص تتقص وتتراكب.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

const _tabs = <({int index, String label, IconData icon})>[
  (index: 0, label: 'مخزون', icon: Icons.inventory_2_outlined),
  (index: 1, label: 'استفسارات', icon: Icons.help_outline),
  (index: 2, label: 'روشتات', icon: Icons.description_outlined),
  (index: 3, label: 'توصيلات', icon: Icons.local_shipping_outlined),
  (index: 4, label: 'السوق', icon: Icons.swap_horiz),
  (index: 5, label: 'منتجاتي', icon: Icons.inventory_outlined),
];

Future<void> _fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(320, 700);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Widget _host(Widget child) => MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: child));

void main() {
  testWidgets('6 تابات على 320px: مفيش قص ولا تراكب والشريط بيتحرك', (t) async {
    await _fonts(t);
    var picked = -1;
    await t.pumpWidget(_host(Scaffold(
        body: Padding(
            padding: const EdgeInsets.all(16),
            child: PhTabStrip(
                selected: 1,
                onSelect: (i) => picked = i,
                tabs: _tabs)))));
    await t.pump();

    expect(t.takeException(), isNull, reason: 'مفيش overflow');
    expect(find.byKey(const Key('ph_tabs_strip')), findsOneWidget);
    // الست تابات كلهم ظاهرين على 320px (مفيش تاب مخفي ومفيش نص مقصوص)
    for (final tb in _tabs) {
      final f = find.byKey(ValueKey('ph_tab_${tb.index}'));
      expect(f, findsOneWidget, reason: 'تاب ${tb.label} ظاهر');
      final r = t.getRect(f);
      expect(r.left, greaterThanOrEqualTo(0));
      expect(r.right, lessThanOrEqualTo(320),
          reason: 'تاب ${tb.label} جوه الشاشة');
    }

    await expectLater(find.byType(PhTabStrip),
        matchesGoldenFile('goldens/ph_tabs_320_six.png'));

    await t.tap(find.byKey(const ValueKey('ph_tab_4')));
    await t.pump();
    expect(picked, 4, reason: 'التاب البعيد بيتلمس بعد ما يظهر');

  });

  testWidgets('لوحة الصيدلية نفسها بتستخدم الشريط (مش صف مضغوط)', (t) async {
    await _fonts(t);
    live.active = false;
    await t.pumpWidget(
        _host(const Scaffold(body: PharmacyDashboardScreen())));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ph_tabs_strip')), findsOneWidget,
        reason: 'اللوحة بترسم تاباتها في شريط بيلف');
    expect(t.takeException(), isNull);
  });
}
