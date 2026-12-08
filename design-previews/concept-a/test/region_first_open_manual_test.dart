// أول فتح من الشاشة نفسها: العميل بيختار منطقته بإيده من القايمة، أو
// الـGPS بيقترح منطقة وهو بيأكدها. الاختيار هو اللي بيحرّر التابات.
//
// ٩ ديسمبر ٢٠٢٦: التست ده كان بيدخل بـ«تصفح كضيف» وبعدين يتوقع POST
// /me/region. قبل وضع الزائر كان الزرار ده بيدّي جلسة فعلية (onLogin)،
// فكان النداء بيتبعت. بعد وضع الزائر بقى الزائر من غير حساب، والنداء
// محتاج جلسة (server.py: self.need(u))، فبقى بيتبعت في حالتين بس:
//   1) عميل مسجّل بيختار منطقته → بينبعث فورًا.
//   2) زائر اختار منطقته محليًا → بينبعث أول دخول/تسجيل (refreshAccount).
// الاتنين متغطيين تحت.
//   flutter test test/region_first_open_manual_test.dart
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/i18n.dart';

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

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// [signedIn] = عميل عنده جلسة (توكن)؛ false = زائر من غير حساب.
void _wire(Map<String, String> hits, {bool signedIn = true}) {
  final client = MockClient((req) async {
    final p = req.url.path;
    hits[p] = req.body;
    if (p.endsWith('/regions')) return _j(_regions);
    if (p.endsWith('/me/region')) return http.Response('{"ok":true}', 200);
    if (p.endsWith('/me')) {
      return _j('{"id":1,"name":"عميل","phone":"01000000000",'
          '"role":"customer","region_id":null}');
    }
    if (p.endsWith('/location/resolve')) {
      return _j('{"state":"clear","region":{"id":12,"name":"المهندسين","level":"zone","has_children":false}}');
    }
    return http.Response('{"items":[]}', 200);
  });
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
  live.client.token = signedIn ? 'test-token' : null;
  live.active = signedIn;
  live.guest = false;
}

Future<void> _boot(WidgetTester t, {bool signedIn = true}) async {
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
  if (!signedIn) {
    // الزائر بيدخل من زرار «تصفح كضيف»؛ المسجّل بيدخل على طول بالتوكن.
    await t.ensureVisible(find.text('تصفح كضيف'));
    await t.tap(find.text('تصفح كضيف'));
  }
  await _settle(t);
}

Future<void> _pickFromList(WidgetTester t) async {
  await t.tap(find.text('أو اختار منطقتك بنفسك'));
  await _settle(t);
  expect(find.text('الدقي'), findsOneWidget,
      reason: 'القايمة جاية من السيرفر (GET /regions)');
  await t.tap(find.text('الدقي'));
  await _settle(t);
  await t.tap(find.text('أيوه، دي منطقتي'));
  await _settle(t);
}

void main() {
  tearDown(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.currentRegion = null;
  });

  testWidgets('عميل مسجّل: اختيار المنطقة بيتبعت للسيرفر فورًا (POST /me/region)',
      (t) async {
    final hits = <String, String>{};
    _wire(hits);
    await _boot(t);

    expect(find.byType(RegionScreen), findsOneWidget,
        reason: 'مفيش منطقة محفوظة = شاشة الاختيار قبل أي تاب');
    expect(find.byType(HomeTab), findsNothing);

    await t.tap(find.text('أو اختار منطقتك بنفسك'));
    await _settle(t);

    expect(find.text('الدقي'), findsOneWidget,
        reason: 'القايمة جاية من السيرفر (GET /regions)');
    expect(hits.keys.any((k) => k.endsWith('/regions')), isTrue);

    await t.tap(find.text('الدقي'));
    await _settle(t);
    expect(live.activeRegion, isNull,
        reason: 'مجرد اللمس على الصف مش حفظ — لازم التأكيد');
    await t.tap(find.text('أيوه، دي منطقتي'));
    await _settle(t);

    expect(hits.keys.any((k) => k.endsWith('/me/region')), isTrue,
        reason: 'الاختيار بيتبعت للسيرفر (POST /me/region)');
    expect(hits.entries.firstWhere((e) => e.key.endsWith('/me/region')).value,
        contains('"region_id":11'));
    expect(live.activeRegion?.id, 11,
        reason: 'المنطقة اللي العميل دوس عليها هي اللي اتسجلت');
    expect(live.userRegionId, 11);
    expect(find.byType(RegionScreen), findsNothing);
    expect(find.byType(HomeTab), findsOneWidget,
        reason: 'بعد الاختيار الرئيسية تفتح على طول');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('زائر: الاختيار بيتحفظ محليًا، وبيروح للسيرفر أول ما يسجّل',
      (t) async {
    final hits = <String, String>{};
    _wire(hits, signedIn: false);
    await _boot(t, signedIn: false);

    expect(find.byType(RegionScreen), findsOneWidget);
    await _pickFromList(t);

    expect(live.activeRegion?.id, 11, reason: 'الزائر بيحفظ اختياره محليًا');
    expect(live.userRegionId, 11);
    expect(hits.keys.any((k) => k.endsWith('/me/region')), isFalse,
        reason: 'مفيش جلسة = مفيش نداء للسيرفر وقت الاختيار');
    expect(find.byType(HomeTab), findsOneWidget,
        reason: 'الزائر بيكمّل تصفح على طول بعد اختيار منطقته');

    // أول ما يدخل (أو يعمل حساب): المنطقة اللي اختارها بتتبعت للحساب مرة واحدة.
    await t.runAsync(() async {
      live.active = true;
      live.client.token = 'test-token';
      await live.refreshAccount();
    });
    expect(hits.keys.any((k) => k.endsWith('/me/region')), isTrue,
        reason: 'اختيار الزائر بيتبعت للسيرفر أول دخول (زي المسجّل بالظبط)');
    expect(hits.entries.firstWhere((e) => e.key.endsWith('/me/region')).value,
        contains('"region_id":11'));

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
