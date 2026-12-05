import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// جسم طلب POST /api/providers/apply: name_en وaddress_en بيتبعتوا بس لو
/// فيهم قيمة حقيقية (بعد trim)، والسيرفر مش بياخد حقول فاضية.
void main() {
  test('name_en/address_en يتبعتوا بس لو فيهم قيمة', () async {
    Map<String, dynamic>? body;
    final client = api.LaqinoApi(
      base: 'https://laqino.test',
      client: MockClient((req) async {
        body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(req.url.path, '/api/providers/apply');
        return http.Response('{"ok":true}', 200,
            headers: {'content-type': 'application/json'});
      }),
    );

    // من غير الحقلين خالص
    await client.providerApply(nameAr: 'صيدلية النور', regionId: 5);
    expect(body!.containsKey('name_en'), isFalse);
    expect(body!.containsKey('address_en'), isFalse);
    expect(body!['name_ar'], 'صيدلية النور');
    expect(body!['region_id'], 5);

    // فاضيين أو مسافات: مش بيتبعتوا
    await client.providerApply(nameAr: 'صيدلية النور',
        regionId: 5, nameEn: '', addressEn: '   ');
    expect(body!.containsKey('name_en'), isFalse);
    expect(body!.containsKey('address_en'), isFalse);

    // فيهم قيمة: بيتبعتوا بعد trim
    await client.providerApply(nameAr: 'صيدلية النور',
        regionId: 5,
        nameEn: '  Nour Pharmacy  ',
        addressEn: '  12 Tahrir St, Cairo ');
    expect(body!['name_en'], 'Nour Pharmacy');
    expect(body!['address_en'], '12 Tahrir St, Cairo');

    // العنوان الإنجليزي لوحده كمان بيتبعت
    await client.providerApply(nameAr: 'صيدلية النور',
        regionId: 5, addressEn: '12 Tahrir St, Cairo');
    expect(body!.containsKey('name_en'), isFalse);
    expect(body!['address_en'], '12 Tahrir St, Cairo');
  });
}
