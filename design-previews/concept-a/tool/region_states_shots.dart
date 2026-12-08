// لقطات الشاشات التلاتة لشاشة المنطقة (رندر حقيقي للودجتس بخط Cairo، 430x932 @2x).
//   SHOTS_DIR=/tmp/qa-region-shots FLUTTER_ROOT=/tmp/flutter flutter test --no-pub test/qa_region_states_shots_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/theme.dart';

const _k = Key('shot');
final Directory _dir = Directory(
    Platform.environment['SHOTS_DIR'] ?? '${Directory.systemTemp.path}/qa-region')
  ..createSync(recursive: true);

Widget _frame(Widget child) => RepaintBoundary(
      key: _k,
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: child),
      ),
    );

String _iconFont() {
  final root = Platform.environment['FLUTTER_ROOT'];
  const rel = 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (root != null && File('$root/$rel').existsSync()) return '$root/$rel';
  throw StateError('MaterialIcons not found');
}

class _Geo extends GeolocatorPlatform {
  _Geo({this.service = true, this.throwAll = false});
  final bool service;
  final bool throwAll;
  @override
  Future<bool> isLocationServiceEnabled() async => service;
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
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async {
    if (throwAll) throw TimeoutException('gps');
    return Position(
        longitude: 30.928087,
        latitude: 31.31481,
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

// شجرة زي الإنتاج بالظبط: مصر → كفر الشيخ → مركز الرياض → [] (ومفيش has_children
// في الردود، فالعميل بيشتقها من الـlevel).
void _wire(String resolveBody) {
  live.client = api.LaqinoApi(
      base: 'http://127.0.0.1:9',
      client: MockClient((req) async {
        final p = req.url.path;
        if (p.endsWith('/regions') && req.url.query.contains('parent_id=3')) {
          return _j('{"items":[]}');
        }
        if (p.endsWith('/regions') && req.url.query.contains('parent_id=2')) {
          return _j('{"items":[{"id":3,"name":"مركز الرياض","level":"markaz"}]}');
        }
        if (p.endsWith('/regions') && req.url.query.contains('parent_id=1')) {
          return _j('{"items":[{"id":2,"name":"كفر الشيخ","level":"governorate"}]}');
        }
        if (p.endsWith('/regions')) {
          return _j('{"items":[{"id":1,"name":"مصر","level":"country"}]}');
        }
        if (p.endsWith('/location/resolve')) return _j(resolveBody);
        if (p.endsWith('/me/region')) return http.Response('{"ok":true}', 200);
        return http.Response('{"items":[]}', 200);
      }));
}

Future<void> _boot(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final icon = File(_iconFont());
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icon.readAsBytesSync()))))
      .load();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.active = false;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 60));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
  }
  await t.pump(const Duration(milliseconds: 60));
}

Future<void> _shot(WidgetTester t, String name) async {
  final e = t.takeException();
  if (e != null) fail('استثناء أثناء الرسم في $name: $e');
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_k));
  await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${_dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  final texts = <String>[];
  for (final el in find.byType(Text).evaluate()) {
    final d = (el.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) texts.add(d.trim());
  }
  // ignore: avoid_print
  print('SHOT $name :: ${_dir.path}/$name.png :: ${texts.take(25).join(" | ")}');
}

void main() {
  tearDown(() => live.active = false);

  testWidgets('1: فشل قراية الموقع', (t) async {
    _wire('{"state":"clear","region":null,"distance_km":null}');
    GeolocatorPlatform.instance = _Geo(throwAll: true);
    await _boot(t);
    await t.pumpWidget(_frame(const RegionScreen()));
    await t.pump();
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);
    await _shot(t, '01-location-failed');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('2: برّه التغطية', (t) async {
    _wire('{"state":"unspecified","region":null,"distance_km":null}');
    GeolocatorPlatform.instance = _Geo();
    await _boot(t);
    await t.pumpWidget(_frame(const RegionScreen()));
    await t.pump();
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);
    await _shot(t, '02-outside-coverage');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('2ب: محافظة معروفة ومفيش فيها مركز مفعّل (uncovered)', (t) async {
    _wire('{"state":"uncovered","region":null,"distance_km":null,'
        '"governorate":{"slug":"eg-cai","name_ar":"القاهرة","name_en":null}}');
    GeolocatorPlatform.instance = _Geo();
    await _boot(t);
    await t.pumpWidget(_frame(const RegionScreen()));
    await t.pump();
    await t.tap(find.byIcon(Icons.my_location_outlined));
    await _settle(t);
    await _shot(t, '02b-uncovered-cairo');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('3: الاختيار اليدوي على مركز الرياض', (t) async {
    _wire('{"state":"unspecified","region":null,"distance_km":null}');
    GeolocatorPlatform.instance = _Geo(service: false);
    await _boot(t);
    await t.pumpWidget(_frame(const RegionScreen()));
    await t.pump();
    await t.tap(find.text('أو اختار منطقتك بنفسك'));
    await _settle(t);
    await t.tap(find.text('مصر'));
    await _settle(t);
    await t.tap(find.text('كفر الشيخ'));
    await _settle(t);
    await t.tap(find.text('مركز الرياض'));
    await _settle(t);
    await _shot(t, '03-manual-markaz');
    await t.pumpWidget(const SizedBox());
  });
}
