// الاختيار اليدوي ما بيموتش في «مفيش مناطق أدق تحتها».
//
// قبل الإصلاح: كل markaz بتتحسب «ليها أولاد» من الـlevel (data.dart:467-472)،
// والسيرفر بيرجع [] لأن المركز آخر مستوى → شاشة فاضية وضغطة زيادة.
// بعد الإصلاح: الأولاد الفاضية = آخر مستوى، والمنطقة بتتختار على طول.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/region.dart';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

class _NoGeo extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
}

void main() {
  tearDown(() => live.active = false);

  testWidgets('markaz بأولاد فاضية: بيتختار على طول ومفيش شاشة فاضية',
      (t) async {
    final calls = <String>[];
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          calls.add('${req.url.path}?${req.url.query}');
          if (p.endsWith('/regions') && req.url.query.contains('parent_id=3')) {
            return _j('{"items":[]}');
          }
          if (p.endsWith('/regions')) {
            // شكل الإنتاج: مفيش has_children خالص، فالعميل بيشتقها من الـlevel.
            return _j('{"items":[{"id":3,"name":"مركز الرياض","level":"markaz"}]}');
          }
          return http.Response('{"items":[]}', 200);
        }));
    GeolocatorPlatform.instance = _NoGeo();
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl, child: const RegionScreen())));
    await t.pump();

    await t.tap(find.text('أو اختار منطقتك بنفسك'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    expect(find.text('مركز الرياض'), findsOneWidget);

    await t.tap(find.text('مركز الرياض'));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
    }

    expect(calls.any((c) => c.contains('parent_id=3')), isTrue,
        reason: 'الضغطة سألت السيرفر عن أولاد المركز');
    expect(find.text('أيوه، دي منطقتي'), findsOneWidget,
        reason: 'المركز اتختار على طول — مفيش ضغطة زيادة على «اختر «X»»');
  });
}
