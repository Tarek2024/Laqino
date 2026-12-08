// اختبار اتجاه السهم المرسوم فعليًا (بالبكسل) في العربي والإنجليزي.
//
// ليه مش بنكتفي بنوع الأيقونة؟ لأن شيفرونات Material معلّمة بـ
// matchTextDirection، يعني الـ framework بيقلبها لوحده في RTL. فلو حد قلبها
// بإيده كمان، بتتقلب مرتين وترجع غلط — وده اللي حصل فعلًا في أول محاولة.
// الاختبار ده بيرسم السهم ويقارنه بصورة مرجعية لسهم شمال وصورة سهم يمين.
//
//   flutter test test/chevron_direction_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/ui.dart' show BackChevron, ForwardChevron;
import 'icon_font.dart';

class _Shot {
  final Uint8List px;
  final int w, h;
  const _Shot(this.px, this.w, this.h);
}

/// بيرسم أي widget في مربع 64×64 بخلفية بيضا ويرجّع البكسلات.
Future<_Shot> _render(WidgetTester t, Widget child, TextDirection dir) async {
  final key = GlobalKey();
  await t.pumpWidget(MaterialApp(
    home: Directionality(
      textDirection: dir,
      child: Container(
        color: const Color(0xFFFFFFFF),
        alignment: Alignment.center,
        child: RepaintBoundary(
          key: key,
          child: Container(
            width: 64,
            height: 64,
            color: const Color(0xFFFFFFFF),
            alignment: Alignment.center,
            child: child,
          ),
        ),
      ),
    ),
  ));
  late _Shot shot;
  await t.runAsync(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage();
    final d = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    shot = _Shot(d!.buffer.asUint8List(), img.width, img.height);
  });
  return shot;
}

int _diff(_Shot a, _Shot b) {
  if (a.w != b.w || a.h != b.h) return 1 << 30;
  var n = 0;
  for (var i = 0; i < a.px.length; i += 4) {
    final d = (a.px[i] - b.px[i]).abs() +
        (a.px[i + 1] - b.px[i + 1]).abs() +
        (a.px[i + 2] - b.px[i + 2]).abs();
    if (d > 30) n++;
  }
  return n;
}

/// 'left' أو 'right' حسب أقرب صورة مرجعية (السهم المرسوم فعلًا).
Future<String> _side(WidgetTester t, Widget arrow, TextDirection dir,
    {bool outlined = false, IconData? refLeftIcon, IconData? refRightIcon}) async {
  final refLeft = await _render(
      t,
      Icon(refLeftIcon ??
          (outlined ? Icons.chevron_left_outlined : Icons.chevron_left),
          size: 48),
      TextDirection.ltr);
  final refRight = await _render(
      t,
      Icon(refRightIcon ??
          (outlined ? Icons.chevron_right_outlined : Icons.chevron_right),
          size: 48),
      TextDirection.ltr);
  final cand = await _render(t, arrow, dir);
  final dl = _diff(cand, refLeft), dr = _diff(cand, refRight);
  expect(dl < refLeft.px.length && dr < refRight.px.length, isTrue,
      reason: 'السهم مرسومش خالص (فرق $dl/$dr)');
  return dl < dr ? 'left' : 'right';
}

void main() {
  setUpAll(loadMaterialIcons);

  group('مسار خط الأيقونات', () {
    test('بييجي من FLUTTER_ROOT وبيفشل صريح لو الخط مش موجود', () {
      expect(
          () => iconFontPath(
              env: const {'FLUTTER_ROOT': '/nonexistent'},
              dartExe: '/nonexistent/bin/cache/dart-sdk/bin/dart'),
          throwsStateError);
      final p = iconFontPath();
      expect(p, endsWith('MaterialIcons-Regular.otf'));
      expect(File(p).existsSync(), isTrue, reason: 'الخط مش موجود في $p');
    });
  });

  group('اتجاه السهم المرسوم', () {
    testWidgets('تقدّم: شمال في العربي ويمين في الإنجليزي', (t) async {
      expect(
          await _side(t, const ForwardChevron(size: 48), TextDirection.rtl),
          'left');
      expect(
          await _side(t, const ForwardChevron(size: 48), TextDirection.ltr),
          'right');
      expect(
          await _side(
              t, const ForwardChevron(size: 48, outlined: true),
              TextDirection.rtl,
              outlined: true),
          'left');
    });

    testWidgets('رجوع: يمين في العربي وشمال في الإنجليزي', (t) async {
      // الرجوع غير المحدّد بيستخدم arrow_back_ios، فمرجع المقارنة من نفس العيلة.
      expect(
          await _side(t, const BackChevron(size: 48), TextDirection.rtl,
              refLeftIcon: Icons.arrow_back_ios,
              refRightIcon: Icons.arrow_forward_ios),
          'right');
      expect(
          await _side(t, const BackChevron(size: 48), TextDirection.ltr,
              refLeftIcon: Icons.arrow_back_ios,
              refRightIcon: Icons.arrow_forward_ios),
          'left');
      expect(
          await _side(
              t, const BackChevron(size: 48, outlined: true),
              TextDirection.rtl,
              outlined: true),
          'right');
    });
  });
}
