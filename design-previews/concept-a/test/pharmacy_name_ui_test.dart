// اسم الصيدلية كامل في شريط «صيدليات قريبة»: سطرين بخط أصغر، مش سطر واحد
// مقصوص بـ«...». (شكوى المالك: الاسم كان بيتقص في قسم الصحة.)
//   flutter test test/pharmacy_name_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/screens/med_sections.dart';

const longName = 'صيدلية الشفاء والعناية المركزة فرع الهرم الرئيسي';

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl, child: Scaffold(body: Center(child: w))),
    );

void main() {
  testWidgets('اسم الصيدلية الطويل بيتعرض على سطرين من غير قص', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 800);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    // نفس ارتفاع شريط «صيدليات قريبة» في قسم الصحة.
    await t.pumpWidget(host(SizedBox(
      height: 196,
      width: 150,
      child: const PharmacyChip(name: longName, addr: 'الهرم — الجيزة', open: true),
    )));
    // pumpAndSettle مش pump واحدة: أول pump بيبني MaterialApp وانتقال المسار
    // لسه شغال، فالتست كان بينتهي والحركة شغالة ويرمي «An animation is still
    // running after the widget tree was disposed» (فشل هارنس مش تأكيد).
    await t.pumpAndSettle();

    expect(t.takeException(), isNull, reason: 'مفيش overflow في الكارت');
    final text = t.widget<Text>(find.text(longName));
    expect(text.maxLines, 2, reason: 'الاسم على سطرين');
    expect(text.overflow, TextOverflow.ellipsis);

    // قياس فعلي: النص جوّه الكارت بمسافة من فوق ومن تحت — مش بس إن مفيش
    // تحذير overflow (الحروف كانت بتتقص من فوق).
    final card = t.getRect(find.byKey(const Key('pharmacy_chip_card')));
    final nameRect = t.getRect(find.text(longName));
    expect(nameRect.top, greaterThanOrEqualTo(card.top + 4),
        reason: 'padding فوق الاسم، أعلى الحروف مش على الحد');
    expect(nameRect.bottom, lessThanOrEqualTo(card.bottom - 4),
        reason: 'الاسم كله جوّه الكارت');
    expect(nameRect.height, greaterThan(20), reason: 'سطرين مش سطر مضغوط');

    // نسيب الشجرة تتفك والحركة تخلص قبل نهاية التست.
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
  });
}
