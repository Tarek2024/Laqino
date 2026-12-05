// القوايم بتتفلتر بمنطقة العميل الحالية (GPS) مش منطقة حسابه، ومن غير منطقة
// مفيش قايمة ومفيش نداء أصلاً.
//   flutter test test/region_filter_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';

class FakeShopsApi extends api.LaqinoApi {
  FakeShopsApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async {
    calls.add('shops:$regionId');
    return const [];
  }

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    calls.add('pharmacies:$regionId');
    return const [];
  }
}

void main() {
  test('النداءين بيبعتوا region_id', () async {
    final seen = <Uri>[];
    final client = MockClient((req) async {
      seen.add(req.url);
      // /shops بيرجّع {items:[]}، والصيدليات بترجّع ليستة.
      final body =
          req.url.path.contains('/medical/pharmacies') ? '[]' : '{"items":[]}';
      return http.Response(body, 200);
    });
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);

    await a.shops(regionId: 12);
    await a.nearbyPharmacies(lat: 30.01, lng: 31.2, regionId: 12);

    expect(seen[0].path, endsWith('/shops'));
    expect(seen[0].queryParameters['region_id'], '12',
        reason: 'قايمة المحلات بتتفلتر بمنطقة العميل');
    expect(seen[1].path, endsWith('/medical/pharmacies'));
    expect(seen[1].queryParameters['region_id'], '12',
        reason: 'الصيدليات بنفس المنطقة');
    expect(seen[1].queryParameters['lat'], '30.01');
    expect(seen[1].queryParameters['with_meta'], '1',
        reason: 'with_meta=1 هو اللي بيخلي السيرفر يرجّع needs_region وscope');
    expect(a.lastPharmaciesNeedsRegion, isFalse,
        reason: 'رد ليستة قديم: توافق للخلف من غير needs_region');
  });

  test('من غير منطقة: مفيش نداء ومفيش قايمة، والحالة بتتعلّم', () async {
    final f = FakeShopsApi();
    live.client = f;
    live.active = true;
    live.gpsRegionId = null;
    live.gpsRegionTried = true; // من غير GPS في التست
    live.currentRegion = null;
    live.userRegionId = 99; // منطقة الحساب: مش المفروض تتستخدم

    await live.loadShops();
    await live.loadNearbyPharmacies();

    expect(f.calls, isEmpty,
        reason: 'مفيش نداء أصلاً بدل ما نجيب كل المحلات');
    expect(restaurants, isEmpty);
    expect(live.nearbyPharmacies, isEmpty);
    expect(live.shopsNeedRegion, isTrue);
    expect(live.pharmaciesNeedRegion, isTrue);
  });

  test('طلب المنتجات بيبعت region_id في البودي', () async {
    Map<String, dynamic>? body;
    final client = MockClient((req) async {
      body = jsonDecode(req.body) as Map<String, dynamic>;
      return http.Response('{"id":7}', 200);
    });
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
    await a.orderFromPharmacy(5,
        items: const [], dropoffText: 'الجيزة', regionId: 12);
    expect(body?['region_id'], 12,
        reason: 'السيرفر بيرد 403 لو الطلب بره منطقة الصيدلية');
  });

  test('السوق: needs_region بيتقرا وبيتعرض كل الإعلانات', () async {
    final client = MockClient((req) async =>
        http.Response('{"items":[],"needs_region":true}', 200));
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);

    final ls = await a.listings(regionId: 12);
    expect(ls, isEmpty);
    expect(a.lastListingsNeedsRegion, isTrue,
        reason: 'مفيش منطقة: السيرفر بيرجع كل الإعلانات وبيقول needs_region');

    final plain = MockClient((req) async => http.Response('[]', 200));
    final b = api.LaqinoApi(base: 'http://127.0.0.1:9', client: plain);
    await b.listings(regionId: 12);
    expect(b.lastListingsNeedsRegion, isFalse);
  });

  test('الصيدليات: with_meta بيرجع {items, needs_region, scope}', () async {
    final client = MockClient((req) async => http.Response(
        '{"items":[],"needs_region":true,"scope":"region"}', 200));
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);

    final list = await a.nearbyPharmacies(regionId: 12);
    expect(list, isEmpty);
    expect(a.lastPharmaciesNeedsRegion, isTrue,
        reason: 'نفس معاملة المحلات: حالة «اختار منطقتك» بدل قايمة');
    expect(a.lastPharmaciesScope, 'region');
  });
}
