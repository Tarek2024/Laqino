// سلسلة قراية الموقع: قراية سريعة → آخر موقع معروف (أقل من 5 دقايق) →
// محاولة تانية medium/20s → وبعدها بس الاختيار اليدوي.
//
// قبل الإصلاح: أول استثناء من getCurrentPosition كان بينزّل العميل على
// الاختيار اليدوي على طول، من غير أي محاولة تانية ومن غير ما يبعت النداء
// للسيرفر — وده سبب «مافيش بيانات» في وضع الزائر.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/region.dart';

const _regions = '{"items":[{"id":11,"name":"الدقي","level":"zone","has_children":false}]}';

/// GPS مزيّف بيعدّ المحاولات: [failFirstOnly] = الأولى تفشل والتانية تنجح،
/// [throwAll] = كل محاولة getCurrentPosition تفشل (وآخر موقع معروف بس هو
/// اللي بينجّح).
class _ChainGeo extends GeolocatorPlatform {
  _ChainGeo({this.failFirstOnly = false, this.throwAll = false, this.lastKnown});
  final bool failFirstOnly;
  final bool throwAll;
  final Position? lastKnown;
  int attempts = 0;
  int lastKnownCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async {
    lastKnownCalls++;
    return lastKnown;
  }

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    attempts++;
    if (throwAll || (failFirstOnly && attempts == 1)) {
      throw TimeoutException('gps');
    }
    return Position(
        longitude: 31.2089,
        latitude: 30.0131,
        timestamp: DateTime.now(),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0);
  }
}

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

void _wire(List<String> calls) {
  live.client = api.LaqinoApi(
      base: 'http://127.0.0.1:9',
      client: MockClient((req) async {
        final p = req.url.path;
        calls.add('${req.method} $p');
        if (p.endsWith('/regions')) return _j(_regions);
        if (p.endsWith('/location/resolve')) {
          return _j('{"state":"clear","distance_km":0.4,"region":'
              '{"id":12,"name":"المهندسين","level":"zone","has_children":false}}');
        }
        if (p.endsWith('/me/region')) return http.Response('{"ok":true}', 200);
        return http.Response('{"items":[]}', 200);
      }));
}

Future<void> _pump(WidgetTester t) async {
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      home: Directionality(
          textDirection: TextDirection.rtl, child: const RegionScreen())));
  await t.pump();
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

void main() {
  tearDown(() => live.active = false);

  testWidgets('المحاولة الأولى تفشل والتانية (medium) تنجح → النداء بيتبعت',
      (t) async {
    final geo = _ChainGeo(failFirstOnly: true);
    GeolocatorPlatform.instance = geo;
    final calls = <String>[];
    _wire(calls);
    live.active = true;

    await _pump(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(geo.attempts, greaterThanOrEqualTo(2),
        reason: 'لازم محاولة تانية بدقة أقل بعد فشل الأولى');
    expect(calls.where((c) => c.endsWith('/location/resolve')), isNotEmpty,
        reason: 'القراءة التانية بتروح لنفس النداء قبل أي اختيار يدوي');
    expect(find.text('المهندسين'), findsWidgets,
        reason: 'اقتراح المنطقة ظهر من رد السيرفر');
  });

  testWidgets('كل محاولات القراءة تفشل بس فيه آخر موقع معروف حديث → بيستخدمه',
      (t) async {
    final geo = _ChainGeo(
        throwAll: true,
        lastKnown: Position(
            longitude: 31.2089,
            latitude: 30.0131,
            timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
            accuracy: 30,
            altitude: 0,
            altitudeAccuracy: 0,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0));
    GeolocatorPlatform.instance = geo;
    final calls = <String>[];
    _wire(calls);
    live.active = true;

    await _pump(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(geo.lastKnownCalls, greaterThanOrEqualTo(1),
        reason: 'التطبيق لازم يسأل عن آخر موقع معروف');
    expect(calls.where((c) => c.endsWith('/location/resolve')), isNotEmpty,
        reason: 'آخر موقع معروف حديث بيكفي للنداء');
    expect(find.text('المهندسين'), findsWidgets);
  });
}
