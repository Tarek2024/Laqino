// الشيت لازم يتبع اتجاه لغة التطبيق: LTR في الإنجليزي وRTL في العربي.
// قبل كده كان فيه Directionality(rtl) مثبتة، فالشيت الإنجليزي كان مقلوب.
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/screens/item_options_sheet_v2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

MenuItem _burger() => MenuItem(
      'برجر',
      '',
      60,
      Icons.lunch_dining,
      const Color(0xFFFFE0B2),
      const Color(0xFFFFB74D),
      id: 1,
      groups: [
        api.OptGroup('Size', 'variant', true, [
          api.OptValue(1, 'Small', 0),
        ]),
      ],
    );

Future<void> _pump(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Scaffold(body: ItemOptionsSheetV2(item: _burger())),
  ));
  await t.pumpAndSettle();
}

TextDirection _sheetDir(WidgetTester t) {
  final d = t.widget<Directionality>(find
      .descendant(
          of: find.byType(ItemOptionsSheetV2), matching: find.byType(Directionality))
      .first);
  return d.textDirection;
}

void main() {
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('إنجليزي: الشيت LTR', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    await _pump(t);
    expect(_sheetDir(t), TextDirection.ltr);
  });

  testWidgets('عربي: الشيت RTL زي ما كان', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    await _pump(t);
    expect(_sheetDir(t), TextDirection.rtl);
  });
}
