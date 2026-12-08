// لوج أسباب الفشل (قرار المالك 7 ديسمبر 2026): كل فشل بيتسجل محليًا
// بالشكل code/message_ar/endpoint/region_id/entity/ts، وبيتبعت للسيرفر لو
// الإرسال متاح، واللي ما اتبعتش بيفضل في الطابور ويتقال تاني.
//   flutter test test/app_cause_log_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/app_cause_log.dart';
import 'package:concept_a/live.dart';

class _FakeHttp extends http.BaseClient {
  _FakeHttp(this.status, [this.body = '{"error":"قيمة غير صالحة","code":"BAD_VALUE"}']);
  final int status;
  final String body;
  final paths = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    paths.add('${request.method} ${request.url.path}');
    return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(body)), status,
        headers: {'content-type': 'application/json'});
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppCauseLog.reset();
  });

  test('كل فشل بيتسجل بالحقول المطلوبة وبيتبعت', () async {
    final sent = <AppCause>[];
    AppCauseLog.poster = (c) async {
      sent.add(c);
      return true;
    };
    await AppCauseLog.record(
        code: 'NO_COURIER_COVERAGE',
        messageAr: 'مفيش مندوب متاح في منطقتك دلوقتي',
        httpStatus: 201,
        method: 'POST',
        endpoint: '/delivery/orders',
        regionId: 29,
        requestId: '77');

    expect(AppCauseLog.recent.length, 1);
    final c = AppCauseLog.recent.first;
    expect(c.code, 'NO_COURIER_COVERAGE');
    expect(c.messageAr, contains('مفيش مندوب'));
    expect(c.httpStatus, 201);
    expect(c.method, 'POST');
    expect(c.endpoint, '/delivery/orders');
    expect(c.regionId, 29);
    expect(c.requestId, '77');
    expect(c.stackHash.length, 8, reason: 'بصمة قصيرة للتجميع');
    expect(c.ts, greaterThan(0), reason: 'كل سطر له وقت');
    expect(sent.length, 1, reason: 'الإرسال بيحصل فورًا لو متاح');

    // اللي اتبعت خرج من الطابور: مفيش إعادة إرسال تانية.
    sent.clear();
    await AppCauseLog.flush();
    expect(sent, isEmpty);
  });

  test('الإرسال فاشل: السطر بيتخزن ويتقال تاني بعد backoff', () async {
    var now = DateTime(2026, 12, 8, 10);
    AppCauseLog.clock = () => now;
    var online = false;
    final sent = <AppCause>[];
    AppCauseLog.poster = (c) async {
      sent.add(c);
      return online;
    };
    await AppCauseLog.record(
        code: 'NETWORK_UNREACHABLE',
        messageAr: 'مفيش اتصال بالسيرفر — جرّب تاني',
        method: 'GET',
        endpoint: '/regions');
    expect(sent.length, 1);
    expect(sent.first.code, 'NETWORK_UNREACHABLE');

    // لسه أوفلاين: المحاولة التانية ما بتضيّعش السطر، والـbackoff بيمنع
    // الإرسال المتكرر ورا بعضه.
    await AppCauseLog.flush();
    expect(sent.length, 1, reason: 'في فترة الـbackoff: مفيش محاولة جديدة');

    // الشبكة رجعت، بس الـbackoff لسه شغال.
    online = true;
    await AppCauseLog.flush();
    expect(sent.length, 1, reason: 'الـbackoff بيحترم وقته');

    // بعد ما الـbackoff يخلص: بيتبعت ويتشال من الطابور.
    now = now.add(AppCauseLog.backoff + const Duration(seconds: 1));
    await AppCauseLog.flush();
    expect(sent.length, 2);
    expect(AppCauseLog.consecutiveFailures, 0, reason: 'نجاح = تصفير الفشل');

    await AppCauseLog.flush();
    expect(sent.length, 2, reason: 'الطابور اتفضى بعد نجاح الإرسال');
  });

  test('الطابور بيفضل موجود على القرص بعد إعادة الفتح', () async {
    AppCauseLog.poster = (_) async => false;
    await AppCauseLog.record(
        code: 'HTTP_500',
        messageAr: 'خطأ 500',
        httpStatus: 500,
        method: 'GET',
        endpoint: '/me');
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('app_cause_queue_v1');
    expect(raw, isNotNull);
    final list = jsonDecode(raw!) as List;
    expect(list.length, 1);
    expect(list.first['code'], 'HTTP_500');
    expect(list.first['endpoint'], '/me');
    expect(list.first['method'], 'GET');
    expect(list.first['http_status'], 500);
    expect(list.first['ts'], greaterThan(0));
    expect(list.first.containsKey('stack_hash'), isTrue);
  });

  test('الاستماع على عميل الـAPI بيسجل أي رد فاشل بالكود والـendpoint', () async {
    SharedPreferences.setMockInitialValues({});
    await AppCauseLog.reset();
    AppCauseLog.poster = (_) async => true;
    final fakeHttp = _FakeHttp(400);
    final client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: fakeHttp);
    AppCauseLog.attach(client);
    await expectLater(
        client.raw('GET', '/regions?parent_id=1'), throwsA(isA<api.ApiError>()));
    expect(AppCauseLog.recent.length, 1);
    expect(AppCauseLog.recent.first.code, 'BAD_VALUE');
    expect(AppCauseLog.recent.first.httpStatus, 400);
    expect(AppCauseLog.recent.first.method, 'GET');
    expect(AppCauseLog.recent.first.endpoint, '/regions?parent_id=1');
    expect(AppCauseLog.recent.first.messageAr, 'قيمة غير صالحة');
  });

  test('انقطاع الشبكة بيتسجل NETWORK', () async {
    SharedPreferences.setMockInitialValues({});
    await AppCauseLog.reset();
    AppCauseLog.poster = (_) async => true;
    final client = api.LaqinoApi(base: 'http://127.0.0.1:9');
    AppCauseLog.attach(client);
    live.baseUrl = 'http://127.0.0.1:9';
    await expectLater(client.raw('GET', '/x'), throwsA(anything));
    expect(AppCauseLog.recent.first.code, 'NETWORK_UNREACHABLE');
    expect(AppCauseLog.recent.first.httpStatus, 0);
  });
}
