// نصوص بتتحسب في build الأب وبتتبعت كخاصية (hintText/labelText/tooltip):
// لازم الـbuild ده يبقى dependent على النطاق، وإلا بتفضل بلغة قديمة بعد التبديل.
//
//   flutter test test/lang_scope_props_test.dart
import 'dart:io';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/page.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/search_live.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

final _ar = RegExp(r'[\u0600-\u06FF]');

Widget _app(Widget home) => AppLangScope(
      settings: AppSettings.instance,
      child: AnimatedBuilder(
        animation: AppSettings.instance,
        builder: (context, _) => MaterialApp(
          locale: AppSettings.instance.locale,
          theme: AppTheme.build(lightPalette),
          builder: (context, child) => Directionality(
              textDirection: AppSettings.instance.direction, child: child!),
          home: home,
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  testWidgets('شاشة البحث مفتوحة: الـhintText بيتقلب مع اللغة', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(const SearchLivePage()));
    await t.pump(const Duration(milliseconds: 200));

    String? hint() {
      final tf = t.widgetList<m.TextField>(find.byType(m.TextField)).first;
      return tf.decoration?.hintText;
    }

    expect(hint(), isNotNull);
    expect(_ar.hasMatch(hint()!), isTrue, reason: 'البداية عربي: ${hint()}');
    await AppSettings.instance.setLang(AppLang.en);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(_ar.hasMatch(hint()!), isFalse,
        reason: 'الـhintText فضل عربي بعد التبديل: ${hint()}');
  });

  testWidgets('زرار الرجوع: التولتيب بيتقلب والشاشة مفتوحة', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    await t.pumpWidget(_app(const m.Scaffold(body: m.Center(child: DarkBackButton()))));
    await t.pump(const Duration(milliseconds: 100));

    String? tip() {
      for (final x in t.widgetList<m.IconButton>(find.byType(m.IconButton))) {
        if (x.tooltip != null) return x.tooltip;
      }
      return null;
    }

    final before = tip();
    expect(before, isNotNull, reason: 'مفيش تولتيب على زرار الرجوع');
    expect(_ar.hasMatch(before!), isTrue, reason: 'قبل: $before');
    await AppSettings.instance.setLang(AppLang.en);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final after = tip();
    expect(after, isNotNull);
    expect(_ar.hasMatch(after!), isFalse, reason: 'التولتيب فضل عربي: $after');
  });

  test('حارس: كل hintText/labelText/tooltip مترجم لازم الـbuild بتاعه يقرا النطاق', () {
    // أي خاصية نصية مش بترندرها Text بتاعتنا: لازم قيمتها تتحسب في build
    // dependent على النطاق. (label/title/text/message كمان: بتتمرر لودجت
    // بيحسبها في build الأب.)
    final propRe = RegExp(
        r'(^|[\s,(])(hintText|labelText|helperText|errorText|semanticLabel|semanticsLabel|tooltip|label|title|text|message)\s*:');
    const allow = <String>{}; // مفيش استثناءات مدفونة في التست
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final rel = f.path;
      if (allow.contains(rel)) continue;
      final lines = f.readAsLinesSync();
      // حدود كل build بالتوازن الحسابي مش بس السطر
      final builds = <List<int>>[]; // [startLine, endLine]
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].contains('Widget build(BuildContext context)')) continue;
        var depth = 0;
        var seen = false;
        var end = i;
        for (var j = i; j < lines.length; j++) {
          for (final ch in lines[j].split('')) {
            if (ch == '{') {
              depth++;
              seen = true;
            } else if (ch == '}') {
              depth--;
            }
          }
          if (seen && depth <= 0) {
            end = j;
            break;
          }
        }
        builds.add([i, end]);
      }
      final classes = <List<int>>[]; // [startLine, endLine] لكل class
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].startsWith('class ')) continue;
        var depth = 0;
        var seen = false;
        var end = lines.length - 1;
        for (var j = i; j < lines.length; j++) {
          for (final ch in lines[j].split('')) {
            if (ch == '{') {
              depth++;
              seen = true;
            } else if (ch == '}') {
              depth--;
            }
          }
          if (seen && depth <= 0) {
            end = j;
            break;
          }
        }
        classes.add([i, end]);
      }

      List<int>? enclosing(List<List<int>> rs, int i) {
        for (final r in rs) {
          if (i >= r[0] && i <= r[1]) return r;
        }
        return null;
      }

      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        // trArgs: الناتج نص مركّب مش مفتاح قاموس، فإعادة الترجمة في ui.Text
        // مش هتلحقه — لازم الـbuild نفسه يبقى dependent.
        final isComposite = l.contains('trArgs(');
        if (!propRe.hasMatch(l) && !isComposite) continue;
        if (!isComposite && !l.contains('tr(') && !l.contains('trArgs(')) continue;
        final b = enclosing(builds, i);
        if (b != null) {
          if (!lines.sublist(b[0], b[1] + 1).join('\n').contains('AppLangScope.of(')) {
            bad.add('$rel:${i + 1} (build مش dependent)');
          }
          continue;
        }
        // جوه helper method: الـbuild بتاع نفس الـclass هو اللي بيستدعيه
        final c = enclosing(classes, i);
        if (c == null) continue; // دالة top-level: بتتنفذ وقت البناء (زي priceText)
        final classBuilds =
            builds.where((x) => x[0] >= c[0] && x[1] <= c[1]).toList();
        if (classBuilds.isEmpty) continue; // مفيش build في الكلاس (dialog widget)
        final ok = classBuilds.any((x) =>
            lines.sublist(x[0], x[1] + 1).join('\n').contains('AppLangScope.of('));
        if (!ok) bad.add('$rel:${i + 1} (build الكلاس مش dependent)');
      }
    }
    expect(bad, isEmpty, reason: 'مواضع محتاجة dependency:\n${bad.join('\n')}');
  });
}
