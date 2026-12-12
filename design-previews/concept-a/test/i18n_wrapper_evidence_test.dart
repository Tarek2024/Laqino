// دليل حسم بند ٩ (الوضع الإنجليزي): السطور اللي اتقال إنها نصوص مباشرة بره tr()
// بتترجم فعلًا، لأن Text في ui.dart بيلفّ tr()، والملفات دي بتستورد ../ui.dart.
//   flutter test test/i18n_wrapper_evidence_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/i18n_en.dart';
import 'package:concept_a/ui.dart';

void main() {
  test('السطور المذكورة: Text(...) من ui.dart + مفتاح موجود في enStrings', () {
    const sites = <String, List<int>>{
      'lib/screens/profile.dart': [49, 83, 89, 90],
      'lib/screens/market.dart': [44],
    };
    final lit = RegExp(r"Text\(\s*'([^']+)'");
    for (final e in sites.entries) {
      final src = File(e.key).readAsLinesSync();
      final all = src.join('\n');
      expect(all.contains("import '../ui.dart';"), isTrue,
          reason: '${e.key} لازم يستورد ui.dart عشان Text يبقى الملفوف');
      expect(all.contains("package:flutter/material.dart"), isFalse,
          reason: '${e.key} لو استورد material كمان يبقى Text ملتبس — مش حاصل');
      for (final n in e.value) {
        final line = src[n - 1];
        final m = lit.firstMatch(line);
        expect(m, isNotNull, reason: '${e.key}:$n  $line');
        final ar = m!.group(1)!;
        final en = enStrings[ar];
        expect(en, isNotNull, reason: 'مفيش مفتاح لـ«$ar» في enStrings');
        expect(en, isNot(ar), reason: 'الترجمة فاضية/زي العربي لـ«$ar»');
      }
    }
  });

  testWidgets('Text من ui.dart بيرسم الإنجليزي في وضع en', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.en);
    expect(AppSettings.instance.isArabic, isFalse);
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: Column(children: [
      Text('اللغة'),
      Text('تغيير كلمة السر'),
      Text('إلغاء'),
      Text('تغيير'),
      Text('مميز'),
    ]))));
    for (final en in ['Language', 'Change password', 'Cancel', 'Change', 'Featured']) {
      expect(find.text(en), findsOneWidget, reason: 'المفروض يظهر «$en»');
    }
    for (final ar in ['اللغة', 'تغيير كلمة السر', 'إلغاء', 'تغيير', 'مميز']) {
      expect(find.text(ar), findsNothing, reason: '«$ar» عربي اتسرّب في وضع en');
    }
  });
}
