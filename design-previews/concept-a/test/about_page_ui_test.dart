import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'package:concept_a/app_version.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/screens/about_page.dart';
import 'package:concept_a/screens/legal_web_page.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

/// «عن التطبيق»: المحتوى المنقول من النسخة القديمة، رقم الإصدار من الحزمة،
/// والروابط القانونية بتفتح جوه التطبيق.
void main() {
  const tagline = 'لاقينو حلقة وصل بتقرّب لك اللي محتاجه — منكم وليكم.';

  setUp(() {
    AppColors.use(lightPalette);
    AppSettings.instance.resetForTest();
  });

  Future<void> pump(WidgetTester t) async {
    // شاشة عالية عشان سطر الإصدار اللي تحت القايمة يتبني (ListView lazy).
    t.view.physicalSize = const Size(430, 1500);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(m.MaterialApp(home: const AboutPage()));
    await t.pumpAndSettle();
  }

  testWidgets('عربي: الشعار والوصف وأقسام الدعم والقانوني ورقم الإصدار',
      (t) async {
    PackageInfo.setMockInitialValues(
      appName: 'Laqino',
      packageName: 'com.tarekmarket.app',
      version: '1.0.0',
      buildNumber: '57',
      buildSignature: '',
    );
    await pump(t);

    expect(find.text(tagline), findsOneWidget);
    expect(find.text('واتساب لاقينو'), findsOneWidget);
    expect(find.text('Laqino100@gmail.com'), findsOneWidget);
    expect(find.text('سياسة الخصوصية'), findsOneWidget);
    expect(find.text('الشروط والأحكام'), findsOneWidget);
    expect(find.text('تواصل معنا'), findsOneWidget);
    // الرقم من الحزمة نفسها (57) مش من الثابت في الكود (51).
    expect(find.text('الإصدار 1.0.0 (57)'), findsOneWidget);
  });

  testWidgets('لو الحزمة مارجعتش رقم: بنرجع للرقم المتزامن مع pubspec',
      (t) async {
    PackageInfo.setMockInitialValues(
      appName: 'Laqino',
      packageName: 'com.tarekmarket.app',
      version: '',
      buildNumber: '',
      buildSignature: '',
    );
    await pump(t);
    final parts = kAppVersion.split('+');
    expect(find.text('الإصدار ${parts[0]} (${parts[1]})'), findsOneWidget);
  });

  testWidgets('إنجليزي: نفس المحتوى مترجم وبترتيب LTR', (t) async {
    PackageInfo.setMockInitialValues(
      appName: 'Laqino',
      packageName: 'com.tarekmarket.app',
      version: '1.0.0',
      buildNumber: '57',
      buildSignature: '',
    );
    AppSettings.instance.resetForTest(lang: AppLang.en);
    await pump(t);

    expect(find.text('Support'), findsOneWidget);
    expect(find.text('Legal'), findsOneWidget);
    expect(find.text('Laqino WhatsApp'), findsOneWidget);
    expect(find.text('Privacy policy'), findsOneWidget);
    expect(find.text('Terms and conditions'), findsOneWidget);
    expect(find.text('Contact us'), findsOneWidget);
    expect(find.text('Version 1.0.0 (57)'), findsOneWidget);
    expect(Directionality.of(t.element(find.text('Privacy policy'))),
        TextDirection.ltr);
  });

  testWidgets('الرابط القانوني بيفتح جوه التطبيق مش بره', (t) async {
    PackageInfo.setMockInitialValues(
      appName: 'Laqino',
      packageName: 'com.tarekmarket.app',
      version: '1.0.0',
      buildNumber: '57',
      buildSignature: '',
    );
    await pump(t);

    await t.tap(find.byKey(const Key('about_privacy')));
    await t.pumpAndSettle();

    expect(find.byType(LegalWebPage), findsOneWidget);
    final page = t.widget<LegalWebPage>(find.byType(LegalWebPage));
    expect(page.url, 'https://laqino.tech/privacy');
    // في الاختبار مفيش WebView فعلي: الصفحة بتعرض البديل بدل شاشة بيضا.
    expect(find.byKey(const Key('legal_web_failed')), findsOneWidget);
  });
}
