// زرار «المتابعة مع Google» كان شكلي: بيعمل snackbar وبيدخل كضيف. اتشال من
// شاشة الدخول، و«تصفح كضيف» فضل زي ما هو.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/screens/login.dart';

void main() {
  testWidgets('شاشة الدخول من غير زرار Google', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: LoginScreen(onLogin: () {}))));
    await t.pump(const Duration(milliseconds: 300));

    expect(find.text('المتابعة مع Google'), findsNothing,
        reason: 'الزرار الوهمي اتشال من نسخة الريبليز');
    expect(find.byType(GoogleGIcon), findsNothing);
    // الدخول كضيف لسه موجود
    expect(find.text('تصفح كضيف'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
