import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/i18n_en.dart';

/// حارس القاموس: أي نص عربي في lib/ لازم يكون له مدخل في enStrings،
/// والنصوص اللي فيها متغيرات لازم تتمرر عبر trArgs بمفتاح فيه {0}.
void main() {
  test('كل نص عربي في lib/ له مدخل في enStrings', () {
    final arabic = RegExp(r'[\u0600-\u06FF]');
    final interp = RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_]*');
    final lit = RegExp(r"'((?:[^'\\\n]|\\.)*)'");
    final missing = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    for (final f in files) {
      if (f.path.endsWith('i18n_en.dart') || f.path.endsWith('i18n.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        for (final m in lit.allMatches(line)) {
          final v = m.group(1)!;
          if (!arabic.hasMatch(v)) continue;
          if (v.length < 2) continue; // حروف مفردة زي «ل» و«ق» مش نصوص واجهة
          // أنماط regex مش نصوص واجهة
          if (v.contains(r'\') || v.contains('|') || v.contains('[') || v.contains(']')) continue;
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
    expect(missing, isEmpty,
        reason: 'أضف النصوص دي لـ lib/i18n_en.dart (واللي فيه متغيرات بمفتاح {0} ومع trArgs):\n${missing.join('\n')}');
  });
}
