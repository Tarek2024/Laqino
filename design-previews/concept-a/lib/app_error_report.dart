import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_version.dart';
import 'flavor.dart';
import 'i18n.dart';
import 'live.dart';

/// تقرير خطأ واحد جاهز للإرسال للسيرفر.
///
/// العقد (السيرفر، d598f27): POST /api/app/error بدون تسجيل دخول، JSON:
///   message (إلزامي ≤500)، stack (≤4000)، screen (≤200)، kind (≤60، مثل
///   StateError)، app_version (مثل 1.0.0+39)، region_id (رقم اختياري).
///   رد 201 {"ok":true,"id":n}. السيرفر 30 إرسال/ساعة/IP وبعدها 429.
///
/// قواعد التطبيق:
/// - مفيش بيانات حساسة: التوكنات وكلمات السر والإيميلات والتليفونات بتتشال.
/// - نفس الخطأ في نفس الجلسة مايتكررش (dedupe في الذاكرة).
/// - حاجز معدّل محلي كمان، عشان ما نضربش 429 ولا نزعّل السيرفر.
/// - بيفشل بصمت: مفيش throw، ومفيش أي أثر على المستخدم.
class AppErrorReport {
  final String kind;
  final String message;
  final String stack;
  final String screen;
  final String appVersion;
  final int? regionId;

  const AppErrorReport({
    required this.kind,
    required this.message,
    required this.stack,
    required this.screen,
    this.appVersion = kAppVersion,
    this.regionId,
  });

  Map<String, dynamic> toJson() => {
        'message': message,
        'stack': stack,
        'screen': screen,
        'kind': kind,
        'app_version': appVersion,
        if (regionId != null) 'region_id': regionId,
      };
}

/// حدود العقد.
const int kErrorMsgMax = 500;
const int kErrorStackMax = 4000;
const int kErrorScreenMax = 200;
const int kErrorKindMax = 60;
const int kErrorStackLines = 12;

/// حاجز محلي: أقصى تقريرين في الدقيقة، و20 في الساعة (السيرفر 30/ساعة/IP).
const int kErrorPerMinute = 2;
const int kErrorPerHour = 20;
const Duration kErrorSameWindow = Duration(minutes: 10);

/// آخر مسار مفتوح — الشاشة اللي التقرير بيقول عليها.
class RouteTracker extends NavigatorObserver {
  RouteTracker._();
  static final RouteTracker instance = RouteTracker._();

  static String _current = '';

  static String get current => _current;

  /// للاختبارات ومن خارج الـnavigator.
  static void debugSetCurrent(String route) => _current = route;

