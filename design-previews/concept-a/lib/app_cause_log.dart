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

  /// عدد محاولات الإرسال الفاشلة لهذا السطر (سقف المحاولات بيستخدمه).
  final int attempts;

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
    this.attempts = 0,
    required this.ts,
  });

  /// نفس السطر بعد محاولة إرسال فاشلة.
  AppCause nextAttempt() => AppCause(
        code: code,
        messageAr: messageAr,
        httpStatus: httpStatus,
        method: method,
        endpoint: endpoint,
        userId: userId,
        role: role,
        regionId: regionId,
        requestId: requestId,
        stackHash: stackHash,
        attempts: attempts + 1,
        ts: ts,
      );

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
        'attempts': attempts,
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
        attempts: (j['attempts'] as num?)?.toInt() ?? 0,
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

  // ---- حماية من عاصفة التقارير (8 ديسمبر 2026) ---------------------------
  // العيب المقاس: على شبكة مقطوعة، كل فشل نداء كان بيعمل flush للطابور كله،
  // وكل إرسال تقرير فاشل كان بيرجع يسجل فشل جديد على نفس العميل → ~3,956
  // تقرير في جولة واحدة وذروة ~66 طلب/ث. الحدود دي بتقفل الحلقة.
  /// أقصى محاولات للسطر الواحد، وبعدها بيتشال من الطابور.
  static const int maxAttempts = 4;
  /// أساس الـbackoff: 5 ثواني، بيتضاعف مع كل فشل متتالي.
  static const Duration backoffBase = Duration(seconds: 5);
  /// سقف الـbackoff.
  static const Duration backoffMax = Duration(minutes: 15);
  /// نفس الكود+endpoint في النافذة دي مايتضافش للطابور تاني (بيتعد بس).
  static const Duration dedupeWindow = Duration(minutes: 10);
  /// أقصى إرسال ناجح في الدفعة الواحدة.
  static const int maxPerFlush = 3;

  /// الساعة (بتتحقن في التستات).
  static DateTime Function() clock = DateTime.now;

  static final DateTime _epoch = DateTime.fromMillisecondsSinceEpoch(0);
  static DateTime _nextAttemptAt = _epoch;
  static int _consecutiveFailures = 0;
  static bool _flushing = false;
  static final Map<String, DateTime> _lastSeen = <String, DateTime>{};
  static final Map<String, int> _suppressed = <String, int>{};

  /// كام تقرير اتمنع في نافذة التكرار من آخر reset (للتشخيص والتست).
  static int get suppressedCount =>
      _suppressed.values.fold(0, (a, b) => a + b);

  static int get consecutiveFailures => _consecutiveFailures;

  /// الـbackoff الحالي (صفر لو مفيش فشل).
  static Duration get backoff => _backoffFor(_consecutiveFailures);

  static DateTime get nextAttemptAt => _nextAttemptAt;

  static Duration _backoffFor(int failures) {
    if (failures <= 0) return Duration.zero;
    final steps = failures - 1 > 20 ? 20 : failures - 1;
    final d = backoffBase * (1 << steps);
    return d > backoffMax ? backoffMax : d;
  }

  static String _fingerprint(AppCause c) =>
      '${c.code}|${c.method}|${c.endpoint}';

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
    final t = clock();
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
      ts: t.millisecondsSinceEpoch,
    );
    _memory.add(c);
    if (_memory.length > maxQueue) _memory.removeAt(0);
    // نفس الفشل (كود + endpoint) في النافذة: بيتعد ومش بيتضاف للطابور،
    // فمفيش إرسال جديد ومفيش تضخم في الطابور ورا بعضه.
    final fp = _fingerprint(c);
    final last = _lastSeen[fp];
    if (last != null && t.difference(last) < dedupeWindow) {
      _suppressed[fp] = (_suppressed[fp] ?? 0) + 1;
      return;
    }
    if (_lastSeen.length > 200) _lastSeen.clear();
    _lastSeen[fp] = t;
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

  /// محاولة إرسال اللي في الطابور — بحدود:
  /// - flush واحد في نفس الوقت (مفيش دفعات متزامنة)
  /// - فترة backoff تصاعدي بعد أي فشل: مفيش أي إرسال لحد ما تخلص
  /// - أقصى [maxPerFlush] إرسال ناجح في الدفعة، وأول فشل بيوقف الدفعة
  /// - السطر اللي وصل [maxAttempts] بيتشال من الطابور
  static Future<void> flush({DateTime? at}) async {
    final t = at ?? clock();
    if (_flushing) return;
    if (t.isBefore(_nextAttemptAt)) return;
    _flushing = true;
    try {
      final queue = await _load();
      if (queue.isEmpty) {
        _consecutiveFailures = 0;
        _nextAttemptAt = _epoch;
        return;
      }
      final left = <AppCause>[];
      var failed = false;
      var sent = 0;
      var i = 0;
      for (; i < queue.length; i++) {
        final c = queue[i];
        if (c.attempts >= maxAttempts) continue; // سقف المحاولات
        if (sent >= maxPerFlush) break;
        var ok = false;
        try {
          ok = await (poster ?? _post)(c);
        } catch (_) {
          ok = false;
        }
        if (!ok) {
          left.add(c.nextAttempt());
          i++;
          failed = true;
          break; // النقل فاشل: مفيش محاولات زيادة في الدفعة دي
        }
        sent++;
      }
      for (; i < queue.length; i++) {
        if (queue[i].attempts < maxAttempts) left.add(queue[i]);
      }
      if (failed) {
        _consecutiveFailures++;
        _nextAttemptAt = t.add(_backoffFor(_consecutiveFailures));
      } else {
        _consecutiveFailures = 0;
        _nextAttemptAt = _epoch;
      }
      await _persist(left);
    } finally {
      _flushing = false;
    }
  }

  static api.LaqinoApi? _sender;
  static String _senderBase = '';

  /// عميل مخصوص لإرسال التقرير، من غير onFailure.
  ///
  /// لو الإرسال نفسه فشل، الفشل مايتحولش لسطر لوج جديد — وإلا الدايرة تقفل
  /// على نفسها وتولّد آلاف الطلبات على شبكة مقطوعة (عيب 8 ديسمبر).
  static api.LaqinoApi get _reportClient {
    if (_sender == null || _senderBase != live.baseUrl) {
      _senderBase = live.baseUrl;
      _sender = api.LaqinoApi(base: _senderBase);
    }
    return _sender!;
  }

  static Future<bool> _post(AppCause c) async {
    try {
      await _reportClient.raw('POST', '/app/error', c.toServerBody());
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

  /// للاختبارات: تفريغ الذاكرة والطابور وحالة الحماية (backoff والتكرار).
  static Future<void> reset() async {
    _memory.clear();
    _lastSeen.clear();
    _suppressed.clear();
    _consecutiveFailures = 0;
    _flushing = false;
    _nextAttemptAt = _epoch;
    clock = DateTime.now;
    await _persist(<AppCause>[]);
  }

  /// يوصّل استماع الفشل على عميل الـAPI: كل نداء فاشل بيتحول لسطر لوج
  /// بالكود والـendpoint والحالة.
  static void attach(api.LaqinoApi client) {
    client.onFailure = (f) {
      // مسار تقرير الخطأ نفسه خارج الدورة: فشله مايتسجلش كسطر جديد.
      if (f.path.startsWith('/app/error')) return;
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
