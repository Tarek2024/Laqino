// حالة «مش مغطاة» بمعرفة المحافظة + هيدر X-Region-Id (8 ديسمبر 2026).
//   1) السيرفر بقى يقول state=uncovered ومعاه اسم المحافظة: الشاشة لازم تقول اسم المحافظة
//      بدل «مافيش بيانات» العمياء، وتفتح الشجرة على طول (مفيش كارت مسدود).
//   2) الزائر لازم يبعت X-Region-Id مع كل طلب، وإلا السيرفر بيرد 403 REGION_REQUIRED.
//
//   flutter test test/region_uncovered_and_region_header_test.dart
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart';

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
          longitude: 31.2357,
          latitude: 30.0444,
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

const _regions = '{"items":[{"id":11,"name":"الدقي","level":"markaz","has_children":false},'
    '{"id":12,"name":"المهندسين","level":"markaz","has_children":false}]}';

void _wire(List<http.Request> seen, String resolveBody) {
  final client = MockClient((req) async {
    seen.add(req);
    final p = req.url.path;
    if (p.endsWith('/regions')) return _j(_regions);
    if (p.endsWith('/location/resolve')) return _j(resolveBody);
    if (p.endsWith('/me/region')) return _j('{"ok":true}');
    return _j('{"items":[]}');
  });
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
  live.client.token = null;
  live.active = false;
  live.guest = false;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

Future<void> _bootGuest(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.currentRegion = null;
  await t.pumpWidget(const LaqinoConceptA());
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await t.ensureVisible(find.text('تصفح كضيف'));
  await t.tap(find.text('تصفح كضيف'));
  await _settle(t);
}

void main() {
  tearDown(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.currentRegion = null;
    api.LaqinoApi.regionId = null;
  });

  testWidgets('uncovered: الشاشة بتقول اسم المحافظة وتفتح الشجرة، مش كارت مسدود',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo();
    final seen = <http.Request>[];
    _wire(
        seen,
        '{"state":"uncovered","region":null,"distance_km":null,'
        '"governorate":{"slug":"eg-cai","name_ar":"القاهرة","name_en":null}}');
    await _bootGuest(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    // الشاشة بتنزل على الشجرة على طول (مفيش كارت مسدود)، والسبب مكتوب فوقها.
    expect(find.text('الدقي'), findsOneWidget, reason: 'الشجرة مفتوحة على طول');
    expect(
        find.text('موقعك في القاهرة ولسه مش مغطى عندنا — اختار أقرب منطقة متاحة'),
        findsOneWidget,
        reason: 'سطر السبب فوق الشجرة بيقول المحافظة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('من غير محافظة (unspecified) الرسالة القديمة تفضل زي ما هي',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo();
    final seen = <http.Request>[];
    _wire(seen, '{"state":"unspecified","region":null,"distance_km":null}');
    await _bootGuest(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(
        find.text('موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة'),
        findsOneWidget,
        reason: 'الرسالة القديمة لما السيرفر مش عارف المحافظة');
    expect(find.text('الدقي'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  test('كل طلب بيبعت X-Region-Id لما تكون فيه منطقة، وبلا هيدر لما مفيش', () async {
    final seen = <http.Request>[];
    final client = MockClient((req) async {
      seen.add(req);
      return _j('{"items":[]}');
    });
    final c = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
    api.LaqinoApi.regionId = 11;
    await c.raw('GET', '/shops');
    api.LaqinoApi.regionId = null;
    await c.raw('GET', '/shops');
    expect(seen[0].headers['X-Region-Id'], '11');
    expect(seen[1].headers.containsKey('X-Region-Id'), isFalse);
  });
}
