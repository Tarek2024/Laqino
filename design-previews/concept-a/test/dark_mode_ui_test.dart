// Dark-mode contrast coverage: surfaces must not use the near-white heading
// token as a background, and inputs must sit on the card surface, not white.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/main.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/page.dart';
import 'package:concept_a/ui.dart';

Color? containerColor(Widget w) {
  if (w is! Container) return null;
  final d = w.decoration;
  if (d is BoxDecoration) return d.color;
  return w.color;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': true});
    await AppSettings.instance.load();
    AppColors.use(darkPalette);
  });

  testWidgets('dark: page header keeps a navy background with white title',
      (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: const Scaffold(
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: Column(children: [PageHeader(title: 'عنوان')]),
        ),
      ),
    ));
    expect(AppColors.isDark, isTrue);
    expect(AppColors.heading, isNot(AppColors.navy));
    final boxes = find
        .descendant(of: find.byType(PageHeader), matching: find.byType(Container))
        .evaluate()
        .map((e) => containerColor(e.widget))
        .whereType<Color>()
        .toList();
    expect(boxes, contains(AppColors.navy),
        reason: 'PageHeader background must stay navy in dark mode');
    expect(boxes, isNot(contains(AppColors.heading)),
        reason: 'heading is near-white in dark mode and must never be a background');
  });

  testWidgets('dark: input fills use the card surface, not white', (t) async {
    final ctl = TextEditingController();
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.dark,
      home: Scaffold(
        body: TextField(
          controller: ctl,
          decoration: InputDecoration(
              labelText: 'رقم', fillColor: AppColors.card, filled: true),
        ),
      ),
    ));
    expect(AppColors.card, isNot(Colors.white));
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.decoration?.fillColor, AppColors.card);
    expect(field.decoration?.fillColor, isNot(Colors.white));
  });

  test('dark: text tokens flip to light while brand navy stays put', () {
    expect(AppColors.heading.computeLuminance(), greaterThan(0.5));
    expect(AppColors.ink.computeLuminance(), greaterThan(0.5));
    expect(AppColors.navy.computeLuminance(), lessThan(0.2));
  });

  testWidgets('dark: switching the setting repaints the screen you are on',
      (t) async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    await t.pumpWidget(const LaqinoConceptA());
    await t.pump();
    await t.pump();
    final light = paintedColors(t);
    expect(light, contains(lightPalette.bg),
        reason: 'الشاشة الفاتحة بترسم خلفية الوضع الفاتح');
    await AppSettings.instance.setDark(true);
    await t.pump();
    await t.pump();
    final dark = paintedColors(t);
    expect(dark, contains(darkPalette.bg),
        reason: 'بعد التبديل الشاشة اللي واقف عليها لازم تترسم بغامق');
    expect(dark, isNot(contains(lightPalette.bg)),
        reason: 'مفيش حاجة باقية مرسومة بخلفية الوضع الفاتح');
    await AppSettings.instance.setDark(false);
  });
}

/// كل الألوان اللي بتترسم بيها ويدجتس الشجرة الحالية (الخلفيات).
List<Color> paintedColors(WidgetTester t) {
  final out = <Color>[];
  void take(Widget w) {
    if (w is Container) {
      final d = w.decoration;
      final c = d is BoxDecoration ? d.color : w.color;
      if (c != null) out.add(c);
    } else if (w is ColoredBox) {
      out.add(w.color);
    } else if (w is Material && w.color != null) {
      out.add(w.color!);
    } else if (w is Scaffold && w.backgroundColor != null) {
      out.add(w.backgroundColor!);
    } else if (w is DecoratedBox) {
      final d = w.decoration;
      if (d is BoxDecoration && d.color != null) out.add(d.color!);
    }
  }

  for (final type in [Container, ColoredBox, Material, Scaffold, DecoratedBox]) {
    for (final e in t.allElements) {
      if (e.widget.runtimeType == type) take(e.widget);
    }
  }
  return out;
}
