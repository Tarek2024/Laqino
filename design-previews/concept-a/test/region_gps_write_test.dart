// منطقة الـGPS بتتكتب على الحساب زي main بالظبط: لما /api/location/resolve
// يرجع clear ومفيش منطقة محفوظة يدويًا، التطبيق بيكتبها (POST /api/me/region)
// ويفلتر بيها على طول — مش اقتراح للعرض بس. الاختيار اليدوي بيفضل له الأولوية
// وما بيتغيّرش تلقائيًا.
//   flutter test test/region_gps_write_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';

class _FakeGeo extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async =>
      Position(
          longitude: 31.2,
          latitude: 30.05,
          timestamp: DateTime.now(),
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0);
}

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

void _wire(List<Map<String, dynamic>> regionPosts) {
  final client = MockClient((req) async {
    final p = req.url.path;
    if (p.endsWith('/me/region')) {
      regionPosts.add(jsonDecode(req.body) as Map<String, dynamic>);
      return http.Response('{"ok":true}', 200);
    }
    if (p.endsWith('/location/resolve')) {
      return _j('{"state":"clear","region":{"id":12,"name":"المهندسين",'
          '"level":"zone","has_children":false}}');
    }
    return http.Response('{"items":[]}', 200);
  });
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
  live.active = true;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    GeolocatorPlatform.instance = _FakeGeo();
    live.activeRegion = null;
    live.regionSuggestion = null;
    live.regionRevertTo = null;
    live.gpsRegionTried = false;
    live.gpsLat = null;
    live.gpsLng = null;
    live.debugSetSavedRegionId(null);
  });

  test('مستخدم جديد: GPS clear → المنطقة اتكتبت على الحساب واتفلترت بيها', () async {
    final posts = <Map<String, dynamic>>[];
    _wire(posts);

    await live.ensureGpsRegion(force: true);

    expect(posts, hasLength(1), reason: 'المنطقة لازم تتكتب على الحساب مرة واحدة');
    expect(posts.first['region_id'], 12);
    expect(live.activeRegion?.id, 12, reason: 'القوايم بتتفلتر بالمنطقة المكتوبة');
    expect(live.listRegionId, 12);
    expect(live.regionSuggestion, isNull,
        reason: 'مفيش اقتراح: المنطقة اتحددت خلاص');
  });

  test('مستخدم اختار بنفسه: GPS مختلف ما بيغيّرش الاختيار ولا بيكتب', () async {
    final posts = <Map<String, dynamic>>[];
    _wire(posts);

    // اختيار يدوي: بيحفظ على الحساب مرة واحدة.
    await live.saveRegion(const Region(11, 'الدقي', level: 2));
    expect(posts, hasLength(1));
    posts.clear();

    await live.ensureGpsRegion(force: true);

    expect(posts, isEmpty, reason: 'الاختيار اليدوي ما بيتغيّرش تلقائيًا');
    expect(live.activeRegion?.id, 11);
    expect(live.listRegionId, 11);
    expect(live.gpsRegionId, 12, reason: 'الـGPS اتحسب للاقتراح بس');
  });
}