  static void _set(Route<dynamic>? r) {
    final n = r?.settings.name;
    if (n != null && n.isNotEmpty) _current = n;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _set(newRoute);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _set(previousRoute);
}

/// تنظيف نص الخطأ من أي حاجة ممكن تكون حساسة.
String sanitizeErrorText(String input) {
  var s = input;
  // توكنات/جلسات/كلمات سر في نص الرسالة
  s = s.replaceAll(
      RegExp(r'(bearer\s+)[A-Za-z0-9._\-]+', caseSensitive: false),
      r'$1[redacted]');
  s = s.replaceAll(
      RegExp(r'((?:token|password|pass|secret|otp)\s*[=:]\s*)\S+',
          caseSensitive: false),
      r'$1[redacted]');
  // إيميلات
  s = s.replaceAll(RegExp(r'[\w.+\-]+@[\w\-]+\.[\w\-]+'), '[email]');
  // أرقام طويلة (تليفونات / أكواد)
  s = s.replaceAll(RegExp(r'\+?\d{7,}'), '[number]');
  // مسافات زيادة
  s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return s;
}

String _cut(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// تقرير جاهز من خطأ حقيقي.
AppErrorReport buildAppErrorReport(Object error, StackTrace? stack,
    {String screen = '', int? regionId}) {
  final rawStack = (stack ?? StackTrace.empty).toString();
  final lines = rawStack.split('\n').take(kErrorStackLines).join('\n');
  final route = RouteTracker.current;
  final s = screen.isEmpty ? (route.isEmpty ? 'unknown' : route) : screen;
  return AppErrorReport(
    kind: _cut(sanitizeErrorText(error.runtimeType.toString()), kErrorKindMax),
    message: _cut(sanitizeErrorText('$error'), kErrorMsgMax),
    stack: _cut(sanitizeErrorText(lines), kErrorStackMax),
    screen: _cut(sanitizeErrorText(s), kErrorScreenMax),
    regionId: regionId,
  );
}

/// بصمة الخطأ للـdedupe داخل الجلسة.
String errorFingerprint(AppErrorReport r) =>
    '${r.kind}|${r.screen}|${r.message}';

const _kCount = 'app_error_count_v1';
const _kWindowStart = 'app_error_window_v1';
const _kMinCount = 'app_error_min_count_v1';
const _kMinStart = 'app_error_min_start_v1';

/// حاجز المعدّل: بيرجّع true لو التقرير مسموح يتبعت دلوقتي.
Future<bool> allowErrorReport(AppErrorReport r, {DateTime? now}) async {
  final t = now ?? DateTime.now();
  try {
    final p = await SharedPreferences.getInstance();
    // الدقيقة
    final minStart = DateTime.tryParse(p.getString(_kMinStart) ?? '');
    var minCount = p.getInt(_kMinCount) ?? 0;
    if (minStart == null || t.difference(minStart) >= const Duration(minutes: 1)) {
      minCount = 0;
      await p.setString(_kMinStart, t.toIso8601String());
    }
    if (minCount >= kErrorPerMinute) return false;
    // الساعة
    final start = DateTime.tryParse(p.getString(_kWindowStart) ?? '');
    var count = p.getInt(_kCount) ?? 0;
    if (start == null || t.difference(start) >= const Duration(hours: 1)) {
      count = 0;
      await p.setString(_kWindowStart, t.toIso8601String());
    }
    if (count >= kErrorPerHour) return false;
    await p.setInt(_kMinCount, minCount + 1);
    await p.setInt(_kCount, count + 1);
    return true;
  } catch (_) {
    // أي مشكلة في الحاجز نفسه مش سبب نضيّع التقرير.
    return true;
  }
}

/// الأخطاء اللي اتبعتت في الجلسة دي (نفس الخطأ مايتكررش).
final Set<String> _sentThisSession = <String>{};

/// نقطة الإرسال. تتستبدل في التستات عشان نتأكد من التكرار والحاجز من غير
/// شبكة حقيقية.
Future<void> Function(Map<String, dynamic> body) errorSender = postAppError;

/// للاختبارات: تصفير حالة الجلسة.
void debugResetErrorSession() => _sentThisSession.clear();

/// إرسال التقرير. بيفشل بصمت دايمًا: مفيش throw ومفيش انتظار للعميل.
///
/// بيروح على عميل من غير توكن: المسار عام على السيرفر، والتقرير مش محتاج
/// جلسة — وكمان ما بنبعتش توكن حد لمسار مش محتاجه.
Future<void> postAppError(Map<String, dynamic> body) async {
  try {
    final c = api.LaqinoApi(base: live.baseUrl);
    await c.raw('POST', '/app/error', body);
  } catch (_) {
    // السيرفر واقع أو الشبكة مقطوعة: التقرير المحلي موجود أصلًا.
  }
}

/// المسار الكامل: يبني التقرير، يشيل التكرار، يحترم الحاجز، ويبعت بهدوء.
Future<void> captureAppError(Object error, StackTrace? stack,
    {String screen = ''}) async {
  try {
    final r = buildAppErrorReport(error, stack,
        screen: screen, regionId: live.activeRegionId);
    final fp = errorFingerprint(r);
    if (!_sentThisSession.add(fp)) return;
    if (!await allowErrorReport(r)) return;
    await errorSender(r.toJson());
  } catch (_) {}
}
