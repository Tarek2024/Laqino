// فشل تحديد الموقع ≠ فشل الاتصال بالسيرفر: كل حالة ليها رسالتها.
// عيب من دورة المناطق: «حدد موقعي» كان بيطلع «حصلت مشكلة في الاتصال بالسيرفر»
// لما قراية الـGPS نفسها تفشل، والسيرفر ما كانش اتكلّم أصلًا.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/region.dart';

/// [failFix] = قراية الـGPS نفسها بترمي (timeout/خطأ نظام) قبل أي نداء سيرفر.
class _Geo extends GeolocatorPlatform {
  _Geo({required this.failFix});
  final bool failFix;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    if (failFix) throw TimeoutException('gps timeout');
    return Position(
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
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

// بعد إصلاح «مافيش بيانات»: الحالتين بقوا بيفتحوا شجرة المناطق، والفرق
// بينهم في السطر اللي فوق الشجرة: فشل قراية الموقع ≠ فشل السيرفر.
const _serverMsg = 'حصلت مشكلة وإحنا بنحدد منطقتك — اختار منطقتك من القايمة';
const _locationMsg =
    'مقدرناش نجيب موقعك دلوقتي (الصلاحية أو إشارة الـGPS) — اختار منطقتك من القايمة، أو جرّب تاني.';
const _outsideMsg =
    'موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة';

void main() {
  tearDown(() => live.active = false);

  testWidgets('فشل قراية الـGPS: رسالة عن الموقع، ومن غير أي نداء للسيرفر',
      (t) async {
    final hits = <String>[];
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          hits.add(req.url.path);
          return http.Response('{}', 200);
        }));
    GeolocatorPlatform.instance = _Geo(failFix: true);

    await _pump(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(find.text(_locationMsg), findsOneWidget,
        reason: 'فشل الـGPS ليه رسالة عن الموقع');
    expect(find.byKey(const Key('region_gps_retry')), findsOneWidget,
        reason: 'وفيه «جرّب تاني» بدل ما يتقفل عليه');
    expect(find.text(_serverMsg), findsNothing,
        reason: 'السيرفر ما اتكلّمش — رسالة الاتصال في الحالة دي مضللة');
    expect(find.text(_outsideMsg), findsNothing,
        reason: 'ومفيش إحداثيات أصلًا، فممنوع نقول برّه التغطية');
    expect(hits.where((p) => p.endsWith('/location/resolve')), isEmpty,
        reason: 'النداء ما اتبعتش أصلًا لما القراية فشلت');
  });

  testWidgets('فشل نداء السيرفر: رسالة الاتصال الحقيقية', (t) async {
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/location/resolve')) {
            throw http.ClientException('down');
          }
          return http.Response('{}', 200);
        }));
    GeolocatorPlatform.instance = _Geo(failFix: false);

    await _pump(t);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(find.text(_serverMsg), findsOneWidget);
    expect(find.text(_locationMsg), findsNothing,
        reason: 'القراية نجحت — المشكلة في النداء مش في الـGPS');
    expect(find.text(_outsideMsg), findsNothing,
        reason: 'السيرفر ما قالش «مفيش منطقة»، قال خطأ');
  });
}
