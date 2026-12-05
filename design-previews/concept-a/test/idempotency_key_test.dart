import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/idempotency.dart';

/// هيدر Idempotency-Key على المسارات اللي العقد بيطلبها: طلب الدليفري،
/// تشيك أوت السلة، وشحن محفظة المندوب — وبيتبعت بس لما يكون فيه مفتاح.
void main() {
  const key = 'idem-1234-abcd';

  Future<List<http.Request>> run(
      Future<void> Function(api.LaqinoApi c) body) async {
    final seen = <http.Request>[];
    final c = api.LaqinoApi(
      base: 'https://laqino.test',
      client: MockClient((req) async {
        seen.add(req);
        return http.Response(jsonEncode({'ok': true, 'id': 1}), 201,
            headers: {'content-type': 'application/json'});
      }),
    );
    await body(c);
    return seen;
  }

  String? header(http.Request r) =>
      r.headers['Idempotency-Key'] ?? r.headers['idempotency-key'];

  test('طلب الدليفري بيبعت الهيدر وبيتبعتش من غيره', () async {
    final withKey = await run((c) => c.createDeliveryOrder(
        regionId: 5,
        pickupText: 'أ',
        dropoffText: 'ب',
        requestKey: 'req-1',
        idempotencyKey: key));
    expect(withKey.single.url.path, '/api/delivery/orders');
    expect(header(withKey.single), key);

    final without = await run((c) => c.createDeliveryOrder(
        regionId: 5, pickupText: 'أ', dropoffText: 'ب', requestKey: 'req-1'));
    expect(header(without.single), isNull);
  });

  test('تشيك أوت السلة بيبعت الهيدر', () async {
    final seen =
        await run((c) => c.checkout('عنوان', 'req-2', idempotencyKey: key));
    expect(seen.single.url.path, '/api/cart/checkout');
    expect(header(seen.single), key);
  });

  test('شحن محفظة المندوب بيبعت الهيدر', () async {
    final seen = await run((c) => c.courierTopup(
        amount: 100, transferRef: 'TRX1234', idempotencyKey: key));
    expect(seen.single.url.path, '/api/courier/topups');
    expect(header(seen.single), key);
  });

  test('المفتاح المتولد بطول العقد ومختلف كل مرة', () {
    final a = newIdempotencyKey();
    final b = newIdempotencyKey();
    expect(a.length, inInclusiveRange(8, 96));
    expect(RegExp(r'^[0-9a-f]+$').hasMatch(a), isTrue);
    expect(a, isNot(b));
  });
}
