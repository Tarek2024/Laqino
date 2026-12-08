// حماية من إحداثيات مقلوبة: السيرفر بيرجع «مركز بيلا» على 28.85 كم بمسافة
// وبدون تحذير لو المحورين اتبعتوا مقلوبين. العميل لازم يعتبرها فشل،
// ما يعرضهاش كاقتراح، وما يخزنهاش على الحساب.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/region.dart';

const _serverLine = 'حصلت مشكلة وإحنا بنحدد منطقتك — اختار منطقتك من القايمة';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

class _Geo extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;
  @override
  Future<Position?> getLastKnownPosition({bool forceLocationManager = false}) async =>
      null;
  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async =>
      Position(
          longitude: 31.31481,
          latitude: 30.928087,
          timestamp: DateTime.now(),
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0);
}

void main() {
  tearDown(() => live.active = false);

  testWidgets('رد clear على 28.85 كم: رسالة عامة + شجرة، ومفيش تخزين',
      (t) async {
    final calls = <String>[];
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          calls.add('${req.method} ${req.url.path}');
          final p = req.url.path;
          if (p.endsWith('/regions')) {
            return _j('{"items":[{"id":11,"name":"الدقي","level":"zone",'
                '"has_children":false}]}');
          }
          if (p.endsWith('/location/resolve')) {
            return _j('{"state":"clear","distance_km":28.85,"region":'
                '{"id":9,"name":"مركز بيلا","level":"markaz","has_children":false}}');
          }
          if (p.endsWith('/me/region')) return http.Response('{"ok":true}', 200);
          return http.Response('{"items":[]}', 200);
        }));
    GeolocatorPlatform.instance = _Geo();
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: const RegionScreen())));
    await t.pump();
    await t.tap(find.byIcon(Icons.my_location_outlined));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
    }

    expect(find.text('مركز بيلا'), findsNothing,
        reason: 'منطقة بعيدة 28.85 كم ممنوع تتعرض كاقتراح');
    expect(find.text(_serverLine), findsOneWidget,
        reason: 'بتتعامل كفشل، مش «برّه التغطية»');
    expect(find.text('الدقي'), findsOneWidget, reason: 'الشجرة مفتوحة');
    expect(calls.where((c) => c.contains('/me/region')), isEmpty,
        reason: 'المنطقة الغلط ممنوع تتخزن على الحساب');
  });
}
