// شاشة المنطقة لازم تفرّق بين تلات حالات بدل حالة واحدة:
//   1) مقدرناش نجيب موقعك أصلاً (صلاحية/خدمة/timeout) → رسالة عن الموقع + «جرّب تاني» + الشجرة مفتوحة.
//   2) جبنا إحداثيات سليمة والسيرفر قال مفيش منطقة → «برّه المناطق المفعّلة» + الشجرة.
//   3) جبنا إحداثيات بس فيه مشكلة تانية (السيرفر وقع) → رسالة عامة + الشجرة.
// وممنوع تظهر «برّه المناطق المفعّلة» في الحالتين 1 و3.
//
//   flutter test test/region_gps_states_test.dart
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
import 'package:concept_a/screens/region.dart';

const _outsideLine =
    'موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة';
const _locationLine =
    'مقدرناش نجيب موقعك دلوقتي (الصلاحية أو إشارة الـGPS) — اختار منطقتك من القايمة، أو جرّب تاني.';
const _serverLine = 'حصلت مشكلة وإحنا بنحدد منطقتك — اختار منطقتك من القايمة';

const _regions = '{"items":[{"id":11,"name":"الدقي","level":"zone","has_children":false},'
    '{"id":12,"name":"المهندسين","level":"zone","has_children":false}]}';

/// GPS مزيّف بيتحكم فيه كل تست: خدمة/صلاحية/قراية.
class _FakeGeo extends GeolocatorPlatform {
  _FakeGeo({
    this.service = true,
    this.check = LocationPermission.whileInUse,
    this.request = LocationPermission.whileInUse,
    this.throwOnFix = false,
  });

  bool service;
  LocationPermission check;
  LocationPermission request;
  bool throwOnFix;

  @override
  Future<bool> isLocationServiceEnabled() async => service;

  @override
  Future<LocationPermission> checkPermission() async => check;

  @override
  Future<LocationPermission> requestPermission() async => request;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    if (throwOnFix) throw TimeoutException('8s');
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

/// [resolve] = دالة رد /location/resolve (نص JSON أو استثناء/خطأ HTTP).
void _wire(Map<String, String> hits, Future<http.Response> Function() resolve) {
  final client = MockClient((req) async {
    final p = req.url.path;
    hits[p] = req.body;
    if (p.endsWith('/regions')) return _j(_regions);
    if (p.endsWith('/location/resolve')) return resolve();
    if (p.endsWith('/me/region')) return http.Response('{"ok":true}', 200);
    if (p.endsWith('/me')) {
      return _j('{"id":1,"name":"عميل","phone":"01000000000",'
          '"role":"customer","region_id":null}');
    }
    return http.Response('{"items":[]}', 200);
  });
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
  live.client.token = null; // زائر: مفيش جلسة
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

Future<void> _tapGps(WidgetTester t) async {
  await t.tap(find.byIcon(Icons.my_location_outlined));
  await _settle(t);
}

void main() {
  tearDown(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.currentRegion = null;
  });

  testWidgets('حالة 1أ: صلاحية مرفوضة → رسالة موقع + «جرّب تاني» + شجرة مفتوحة',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo(
        check: LocationPermission.denied,
        request: LocationPermission.deniedForever);
    final hits = <String, String>{};
    _wire(hits, () async => _j('{"state":"clear","region":null,"distance_km":null}'));
    await _bootGuest(t);
    await _tapGps(t);

    expect(find.text('الدقي'), findsOneWidget, reason: 'الشجرة مفتوحة');
    expect(find.text(_locationLine), findsOneWidget, reason: 'رسالة الموقع');
    expect(find.byKey(const Key('region_gps_retry')), findsOneWidget,
        reason: 'زرار «جرّب تاني»');
    expect(find.text(_outsideLine), findsNothing,
        reason: 'ممنوع نقول برّه التغطية وإحنا ما جبناش موقع أصلاً');
    expect(hits.keys.any((k) => k.endsWith('/location/resolve')), isFalse,
        reason: 'من غير إحداثيات مفيش نداء سيرفر');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('حالة 1ب: الـGPS نفسه timeout → نفس الرسالة والزرار والشجرة',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo(throwOnFix: true);
    final hits = <String, String>{};
    _wire(hits, () async => _j('{"state":"clear","region":null,"distance_km":null}'));
    await _bootGuest(t);
    await _tapGps(t);

    expect(find.text('الدقي'), findsOneWidget);
    expect(find.text(_locationLine), findsOneWidget);
    expect(find.byKey(const Key('region_gps_retry')), findsOneWidget);
    expect(find.text(_outsideLine), findsNothing);
    expect(find.text('مقدرناش نحدد موقعك بالـGPS'), findsNothing,
        reason: 'الكارت المسدود القديم اتشال');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('حالة 1ج: «جرّب تاني» بيعيد المحاولة فعلاً وبينجح',
      (t) async {
    final geo = _FakeGeo(throwOnFix: true);
    GeolocatorPlatform.instance = geo;
    final hits = <String, String>{};
    _wire(
        hits,
        () async => _j('{"state":"clear","region":{"id":12,"name":"المهندسين",'
            '"level":"zone","has_children":false},"distance_km":0.4}'));
    await _bootGuest(t);
    await _tapGps(t);
    expect(find.byKey(const Key('region_gps_retry')), findsOneWidget);

    geo.throwOnFix = false; // المرة الجاية القراية بتنجح
    await t.tap(find.byKey(const Key('region_gps_retry')));
    await _settle(t);

    expect(hits.keys.any((k) => k.endsWith('/location/resolve')), isTrue,
        reason: 'الزرار رجع نادى السيرفر بإحداثيات حقيقية');
    expect(find.text('المهندسين'), findsWidgets,
        reason: 'اقتراح المنطقة ظهر بعد المحاولة التانية');
    expect(find.text(_locationLine), findsNothing,
        reason: 'رسالة الفشل اتشالت بعد النجاح');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('حالة 2: إحداثيات سليمة والسيرفر قال مفيش منطقة → برّه التغطية',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo();
    final hits = <String, String>{};
    _wire(hits,
        () async => _j('{"state":"unspecified","region":null,"distance_km":null}'));
    await _bootGuest(t);
    await _tapGps(t);

    expect(hits.keys.any((k) => k.endsWith('/location/resolve')), isTrue,
        reason: 'النداء اتعمل بإحداثيات سليمة');
    expect(find.text(_outsideLine), findsOneWidget);
    expect(find.text('الدقي'), findsOneWidget, reason: 'الشجرة مفتوحة');
    expect(find.byKey(const Key('region_gps_retry')), findsNothing,
        reason: 'الموقع اتحصل عليه؛ المشكلة في التغطية مش في القراية');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('حالة 3: السيرفر وقع → رسالة عامة + شجرة، ومفيش «برّه التغطية»',
      (t) async {
    GeolocatorPlatform.instance = _FakeGeo();
    final hits = <String, String>{};
    _wire(hits, () async => http.Response('{"detail":"boom"}', 500));
    await _bootGuest(t);
    await _tapGps(t);

    expect(hits.keys.any((k) => k.endsWith('/location/resolve')), isTrue);
    expect(find.text(_serverLine), findsOneWidget, reason: 'رسالة عامة');
    expect(find.text('الدقي'), findsOneWidget, reason: 'الشجرة مفتوحة');
    expect(find.text(_outsideLine), findsNothing,
        reason: 'السيرفر ما قالش «مفيش منطقة»، قال خطأ');
    expect(find.byKey(const Key('region_gps_retry')), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
