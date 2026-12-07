import 'dart:convert';

import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

import 'app_version.dart';
import 'i18n.dart';
import 'live.dart';

/// سطر واحد في لوج أسباب الفشل — نفس عقد الكتالوج (7 ديسمبر 2026):
///   ts, code, http_status, method, endpoint, user_id, role, region_id,
///   request_id, message_ar, stack_hash
///
/// - بيتسجل **محليًا** أولًا (SharedPreferences) فالسبب ما يضيعش لو النت قطع.
/// - بعد كده بيتبعت للسيرفر على نفس عقد تقرير الخطأ الموجود
///   (POST /api/app/error: kind/screen/message/region_id/app_version) — مفيش
///   تغيير في السيرفر: الكود بيروح في kind، والـendpoint في screen، وباقي
///   الحقول في message كنص منظم.
/// - اللي ما اتبعتش بيفضل في الطابور ويتقال تاني (على كل تسجيل جديد وعلى
///   إقلاع التطبيق).
/// - التجميع بالـcode + endpoint، مش بالنص العربي.
class AppCause {
  final String code;
  final String messageAr;
  final int httpStatus;
  final String method;
  final String endpoint;
  final int? userId;
  final String? role;
  final int? regionId;
  final String? requestId;
  final String stackHash;
  final int ts;

  const AppCause({
    required this.code,
    required this.messageAr,
    this.httpStatus = 0,
    this.method = '',
    this.endpoint = '',
    this.userId,
    this.role,
    this.regionId,
    this.requestId,
    this.stackHash = '',
    required this.ts,
  });

  Map<String, dynamic> toJson() => {
        'ts': ts,
        'code': code,
        'http_status': httpStatus,
        'method': method,
        'endpoint': endpoint,
        if (userId != null) 'user_id': userId,
        if (role != null) 'role': role,
        if (regionId != null) 'region_id': regionId,
        if (requestId != null) 'request_id': requestId,
        'message_ar': messageAr,
        'stack_hash': stackHash,
      };

  factory AppCause.fromJson(Map j) => AppCause(
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        code: '${j['code'] ?? ''}',
        httpStatus: (j['http_status'] as num?)?.toInt() ?? 0,
        method: '${j['method'] ?? ''}',
        endpoint: '${j['endpoint'] ?? ''}',
        userId: (j['user_id'] as num?)?.toInt(),
        role: j['role'] == null ? null : '${j['role']}',
        regionId: (j['region_id'] as num?)?.toInt(),
        requestId: j['request_id'] == null ? null : '${j['request_id']}',
        messageAr: '${j['message_ar'] ?? ''}',
        stackHash: '${j['stack_hash'] ?? ''}',
      );

  /// نفس عقد السيرفر في /api/app/error (بدون أي تغيير على السيرفر).
  Map<String, dynamic> toServerBody() {
    final detail = StringBuffer('code=$code; http=$httpStatus');
    detail.write('; method=$method; endpoint=$endpoint');
    if (requestId != null && requestId!.isNotEmpty) {
      detail.write('; request_id=$requestId');
    }
    if (role != null && role!.isNotEmpty) detail.write('; role=$role');
    detail.write('; ts=$ts; stack_hash=$stackHash; msg_ar=$messageAr');
    return {
      'kind': _clip(code, 60),
      'screen': _clip(endpoint, 200),
      'message': _clip(detail.toString(), 500),
      'stack': _clip(stackHash, 4000),
      'app_version': kAppVersion,
      if (regionId != null) 'region_id': regionId,
    };
  }

  static String _clip(String s, int max) =>
      s.length <= max ? s : s.substring(0, max);
}

/// طابور محلي + إرسال. كله best-effort: مفيش throw بيطلع للمستخدم.
class AppCauseLog {
  static const String _kQueue = 'app_cause_queue_v1';
  static const int maxQueue = 50;

  /// حقن الإرسال في الاختبارات (افتراضيًا بيروح للسيرفر).
  static Future<bool> Function(AppCause c)? poster;

  static final List<AppCause> _memory = <AppCause>[];

  /// آخر السطور المسجلة في الجلسة (للاختبارات والتشخيص).
  static List<AppCause> get recent => List<AppCause>.unmodifiable(_memory);

  static Future<void> record({
    required String code,
    required String messageAr,
    int httpStatus = 0,
    String method = '',
    String endpoint = '',
    int? regionId,
    String? requestId,
    String? stackSeed,
  }) async {
    final c = AppCause(
      code: code,
      messageAr: messageAr,
      httpStatus: httpStatus,
      method: method,
      endpoint: endpoint,
      role: live.userRole,
      regionId: regionId ?? live.activeRegionId,
      requestId: requestId,
      stackHash: stackHashOf(stackSeed ?? '$code|$method|$endpoint|$httpStatus'),
      ts: DateTime.now().millisecondsSinceEpoch,
    );
    _memory.add(c);
    if (_memory.length > maxQueue) _memory.removeAt(0);
    final queue = await _load()..add(c);
    await _persist(queue);
    await flush();
  }

  /// بصمة قصيرة للتجميع (مش hash أمني): FNV-1a 32-bit في هيئة hex.
  static String stackHashOf(String seed) {
    var h = 0x811c9dc5;
    for (final unit in seed.codeUnits) {
      h ^= unit & 0xff;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  /// محاولة إرسال كل اللي في الطابور؛ اللي بيفشل بيفضل مكانه.
  static Future<void> flush() async {
    final queue = await _load();
    if (queue.isEmpty) return;
    final left = <AppCause>[];
    for (final c in queue) {
      bool ok;
      try {
        ok = await (poster ?? _post)(c);
      } catch (_) {
        ok = false;
      }
      if (!ok) left.add(c);
    }
    await _persist(left);
  }

  static Future<bool> _post(AppCause c) async {
    try {
      await live.client.raw('POST', '/app/error', c.toServerBody());
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<List<AppCause>> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kQueue);
      if (raw == null || raw.isEmpty) return <AppCause>[];
      final list = jsonDecode(raw);
      if (list is! List) return <AppCause>[];
      return [
        for (final e in list)
          if (e is Map) AppCause.fromJson(e),
      ];
    } catch (_) {
      return <AppCause>[];
    }
  }

  static Future<void> _persist(List<AppCause> queue) async {
    try {
      final p = await SharedPreferences.getInstance();
      final trimmed = queue.length <= maxQueue
          ? queue
          : queue.sublist(queue.length - maxQueue);
      await p.setString(
          _kQueue, jsonEncode([for (final c in trimmed) c.toJson()]));
    } catch (_) {}
  }

  /// للاختبارات: تفريغ الذاكرة والطابور.
  static Future<void> reset() async {
    _memory.clear();
    await _persist(<AppCause>[]);
  }

  /// يوصّل استماع الفشل على عميل الـAPI: كل نداء فاشل بيتحول لسطر لوج
  /// بالكود والـendpoint والحالة.
  static void attach(api.LaqinoApi client) {
    client.onFailure = (f) {
      final net = f.status == 0;
      record(
        code: (f.code == null || f.code!.isEmpty)
            ? (net ? 'NETWORK_UNREACHABLE' : 'HTTP_${f.status}')
            : f.code!,
        messageAr: net
            ? tr('مفيش اتصال بالسيرفر — جرّب تاني')
            : (f.message.isEmpty ? trArgs('خطأ {0}', [f.status]) : f.message),
        httpStatus: f.status,
        method: f.method,
        endpoint: f.path,
      );
    };
  }
}
