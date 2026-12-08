// تقارير الأعطال: مفيش عاصفة على شبكة مقطوعة (عيب 8 ديسمبر 2026).
//
// العيب المقاس: كل فشل نداء كان بيعمل flush للطابور كله، وكل إرسال تقرير
// فاشل كان بيرجع يسجل فشل جديد على نفس العميل → ~3,956 تقرير في جولة،
// ذروة ~66 طلب/ث. التستات دي بتقيس إن الإرسال بيتوقف/بيتباطأ لما النقل
// بيفشل، وإن الحلقة اتقفلت — كله على نقل وهمي أو على 127.0.0.1 (مفيش أي
// حمل على السيرفر).
//   flutter test test/app_error_backoff_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/app_cause_log.dart';
import 'package:concept_a/live.dart';

class _Fail500 extends http.BaseClient {
  _Fail500();
  final calls = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    calls.add('${request.method} ${request.url.path}');
    return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode('{"error":"خطأ 500"}')), 500,
        headers: {'content-type': 'application/json'});
  }
}

Future<int> _queueLength() async {
  final p = await SharedPreferences.getInstance();
  final raw = p.getString('app_cause_queue_v1');
  if (raw == null || raw.isEmpty) return 0;
  return (jsonDecode(raw) as List).length;
}

void main() {
  var now = DateTime(2026, 12, 8, 9);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppCauseLog.reset();
    now = DateTime(2026, 12, 8, 9);
    AppCauseLog.clock = () => now;
  });

  tearDown(() async {
    await AppCauseLog.reset();
  });

  test('شبكة مقطوعة: 100 فشل مايعملوش أكتر من محاولة إرسال واحدة', () async {
    var posts = 0;
    AppCauseLog.poster = (_) async {
      posts++;
      return false;
    };

    for (var i = 0; i < 100; i++) {
      await AppCauseLog.record(
          code: 'NETWORK_UNREACHABLE',
          messageAr: 'مفيش اتصال بالسيرفر',
          method: 'GET',
          endpoint: '/e${i % 20}');
    }

    // قبل الإصلاح: ~3,775 محاولة لنفس الـ100 فشل. المطلوب: محاولة واحدة،
    // وبعدها الـbackoff بيقفل الإرسال.
    expect(posts, 1, reason: 'أول فشل بس هو اللي بيحاول، والباقي مستني');
    expect(AppCauseLog.consecutiveFailures, 1);
    expect(AppCauseLog.backoff, AppCauseLog.backoffBase);
    expect(await _queueLength(), greaterThan(0),
        reason: 'السطور محفوظة محليًا، مش مبعوتة');
  });

  test('الـbackoff بيتضاعف مع كل فشل متتالي وبعدين بيتقفل عند السقف',
      () async {
    var posts = 0;
    AppCauseLog.poster = (_) async {
      posts++;
      return false;
    };
    await AppCauseLog.record(
        code: 'HTTP_500', messageAr: 'خطأ 500', method: 'GET', endpoint: '/me');
    expect(posts, 1);

    // محاولة قبل ميعاد الـbackoff: مفيش إرسال.
    now = now.add(const Duration(seconds: 4));
    await AppCauseLog.flush();
    expect(posts, 1);

    // بعد الـ5 ثواني: محاولة تانية، والفشل بيرفع الـbackoff لـ10 ثواني.
    now = now.add(const Duration(seconds: 2));
    await AppCauseLog.flush();
    expect(posts, 2);
    expect(AppCauseLog.backoff, const Duration(seconds: 10));

    now = now.add(const Duration(seconds: 11));
    await AppCauseLog.flush();
    expect(posts, 3);
    expect(AppCauseLog.backoff, const Duration(seconds: 20));

    // السقف: 15 دقيقة مهما فشل (بنضيف سطر جديد كل مرة عشان الطابور ما يفضاش،
    // ولو فضى الـbackoff بيترجع لصفر لأن مفيش حاجة تتبعت).
    for (var i = 0; i < 20; i++) {
      now = now.add(AppCauseLog.backoff + const Duration(seconds: 1));
      await AppCauseLog.record(
          code: 'HTTP_500',
          messageAr: 'خطأ 500',
          method: 'GET',
          endpoint: '/cap$i');
      await AppCauseLog.flush();
    }
    expect(AppCauseLog.backoff, AppCauseLog.backoffMax);
    expect(AppCauseLog.backoff, lessThanOrEqualTo(AppCauseLog.backoffMax));
  });

  test('سقف المحاولات: السطر بيتشال من الطابور بعد maxAttempts', () async {
    AppCauseLog.poster = (_) async => false;
    await AppCauseLog.record(
        code: 'HTTP_502', messageAr: 'خطأ 502', method: 'GET', endpoint: '/x');
    expect(await _queueLength(), 1);

    for (var i = 0; i < AppCauseLog.maxAttempts + 3; i++) {
      now = now.add(AppCauseLog.backoff + const Duration(seconds: 1));
      await AppCauseLog.flush();
    }
    expect(await _queueLength(), 0, reason: 'مفيش إعادة محاولة أبدية');
    expect(AppCauseLog.recent.length, 1, reason: 'السطر فضل في الذاكرة للتشخيص');
  });

  test('نفس الفشل في النافذة مايتضافش للطابور تاني', () async {
    var posts = 0;
    AppCauseLog.poster = (_) async {
      posts++;
      return false;
    };
    for (var i = 0; i < 50; i++) {
      await AppCauseLog.record(
          code: 'NETWORK_UNREACHABLE',
          messageAr: 'مفيش اتصال',
          method: 'GET',
          endpoint: '/regions');
    }
    expect(await _queueLength(), 1, reason: 'سطر واحد للفشل المتكرر');
    expect(AppCauseLog.suppressedCount, 49);
    expect(posts, 1);

    // بعد النافذة: الفشل بيتسجل من جديد.
    now = now.add(AppCauseLog.dedupeWindow + const Duration(seconds: 1));
    await AppCauseLog.record(
        code: 'NETWORK_UNREACHABLE',
        messageAr: 'مفيش اتصال',
        method: 'GET',
        endpoint: '/regions');
    expect(await _queueLength(), 2);
  });

  test('فشل إرسال التقرير نفسه مايعملش سطر لوج جديد (قفل الحلقة)', () async {
    final fake = _Fail500();
    final client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: fake);
    AppCauseLog.attach(client);
    await expectLater(
        client.raw('POST', '/app/error', {'message': 'x'}),
        throwsA(isA<api.ApiError>()));
    expect(fake.calls, ['POST /api/app/error']);
    expect(AppCauseLog.recent, isEmpty,
        reason: 'مسار /app/error خارج دورة تسجيل الفشل');
  });

  test('الإرسال الحقيقي مش بيمر على عميل الـAPI المشترك (مفيش حلقة)', () async {
    // 127.0.0.1:9 = اتصال مرفوض فورًا، محليًا: مفيش أي حمل على البرودكشن.
    live.baseUrl = 'http://127.0.0.1:9';
    AppCauseLog.poster = null; // الإرسال الحقيقي
    await AppCauseLog.record(
        code: 'NETWORK_UNREACHABLE',
        messageAr: 'مفيش اتصال',
        method: 'GET',
        endpoint: '/regions');
    expect(AppCauseLog.recent.length, 1,
        reason: 'فشل الإرسال نفسه ماولدش سطر جديد');
    expect(AppCauseLog.consecutiveFailures, 1);
    expect(await _queueLength(), 1);
  });
}
