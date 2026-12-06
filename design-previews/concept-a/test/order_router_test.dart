// Order-type routing check: the same order must land on the same tracking
// screen from every entry point (push / notifications / checkout / my orders).
//   API_URL=http://127.0.0.1:8099 flutter test test/order_router_test.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/order_router.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/delivery_live.dart';

void main() {
  final url = Platform.environment['API_URL'];

  test('نوع الطلب: cart_order/oid_kind=cart → سلة، order/delivery → توصيل عادي', () {
    expect(orderKindOf(refType: 'cart_order'), OrderKind.cart);
    expect(orderKindOf(refType: 'order'), OrderKind.delivery);
    expect(orderKindOf(oidKind: 'cart'), OrderKind.cart);
    expect(orderKindOf(oidKind: 'delivery'), OrderKind.delivery);
    expect(orderKindOf(), OrderKind.delivery);
  });

  test('كل نوع طلب ليه شاشة واحدة بس، مهما كان المدخل', () {
    expect(trackingScreenFor(7, OrderKind.cart), isA<LiveTrackingPage>());
    expect(trackingScreenFor(190, OrderKind.delivery), isA<DeliveryLiveTrackingPage>());
    // نفس النوع اللي جاي من الإشعار (ref_type) أو من البوش (oid_kind)
    expect(trackingScreenFor(7, orderKindOf(refType: 'cart_order')), isA<LiveTrackingPage>());
    expect(trackingScreenFor(190, orderKindOf(refType: 'order')), isA<DeliveryLiveTrackingPage>());
    expect(trackingScreenFor(7, orderKindOf(oidKind: 'cart')), isA<LiveTrackingPage>());
    expect(trackingScreenFor(190, orderKindOf(oidKind: 'delivery')), isA<DeliveryLiveTrackingPage>());
  });

  testWidgets('إشعارات السيرفر: السلة مربوط بـ cart_order والتوصيل بـ order', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'));
    await fl.load();
    await t.runAsync(() async {
      final cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      final n = await cust.notifications();
      final items = ((n['items'] as List?) ?? const []).whereType<Map>().toList();
      final cartNotes = items.where((x) => '${x['ref_type']}' == 'cart_order').toList();
      final plainNotes = items.where((x) => '${x['ref_type']}' == 'order').toList();
      print('notifications: cart_order=${cartNotes.length} order=${plainNotes.length} total=${items.length}');
      expect(items, isNotEmpty);
      if (cartNotes.isNotEmpty) {
        expect(orderKindOf(refType: '${cartNotes.first['ref_type']}'), OrderKind.cart);
        expect(trackingScreenFor((cartNotes.first['ref_id'] as num).toInt(),
            orderKindOf(refType: 'cart_order')), isA<LiveTrackingPage>());
      }
      if (plainNotes.isNotEmpty) {
        expect(orderKindOf(refType: '${plainNotes.first['ref_type']}'), OrderKind.delivery);
        expect(trackingScreenFor((plainNotes.first['ref_id'] as num).toInt(),
            orderKindOf(refType: 'order')), isA<DeliveryLiveTrackingPage>());
      }
      expect(cartNotes.length + plainNotes.length, greaterThan(0),
          reason: 'لازم يبقى فيه إشعار طلب واحد على الأقل مربوط بنوعه');
    });
  });
}
