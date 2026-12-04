import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/i18n_en.dart';

/// حارس القاموس: أي نص عربي في lib/ لازم يكون له مدخل في enStrings،
/// والنصوص اللي فيها متغيرات لازم تتمرر عبر trArgs بمفتاح فيه {0}،
/// وخانات النص بتاعة Material (labelText/hintText/helperText/Tooltip/Tab/
/// Semantics) لازم تعدي من tr.
void main() {
  test('كل نص عربي في lib/ له مدخل في enStrings', () {
    final arabic = RegExp(r'[\u0600-\u06FF]');
    final interp = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
    // نص مفرد أو مزدوج الاقتباس، على سطر واحد، مع دعم الـ escape.
    final lits = [
      RegExp(r"'((?:[^'\\\n]|\\.)*)'"),
      RegExp(r'"((?:[^"\\\n]|\\.)*)"'),
    ];
    final materialSlot = RegExp(
        r'(labelText|hintText|helperText|semanticLabel)\s*:|Tooltip\(\s*message\s*:|Tab\(\s*text\s*:|Semantics\(\s*label\s*:');

    /// نصوص مش واجهة: حروف العلامة (لاقينو مقسومة) وأي نمط regex.
    const allowlist = <String>{'لا', 'ق', 'ينو'};

    final missing = <String>[];
    final untranslatedSlot = <String>[];

    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final f in files) {
      if (f.path.endsWith('i18n_en.dart') || f.path.endsWith('i18n.dart')) {
        continue;
      }
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final raw = lines[i];
        if (raw.trimLeft().startsWith('//')) continue;
        final line = _stripTrailingComment(raw);
        // سطر فيه RegExp معناه نمط مش نص واجهة.
        final isPatternLine = line.contains('RegExp(') || line.contains('Pattern(');
        if (materialSlot.hasMatch(line) &&
            arabic.hasMatch(line) &&
            !line.contains('tr(') &&
            !line.contains('trArgs(')) {
          untranslatedSlot.add('${f.path}:${i + 1}  ${line.trim()}');
        }
        for (final re in lits) for (final m in re.allMatches(line)) {
          final v = m.group(1)!;
          if (!arabic.hasMatch(v)) continue;
          if (v.length < 2) continue; // حروف مفردة (فواصل، علامة)
          if (allowlist.contains(v)) continue;
          if (isPatternLine) continue;
          if (v.contains(r'$')) {
            final key = v.replaceAll(interp, '{0}');
            if (!enStrings.containsKey(key)) {
              missing.add('${f.path}:${i + 1}  $key');
            } else if (!line.contains('trArgs')) {
              missing.add('${f.path}:${i + 1}  نص فيه متغير لازم يمر عبر trArgs: $v');
            }
            continue;
          }
          if (!enStrings.containsKey(v)) missing.add('${f.path}:${i + 1}  $v');
        }
      }
    }

    expect(untranslatedSlot, isEmpty,
        reason: 'خانات Material دي بتاخد نص خام ومش بتعدي من tr():\n${untranslatedSlot.join('\n')}');
    expect(missing, isEmpty,
        reason: 'أضف النصوص دي لـ lib/i18n_en.dart (واللي فيه متغيرات بمفتاح {0} ومع trArgs):\n${missing.join('\n')}');
  });
}

/// يشيل تعليق آخر السطر من غير ما يلمس نص جوه علامات اقتباس.
String _stripTrailingComment(String line) {
  var quote = '';
  var escaped = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (escaped) {
      escaped = false;
      continue;
    }
    if (ch == r'\') {
      escaped = true;
      continue;
    }
    if (quote.isNotEmpty) {
      if (ch == quote) quote = '';
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
      continue;
    }
    if (ch == '/' && i + 1 < line.length && line[i + 1] == '/') {
      return line.substring(0, i);
    }
  }
  return line;
}
