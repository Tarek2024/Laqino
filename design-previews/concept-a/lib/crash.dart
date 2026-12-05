import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_error_report.dart';
import 'i18n.dart';

/// تقرير الأخطاء على الجهاز: مفيش سيرفر بيتسجّل عليه، فبنحفظ آخر الأخطاء
/// محليًا (SharedPreferences) والعميل بيشوفها في «تقرير مشكلة» وينسخها
/// ويبعتها للدعم.
class CrashLog {
  static const _key = 'crash_log_v1';
  static const _max = 20;

  static Future<List<String>> read() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getStringList(_key) ?? const [];
    } catch (_) {
      return const [];
    }
  }

  static Future<void> record(Object error, StackTrace? stack,
      {String where = ''}) async {
    final now = DateTime.now().toIso8601String();
    final st = (stack ?? StackTrace.empty)
        .toString()
        .split('\n')
        .take(6)
        .join('\n');
    final entry = '[$now]${where.isEmpty ? '' : ' $where'}: $error\n$st';
    try {
      final p = await SharedPreferences.getInstance();
      final list = p.getStringList(_key) ?? <String>[];
      list.insert(0, entry);
      if (list.length > _max) list.removeRange(_max, list.length);
      await p.setStringList(_key, list);
    } catch (_) {}
    // ونفس الخطأ بيتبعت للسيرفر مرة واحدة في الجلسة (POST /api/app/error)،
    // بصمت ومن غير ما يعطّل التطبيق.
    unawaited(captureAppError(error, stack));
  }

  static Future<void> clear() async {
    try {
      (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {}
  }
}

/// تركيب معالجات الأخطاء العامة. لازم تتنادى جوه الـzone بتاع main.
void installErrorHandlers() {
  FlutterError.onError = (details) {
    CrashLog.record(details.exception, details.stack, where: 'flutter');
    if (kDebugMode) FlutterError.presentError(details);
  };
  // أخطاء async اللي مفيش حد بيمسكها: تتسجل والتطبيق يفضل شغال.
  PlatformDispatcher.instance.onError = (error, stack) {
    CrashLog.record(error, stack, where: 'async');
    return true;
  };
  // بدل المربع الرمادي/الأبيض في release: شاشة بتقول للعميل يعمل إيه.
  ErrorWidget.builder = (details) => AppErrorBox(detail: '${details.exception}');
}

/// شاشة الخطأ اللي بتظهر مكان الويدجت اللي وقع — من غير أي اعتماد على
/// الثيم أو على شجرة الويدجتس اللي حوالين الخطأ.
class AppErrorBox extends StatelessWidget {
  const AppErrorBox({super.key, required this.detail});

  final String detail;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        color: const Color(0xFF0B1B33),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline,
                  color: Color(0xFFFF8A3D), size: 42),
              const SizedBox(height: 14),
              Text(
                tr('حصل خطأ في الشاشة دي'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    decoration: TextDecoration.none),
              ),
              const SizedBox(height: 8),
              Text(
                tr('ارجع للشاشة اللي قبلها وجرّب تاني. لو اتكرر، ابعتلنا تقرير من حسابي ← تقرير مشكلة.'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    height: 1.5,
                    decoration: TextDecoration.none),
              ),
              const SizedBox(height: 14),
              Text(
                detail,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white38,
                    fontSize: 11,
                    decoration: TextDecoration.none),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
