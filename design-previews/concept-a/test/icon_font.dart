// تحميل خط أيقونات Material في بيئة التست.
//
// في التست مش بنستخدم خطوط التطبيق، فكل الأيقونات بتطلع مربعات فاضية. الخط
// موجود جوه Flutter SDK نفسه، وبنوصله من `FLUTTER_ROOT` (الـ tool بيصدّره)
// أو من مسار `dart` اللي التست شغال بيه. لو مالقيش الخط الاختبار بيفشل بصوت
// عالي — ممنوع أي skip صامت، عشان ما نعدّيش اختبار أيقونات على مربعات فاضية.
import 'dart:io';

import 'package:flutter/services.dart';

const _rel =
    'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';

/// بيرجّع مسار الخط أو بيرمي [StateError] لو مالقهوش.
String iconFontPath({Map<String, String>? env, String? dartExe}) {
  final e = env ?? Platform.environment;
  final exe = dartExe ?? Platform.resolvedExecutable;
  final candidates = <String>[];

  final root = e['FLUTTER_ROOT'];
  if (root != null && root.trim().isNotEmpty) {
    candidates.add('${root.trim()}/$_rel');
  }
  // <FLUTTER_ROOT>/bin/cache/dart-sdk/bin/dart  →  <FLUTTER_ROOT>
  const marker = '/bin/cache/dart-sdk';
  final i = exe.indexOf(marker);
  if (i > 0) candidates.add('${exe.substring(0, i)}/$_rel');

  for (final c in candidates) {
    if (File(c).existsSync()) return c;
  }
  throw StateError(
      'خط MaterialIcons مش موجود. ظبّط FLUTTER_ROOT على مسار Flutter SDK '
      '(أو شغّل من flutter SDK فيه الـ artifacts). بحثت في: $candidates');
}

bool _loaded = false;

/// بيحمّل الخط مرة واحدة. بيرمي لو الخط مش موجود.
Future<void> loadMaterialIcons() async {
  if (_loaded) return;
  final f = File(iconFontPath());
  final loader = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
  await loader.load();
  _loaded = true;
}
