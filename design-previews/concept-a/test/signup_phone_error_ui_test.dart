// رقم من 10 أرقام كان بيترفض برسالة عامة. دلوقتي بيظهر خطأ صريح تحت الخانة،
// والخانة بترفض الحروف العربي.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/screens/login.dart';

void main() {
  testWidgets('تسجيل برقم 10 أرقام: رسالة صريحة، والحروف مش بتدخل', (t) async {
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
    await t.tap(find.text('إنشاء حساب'));
    await t.pump(const Duration(milliseconds: 300));

    final phone = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.phone);
    await t.enterText(phone, 'ابت1012345678');
    expect(t.widget<TextField>(phone).controller!.text, '1012345678',
        reason: 'الحروف العربي لازم تتفلتر');

    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.obscureText).first, 'password123');
    await t.tap(find.text('إنشاء الحساب'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('10 أرقام'), findsWidgets);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('تسجيل الدخول برقم 10 أرقام: نفس الرسالة الصريحة من غير نداء للسيرفر', (t) async {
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
    final phone = find.byWidgetPredicate(
        (w) => w is TextField && w.keyboardType == TextInputType.phone);
    await t.enterText(phone, '1012345678');
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.obscureText).first, 'password123');
    await t.tap(find.text('تسجيل الدخول').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('10 أرقام'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
