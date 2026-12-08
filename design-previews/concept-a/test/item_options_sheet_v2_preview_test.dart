// معاينة تصميم شاشة اختيارات الصنف — رندر حقيقي من الودجت (مش رسم).
// التشغيل: flutter test --update-goldens test/item_options_sheet_v2_preview_test.dart
import 'dart:io';

import 'package:concept_a/data.dart';
import 'package:concept_a/screens/item_options_sheet_v2.dart';
import 'package:concept_a/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

MenuItem _item() => MenuItem(
      'برجر دبل تشيز',
      'لحم مشوي طازة مع جبنة شيدر وصوص خاص',
      60,
      Icons.lunch_dining,
      const Color(0xFFFFE0B2),
      const Color(0xFFFFB74D),
      id: 1,
      groups: [
        api.OptGroup('الحجم', 'variant', true, [
          api.OptValue(1, 'صغير', 15),
          api.OptValue(2, 'وسط', 0),
          api.OptValue(3, 'كبير', 45),
        ]),
        api.OptGroup('إضافات', 'addon', false, [
          api.OptValue(4, 'جبنة زيادة', 10),
          api.OptValue(5, 'بطاطس مقلية', 20),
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
  // أيقونات Material مش متحمّلة في بيئة التست — بنحمّلها من SDK عشان الرندر يبقى حقيقي
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/home/sandbox/fl/flutter';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final bytes = f.readAsBytesSync();
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await icons.load();
  }
  debugDisableShadows = false; // الظل الحقيقي في الرندر
}

void main() {
  testWidgets('معاينة: مفيش اختيار (حالة المالك)', (t) async {
    await _fonts();
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(ItemOptionsSheetV2(item: _item())));
    await t.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/option_sheet_v2_empty.png'));
    debugDisableShadows = true;
  });

  testWidgets('معاينة: الحجم الكبير + إضافة مختارة', (t) async {
    await _fonts();
    t.view.physicalSize = const Size(390 * 2, 844 * 2);
    t.view.devicePixelRatio = 2.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(_host(ItemOptionsSheetV2(
      item: _item(),
      initialVariant: const {0: 3},
      initialAddons: const {1: {5}},
    )));
    await t.pump(const Duration(milliseconds: 200));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/option_sheet_v2_selected.png'));
    debugDisableShadows = true;
  });
}
