// Connected check for group 8: courier release + avatar + ratings + public profile.
//   API_URL=http://127.0.0.1:8099 flutter test test/courier_extras_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

// 1x1 PNG
const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('المندوب: التخلي عن طلب + صورة + تقييمات + بروفايل', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final cust = api.LaqinoApi(base: url);
    final cour = api.LaqinoApi(base: url);
    late int oid;
    late int courierId;
    await t.runAsync(() async {
      await cust.login('01199200001', 'password1');
      await cour.login('01199100031', 'password1');
      final st = await cour.courierStatus();
      courierId = (st['user_id'] as num).toInt();
      if (st['receiving'] != true) await cour.courierSetOnline(true);
      await cour.courierHeartbeat();
      final region = (st['region_id'] as num?)?.toInt() ?? 3;
      final o = await cust.createDeliveryOrder(
          regionId: region,
          pickupText: 'من هنا',
          dropoffText: 'لهنا',
          requestKey: 'rel-${DateTime.now().microsecondsSinceEpoch}');
      oid = (o['id'] as num).toInt();
      await cour.courierHeartbeat();
      await cour.courierAcceptOrder(oid);
      // الصورة الشخصية: رفع + ربط + قراءة من السيرفر
      final fid = await cour.uploadFileBase64(_png);
      await cour.courierSetAvatar(fid);
      final st2 = await cour.courierStatus();
      expect(st2['has_avatar'], isTrue);
      final prof = await cour.courierProfile(courierId);
      expect(prof['has_photo'], isTrue);
    });
    live.client = cour;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(textDirection: TextDirection.rtl, child: const CourierDashboardScreen())));
    for (var i = 0; i < 30; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('courier_change_avatar')), findsOneWidget);
    await t.tap(find.text('طلبي الحالي'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('courier_release_btn')), findsOneWidget);
    await t.tap(find.byKey(const Key('courier_release_btn')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('اتخلى'));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 60));
    }
    await t.runAsync(() async {
      final mine = await cour.courierOrders();
      expect(mine.whereType<Map>().any((x) => (x['id'] as num).toInt() == oid), isFalse,
          reason: 'الطلب لازم يخرج من طلبات المندوب بعد التخلي');
      final r = await cour.courierRatings();
      expect(r, isA<List>());
      try { await cust.raw('POST', '/delivery/orders/$oid/cancel', {}); } catch (_) {} // تنضيف: عشان حد الطلبات المفتوحة
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
