// عيوب الشبكة في طبقة الـAPI نفسها:
//  1) انقطاع الشبكة لازم يطلع ApiError (status 0) مش TimeoutException/
//     ClientException خام — وإلا كل شاشة بتمسك `on api.ApiError` ما بتعرضش رسالة.
//  2) 401 على نداء محمي لازم ينبّه onUnauthorized العام، و401 على /login
//     (كلمة سر غلط) ممنوع ينبّهه.
//  3) Cart.fromJson بيقرا pharmacy_products (سطور صيدلية محفوظة على السيرفر).
//   flutter test test/api_network_and_401_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

void main() {
  test('انقطاع الشبكة بيرجع ApiError(status 0) مش استثناء خام', () async {
    // بورت مقفول: الاتصال بيفشل على مستوى الشبكة.
    final c = api.LaqinoApi(base: 'http://127.0.0.1:9');
    await expectLater(
        c.login('01000000000', 'x'),
        throwsA(isA<api.ApiError>()
            .having((e) => e.status, 'status', 0)
            .having((e) => e.code, 'code', 'NETWORK_UNREACHABLE')));
  });

  group('401', () {
    late HttpServer server;
    late String base;

    setUp(() async {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      base = 'http://127.0.0.1:${server.port}';
      server.listen((req) async {
        // /api/me محمي، /api/login بيرد 401 لكلمة سر غلط
        req.response.statusCode = 401;
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'error': 'غير مصرح', 'code': 'UNAUTHORIZED'}));
        await req.response.close();
      });
    });

    tearDown(() async => server.close(force: true));

    test('401 على نداء محمي بينبّه onUnauthorized', () async {
      final c = api.LaqinoApi(base: base, token: 'bad');
      var hits = 0;
      c.onUnauthorized = (_) => hits++;
      await expectLater(c.me(), throwsA(isA<api.ApiError>()));
      expect(hits, 1);
    });

    test('401 من طلب بتوكن قديم بيعرّف التوكن اللي فشل', () async {
      // المستمع بياخد التوكن اللي الطلب اتبنى بيه، عشان يقدر يفرّق بين 401
      // جلسة حالية و401 متأخر من جلسة قديمة.
      final c = api.LaqinoApi(base: base, token: 'old-token');
      final seen = <String?>[];
      c.onUnauthorized = (t) => seen.add(t);
      await expectLater(c.me(), throwsA(isA<api.ApiError>()));
      expect(seen, ['old-token']);
    });

    test('401 على /login (بيانات غلط) ما بينبّهش onUnauthorized', () async {
      final c = api.LaqinoApi(base: base);
      var hits = 0;
      c.onUnauthorized = (_) => hits++;
      await expectLater(c.login('01000000000', 'wrong'), throwsA(isA<api.ApiError>()));
      expect(hits, 0, reason: 'اللي بيدخل بباسورد غلط مش «جلسة منتهية»');
    });
  });

  test('Cart.fromJson بيقرا pharmacy_products', () {
    final c = api.Cart.fromJson({
      'enabled': true,
      'max_stops': 3,
      'items_total': 120.0,
      'reference_fee': 20,
      'shops': const [],
      'pharmacy_products': [
        {
          'provider_id': 7,
          'pharmacy_name': 'صيدلية النور',
          'orderable': true,
          'lines': [
            {'offer_id': 41, 'title': 'بانادول', 'qty': 2, 'price': 60.0, 'unavailable': false}
          ],
          'subtotal': 120.0,
        }
      ],
    });
    expect(c.pharmacyProducts.length, 1);
    expect(c.pharmacyProducts.first.providerId, 7);
    expect(c.pharmacyProducts.first.lines.single.offerId, 41);
    expect(c.pharmacyProducts.first.lines.single.qty, 2);
    expect(c.pharmacyProducts.first.lines.single.unavailable, false);
  });
}
