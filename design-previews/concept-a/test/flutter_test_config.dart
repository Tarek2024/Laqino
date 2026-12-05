// تسامح بسيط في مقارنة الجولدنز: شاشات التوصيل فيها قيم حية (عدّاد ثواني،
// «منذ كذا دقيقة»، أرقام طلبات بتزيد مع كل تشغيلة) فالفروق تحت 0.5% بتبقى
// انحراف بيانات مش تغيير تصميم. فوق 0.5% الفشل يفضل فشلًا.
// الكومبيريتور بيلفّ على الكومبيريتور الأصلي بدل ما يبني basedir من جديد،
// فتظل مسارات الجولدنز تتحل بنفس قاعدة فلاتر الأصلية.
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/net_image.dart';

class _TolerantComparator extends GoldenFileComparator {
  _TolerantComparator(this._delegate);
  final GoldenFileComparator _delegate;
  static const _kTolerance = 0.005; // 0.5%

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    if (_delegate is! LocalFileComparator) {
      return _delegate.compare(imageBytes, golden);
    }
    final goldenBytes = await (_delegate as LocalFileComparator).getGoldenBytes(golden);
    final result = await GoldenFileComparator.compareLists(imageBytes, goldenBytes);
    if (!result.passed && result.diffPercent <= _kTolerance) {
      debugPrint('golden drift tolerated: $golden (${(result.diffPercent * 100).toStringAsFixed(2)}%)');
      return true;
    }
    if (!result.passed) {
      debugPrint('golden FAILED beyond tolerance: $golden (${(result.diffPercent * 100).toStringAsFixed(2)}%)');
    }
    return result.passed;
  }

  @override
  Future<void> update(Uri golden, Uint8List imageBytes) => _delegate.update(golden, imageBytes);

  @override
  Uri getTestUri(Uri key, int? version) => _delegate.getTestUri(key, version);
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  goldenFileComparator = _TolerantComparator(goldenFileComparator);
  // كاش الصور على الدسك بيحتاج path_provider/sqflite (مش موجودين في التست):
  // بنرجّع NetworkImage العادي، فالتستات بتشتغل زي الأول.
  netImageDiskCache = false;
  await testMain();
}
