// رندرين للشيت v2 على منتجات مش مطاعم: شامبو (مل) وبيبسي (لتر).
// التشغيل: flutter test --update-goldens test/item_options_sheet_v2_units_preview_test.dart
import 'dart:io';

import 'package:concept_a/data.dart';
import 'package:concept_a/screens/item_options_sheet_v2.dart';
import 'package:concept_a/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// صيدلية: شامبو بثلاث أحجام بالسعر النهائي لكل حجم.
MenuItem _shampoo() => MenuItem(
      'شامبو هيد آند شولدرز',
      'شامبو ضد القشرة للشعر الدهني',
      85,
      Icons.medication_outlined,
      const Color(0xFFE3F2FD),
      const Color(0xFF90CAF9),
      id: 501,
      groups: [
        api.OptGroup('الحجم', 'variant', true, [
          api.OptValue(1, '250 مل', 0),
          api.OptValue(2, '400 مل', 35),
          api.OptValue(3, '700 مل', 95),
        ]),
      ],
    );

/// سوبر ماركت: بيبسي بثلاث أحجام.
MenuItem _pepsi() => MenuItem(
      'بيبسي',
      'مشروب غازي',
      15,
      Icons.local_drink,
      const Color(0xFFE8F5E9),
      const Color(0xFFA5D6A7),
      id: 502,
      groups: [
        api.OptGroup('الحجم', 'variant', true, [
          api.OptValue(11, '1 لتر', 0),
          api.OptValue(12, '1.5 لتر', 7),
          api.OptValue(13, '2.25 لتر', 15),
        ]),
      ],
    );

Widget _host(Widget sheet) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(
        backgroundColor: AppColors.bg,
        body: Column(mainAxisAlignment: MainAxisAlignment.end, children: [sheet]),
      ),
    );

Future<void> _fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/home/sandbox/fl/flutter';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final bytes = f.readAsBytesSync();
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await icons.load();
  }
}

Future<void> _render(WidgetTester t, MenuItem item, String golden,
    {int? selected}) async {
  await t.binding.setSurfaceSize(const Size(390, 844));
  t.view.devicePixelRatio = 2.0;
  t.view.physicalSize = const Size(780, 1688);
  debugDisableShadows = false;
  await t.pumpWidget(_host(ItemOptionsSheetV2(
    item: item,
    initialVariant: selected == null ? const {} : {0: selected},
  )));
  await t.pump(const Duration(milliseconds: 300));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile(golden));
  debugDisableShadows = true;
}

void main() {
  setUpAll(_fonts);

  testWidgets('صيدلية: شامبو بثلاث أحجام', (t) async {
    await _render(t, _shampoo(), 'goldens/option_sheet_shampoo.png', selected: 3);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('سوبر ماركت: بيبسي بثلاث أحجام', (t) async {
    await _render(t, _pepsi(), 'goldens/option_sheet_pepsi.png', selected: 13);
    await t.pumpWidget(const SizedBox());
  });
}
