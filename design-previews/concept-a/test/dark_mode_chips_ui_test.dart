// الدارك: الشيبس الزرقاء ما بقتش بيضاء ثابتة، شيب «مميز» تباينه كفاية، وكارت النيفي له حافة. اللايت ما اتغيرش.
//   flutter test test/dark_mode_chips_ui_test.dart
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/screens/navy_hero.dart';

double lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

double contrast(Color a, Color b) {
  final l1 = lum(a), l2 = lum(b);
  final hi = l1 > l2 ? l1 : l2, lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  tearDown(() => AppColors.use(lightPalette));

  test('الدارك: الشيب الأزرق غامق ونصه فاتح بتباين كافي', () {
    AppColors.use(darkPalette);
    expect(AppColors.blueSoft, isNot(const Color(0xFFEEF3FF)));
    expect(lum(AppColors.blueSoft), lessThan(0.1));
    expect(contrast(AppColors.onBlueSoft, AppColors.blueSoft), greaterThan(4.5));
  });

  test('اللايت: الشيب الأزرق زي ما كان', () {
    AppColors.use(lightPalette);
    expect(AppColors.blueSoft, const Color(0xFFEEF3FF));
    expect(AppColors.onBlueSoft, BrandColors.navy2);
  });

  test('شيب مميز: نص كحلي على ذهبي بتباين أعلى من 4.5 (الأبيض كان ~2:1)', () {
    expect(contrast(AppColors.onGold, AppColors.gold), greaterThan(4.5));
    expect(contrast(Colors.white, AppColors.gold), lessThan(3));
  });

  testWidgets('كارت النيفي: حافة في الدارك بس', (t) async {
    Future<bool> hasBorder() async {
      await t.pumpWidget(MaterialApp(key: UniqueKey(), home: const Scaffold(body: NavyHero(title: 'ت', subtitle: 'س'))));
      await t.pump();
      return t.widgetList<Container>(find.byType(Container)).any((c) {
        final d = c.decoration;
        return d is BoxDecoration && d.gradient != null && d.border != null;
      });
    }
    AppColors.use(lightPalette);
    expect(await hasBorder(), false);
    AppColors.use(darkPalette);
    expect(await hasBorder(), true);
  });
}
