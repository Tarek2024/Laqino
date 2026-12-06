// مسار الزائر في المناطق: قايمة حقيقية من السيرفر، GPS بدون جلسة، مسح
// الاختيار المحلي، ودفع المنطقة للسيرفر أول دخول.
//   flutter test test/region_guest_flow_test.dart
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
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/i18n.dart';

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
          longitude: 30.94,
          latitude: 31.115,
          timestamp: DateTime.now(),
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0);
}

http.Response _j(String b, [int code = 200]) => http.Response.bytes(
    utf8.encode(b), code,
    headers: {'content-type': 'application/json; charset=utf-8'});

/// بنستنى الشرط نفسه بدل عدد ثابت من الـpumps: الشاشة بتخلص لما الحالة
/// توصل، مش بعد مدة معيّنة (اللي بتتغير مع سرعة الـCI).
Future<void> _waitFor(WidgetTester t, bool Function() done,
    {Duration limit = const Duration(seconds: 20)}) async {
  final end = DateTime.now().add(limit);
  while (DateTime.now().isBefore(end)) {
    if (done()) return;
    await t.pump(const Duration(milliseconds: 50));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
}

Future<void> _fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

const _roots = '{"items":[{"id":1,"name":"مصر","name_ar":"مصر","name_en":"Egypt",'
    '"level":"country","has_children":true}]}';

bool _shown(String text) => find.text(text).evaluate().isNotEmpty;

void main() {
  setUp(() {
    live.active = false;
    live.activeRegion = null;
    live.client = api.LaqinoApi(base: 'http://127.0.0.1:9');
  });

  test('الزائر بياخد قايمة المناطق الحقيقية من السيرفر مش القايمة الفاضية',
      () async {
    var calls = 0;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          calls++;
          return _j(_roots);
        }));
    final rows = await live.loadRegions();
    expect(calls, 1, reason: 'الزائر بيسأل السيرفر');
    expect(rows.length, 1);
    expect(rows.first.nameAr, 'مصر');
    expect(rows.first.levelName, 'country');
  });

  test('clearRegion: بيمسح الاختيار المحلي من الذاكرة ومن التخزين', () async {
    SharedPreferences.setMockInitialValues({
      'saved_region_id': 14,
      'saved_region_path': 'كفر الشيخ — الرياض',
      'saved_region_name_ar': 'الرياض',
    });
    live.activeRegion = const Region(14, 'الرياض', level: 2, levelName: 'markaz');
    await live.clearRegion();
    expect(live.activeRegion, isNull);
    final p = await SharedPreferences.getInstance();
    expect(p.getInt('saved_region_id'), isNull);
    expect(p.getString('saved_region_path'), isNull);
  });

  testWidgets('زائر بدون جلسة: GPS بيروح للسيرفر ويقترح منطقة حقيقية',
      (t) async {
    final hits = <String>[];
    live.active = false; // زائر — مفيش توكن
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          hits.add(req.url.path);
          if (req.url.path.endsWith('/location/resolve')) {
            return _j('{"state":"clear","distance_km":0.6,"region":'
                '{"id":14,"name":"مركز كفر الشيخ","name_ar":"مركز كفر الشيخ",'
                '"level":"markaz","has_children":false}}');
          }
          if (req.url.path.endsWith('/regions')) return _j(_roots);
          return _j('{"items":[]}');
        }));
    GeolocatorPlatform.instance = _FakeGeo();
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    await _fonts(t);
    live.currentRegion = null;
    await t.pumpWidget(const LaqinoConceptA());
    await _waitFor(t, () => _shown('تصفح كضيف'));
    expect(_shown('تصفح كضيف'), isTrue, reason: 'شاشة الدخول ظهرت');
    await t.tap(find.text('تصفح كضيف'));
    await _waitFor(t, () => find.byType(RegionScreen).evaluate().isNotEmpty);

    expect(find.byType(RegionScreen), findsOneWidget);
    await t.tap(find.byIcon(Icons.my_location_outlined));
    // بنستنى النداء نفسه يوصل السيرفر، وبعدها الكارت يظهر
    await _waitFor(
        t, () => hits.any((p) => p.endsWith('/location/resolve')));
    await _waitFor(t, () => _shown('دي منطقتك؟'));

    expect(hits.any((p) => p.endsWith('/location/resolve')), isTrue,
        reason: 'الزائر بيبعت موقعه للسيرفر زي المسجّل');
    expect(_shown('دي منطقتك؟'), isTrue,
        reason: 'الحالة clear = كارت تأكيد للمنطقة الحقيقية');
    expect(live.activeRegion, isNull,
        reason: 'الاقتراح مش تسجيل — العميل هو اللي بيأكد');
    live.currentRegion = null;
    await t.pumpWidget(const SizedBox());
    await t.pump();
  });

  test('أول دخول: المنطقة المختارة محليًا بتتبعت للسيرفر مرة واحدة', () async {
    final posts = <String>[];
    live.active = true;
    live.activeRegion = const Region(14, 'الرياض', level: 2, levelName: 'markaz');
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me/region')) {
            posts.add(req.body);
            return _j('{"ok":true}');
          }
          if (p.endsWith('/me')) return _j('{"name":"عميل","region_id":null}');
          return _j('{"items":[]}');
        }));
    await live.refreshAccount();
    expect(posts.length, 1, reason: 'بنبعتها مرة واحدة');
    expect(posts.first, contains('"region_id":14'));

    // والسيرفر رفضها (400) => بنمسح الاختيار المحلي، مفيش إعادة محاولة
    live.activeRegion = const Region(14, 'الرياض', level: 2, levelName: 'markaz');
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me/region')) {
            return _j('{"error":"المنطقة غير مفعّلة"}', 400);
          }
          if (p.endsWith('/me')) return _j('{"name":"عميل","region_id":null}');
          return _j('{"items":[]}');
        }));
    await live.refreshAccount();
    expect(live.activeRegion, isNull, reason: 'الرفض النهائي بيمسح الاختيار');
  });

  test('دفع المنطقة بـ401: خروج + إشارة للواجهة (مش خروج صامت)', () async {
    var ticks = 0;
    void onTick() => ticks++;
    unauthorizedTick.addListener(onTick);
    addTearDown(() => unauthorizedTick.removeListener(onTick));

    live.active = true;
    live.activeRegion = const Region(14, 'الرياض', level: 2, levelName: 'markaz');
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me/region')) return _j('{"error":"unauthorized"}', 401);
          if (p.endsWith('/me')) return _j('{"name":"عميل","region_id":null}');
          return _j('{"items":[]}');
        }));
    await live.refreshAccount();
    expect(ticks, 1, reason: 'الواجهة بتعرف إن الجلسة وقعت وترجّعه للدخول');
    expect(live.active, isFalse, reason: 'خرج من الجلسة');
  });
}
