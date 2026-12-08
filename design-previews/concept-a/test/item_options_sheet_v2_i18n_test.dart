// الشيت لازم يتكلم لغة التطبيق: مفيش نص عربي ثابت في الواجهة الإنجليزية،
// والسعر بلاحقة العملة الصح (ملاحظة مراجعة 8 ديسمبر).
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
          api.OptValue(2, 'Large', 45),
        ]),
        api.OptGroup('Extras', 'addon', false, [
          api.OptValue(3, 'Cheese', 10),
        ]),
      ],
    );

void main() {
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('إنجليزي: كل نصوص الشيت مترجمة', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(body: ItemOptionsSheetV2(item: _burger())),
    ));
    await t.pumpAndSettle();

    expect(find.text('Required'), findsWidgets); // شارة المطلوب + شارة المجموعة
    expect(find.text('Choose one'), findsOneWidget); // تلميح المجموعة
    expect(find.text('Total'), findsOneWidget); // الإجمالي فوق
    expect(find.text('Base 60 EGP'), findsOneWidget);
    expect(find.text('Choose Size first'), findsOneWidget); // الزرار المقفول
    expect(find.text('Optional'), findsWidgets); // شارة الإضافات
    expect(find.text('Adds'), findsOneWidget); // «تزوّد»

    // مفيش أي نص عربي ثابت في الشيت
    for (final ar in ['مطلوب', 'الإجمالي', 'إلزامي', 'اختاري', 'اختياري', 'تزوّد', 'الأساس']) {
      expect(find.text(ar), findsNothing, reason: 'نص عربي متسرب: $ar');
    }

    // اختيار الحجم بيفعّل الزرار والسعر بلاحقة العملة الإنجليزية
    await t.tap(find.text('Large'));
    await t.pumpAndSettle();
    expect(find.text('Add to cart · 105 EGP'), findsOneWidget);
  });

  testWidgets('عربي: النصوص زي ما هي والسعر بالجنيه', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Scaffold(body: ItemOptionsSheetV2(item: _burger())),
    ));
    await t.pumpAndSettle();
    expect(find.text('مطلوب'), findsOneWidget);
    expect(find.text('الأساس 60 ج'), findsOneWidget);
    await t.tap(find.text('Large'));
    await t.pumpAndSettle();
    expect(find.text('أضف للسلة · 105 ج'), findsOneWidget);
  });
}
