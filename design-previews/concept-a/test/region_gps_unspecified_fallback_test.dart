// «مفيش منطقة عند موقعك» ما بقتش طريق مسدود.
//
// قبل التعديل: التحديد بالـGPS لو رجّع state=unspecified كانت الشاشة بتعرض
// كارت «إحنا لسه مش شغالين في منطقتك» وزر «اختار من المناطق المفعّلة» —
// خطوة زيادة على عميل جديد (والزائر بيتحبس قصادها لأن شاشة المنطقة بوابة
// إجبارية لأول فتح، main.dart).
//
// بعد التعديل: الشجرة بتفتح في نفس الخطوة، وفوقها سطر واحد بيقول السبب.
//   flutter test test/region_gps_unspecified_fallback_test.dart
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

const _regions = '{"items":[{"id":11,"name":"الدقي","level":"zone","has_children":false},'
    '{"id":12,"name":"المهندسين","level":"zone","has_children":false}]}';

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

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// [resolveBody] = رد /location/resolve اللي بنختبره.
void _wire(Map<String, String> hits, String resolveBody) {
  final client = MockClient((req) async {
    final p = req.url.path;
    hits[p] = req.body;
    if (p.endsWith('/regions')) return _j(_regions);
    if (p.endsWith('/location/resolve')) return _j(resolveBody);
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

void main() {
  setUp(() {
    GeolocatorPlatform.instance = _FakeGeo();
  });

  tearDown(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.currentRegion = null;
  });

  testWidgets('GPS رجّع unspecified: شجرة المناطق بتفتح على طول + سطر السبب',
      (t) async {
    final hits = <String, String>{};
    _wire(hits, '{"state":"unspecified","region":null,"distance_km":null}');
    await _bootGuest(t);

    expect(find.byType(RegionScreen), findsOneWidget,
        reason: 'أول فتح: شاشة المنطقة بوابة إجبارية');

    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(find.text('الدقي'), findsOneWidget,
        reason: 'الشجرة لازم تكون مفتوحة في نفس الخطوة من غير ضغطة زيادة');
    expect(find.text('موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة'),
        findsOneWidget,
        reason: 'سطر صغير فوق الشجرة بيقول السبب');
    expect(find.text('إحنا لسه مش شغالين في منطقتك'), findsNothing,
        reason: 'الكارت المسدود القديم مش المفروض يظهر');
    expect(find.text('اختار من المناطق المفعّلة'), findsNothing,
        reason: 'مفيش زر زيادة بين العميل وبين اختيار منطقته');
    expect(hits.keys.any((k) => k.endsWith('/regions')), isTrue,
        reason: 'الشجرة بتيجي من GET /regions');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('GPS رجّع clear: اقتراح المنطقة زي ما هو، ومفيش شجرة',
      (t) async {
    final hits = <String, String>{};
    _wire(
        hits,
        '{"state":"clear","region":{"id":12,"name":"المهندسين","level":"zone",'
            '"has_children":false},"distance_km":0.4}');
    await _bootGuest(t);

    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);

    expect(find.text('المهندسين'), findsWidgets,
        reason: 'الاقتراح من رد السيرفر (الاسم ممكن يتكرر في الكارت والتأكيد)');
    expect(find.text('الدقي'), findsNothing,
        reason: 'مفيش شجرة لما التحديد نجح');
    expect(find.text('موقعك الحالي برّه المناطق المفعّلة — اختار منطقتك من القايمة'),
        findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
