// بوش: cart_update / community / order_update الصيدلية / order_update من غير oid.
//   flutter test test/push_routing_more_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

Widget app() => MaterialApp(
      navigatorKey: Push.navigatorKey,
      scaffoldMessengerKey: Push.messengerKey,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Scaffold(body: Center(child: Text('الرئيسية'))),
    );

Future<void> open(WidgetTester t, Map<String, dynamic> data) async {
  await t.pumpWidget(app());
  Push.openData(data);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

Future<void> close(WidgetTester t) async {
  Push.navigatorKey.currentState!.pop();
  await t.pump();
  await t.pump(const Duration(seconds: 2));
}

Future<void> expectOpens(
    WidgetTester t, Map<String, dynamic> data, Type screen) async {
  await open(t, data);
  expect(find.byType(screen), findsOneWidget, reason: 'data=$data');
  await close(t);
}

void main() {
  tearDown(() {
    live.canCourier = false;
    live.userRole = null;
    live.active = false;
  });

  testWidgets('cart_update للعميل: يفتح تتبع السلة بنفس الرقم', (t) async {
    await open(t, {'kind': 'cart_update', 'url': '/', 'oid': '91', 'oid_kind': 'cart'});
    final s = t.widget<LiveTrackingPage>(find.byType(LiveTrackingPage));
    expect(s.orderId, 91);
    expect(find.byType(NotificationsScreen), findsNothing);
    await close(t);
  });

  testWidgets('cart_update للمندوب: اللوحة تفتح على طلب السلة نفسه',
      (t) async {
    live.canCourier = true;
    await open(t,
        {'kind': 'cart_update', 'url': '/', 'oid': '91', 'oid_kind': 'cart'});
    expect(find.byType(CourierDashboardScreen), findsOneWidget);
    final s = t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
    expect(s.focusCartOrderId, 91,
        reason: 'الإيقاظ لازم يودّي على طلب السلة 91 نفسه، مش تاب عام');
    expect(s.initialTab, 1);
    await close(t);
  });

  testWidgets('cart_update من غير oid: طلباتي مش شاشة الإشعارات', (t) async {
    await expectOpens(t, {'kind': 'cart_update'}, MyDeliveryOrdersPage);
  });

  testWidgets('community: يفتح صفحة الدايرة', (t) async {
    await open(t, {'kind': 'community', 'url': '/community.html'});
    expect(find.byType(CircleHomePage), findsOneWidget);
    expect(find.byType(NotificationsScreen), findsNothing);
    await close(t);
  });

  testWidgets('order_update للصيدلية (url=/pharmacy.html): تاب توصيلات الصيدلية مش تتبع العميل',
      (t) async {
    await open(t, {
      'kind': 'order_update',
      'url': '/pharmacy.html',
      'oid': '42',
      'oid_kind': 'delivery'
    });
    expect(find.byType(DeliveryLiveTrackingPage), findsNothing);
    final s = t.widget<PharmacyDashboardScreen>(find.byType(PharmacyDashboardScreen));
    expect(s.initialTab, 3);
    await close(t);
  });

  testWidgets('order_update للعميل (url=/): لسه يفتح التتبع', (t) async {
    await expectOpens(t,
        {'kind': 'order_update', 'url': '/', 'oid': '42', 'oid_kind': 'delivery'},
        DeliveryLiveTrackingPage);
  });

  testWidgets('order_update من غير oid لحساب مندوب: لوحة المندوب', (t) async {
    live.canCourier = true;
    await expectOpens(t, {'kind': 'order_update', 'url': '/'}, CourierDashboardScreen);
  });

  testWidgets('order_update من غير oid لعميل عادي: طلباتي', (t) async {
    await expectOpens(t, {'kind': 'order_update', 'url': '/'}, MyDeliveryOrdersPage);
  });

  testWidgets('courier_order: لوحة المندوب مع focusOrderId=oid', (t) async {
    live.canCourier = true;
    await open(t, {
      'kind': 'courier_order',
      'url': '/courier.html',
      'oid': '55',
      'oid_kind': 'delivery'
    });
    final s = t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
    expect(s.focusOrderId, 55);
    expect(find.byType(DeliveryLiveTrackingPage), findsNothing);
    await close(t);
  });

  testWidgets('delivery (طلب توصيل جديد): لوحة المندوب زي order', (t) async {
    live.canCourier = true;
    await open(t, {'kind': 'delivery', 'url': '/', 'oid': '77', 'oid_kind': 'delivery'});
    expect(find.byType(CourierDashboardScreen), findsOneWidget,
        reason: 'delivery كان بيقع على شاشة الإشعارات');
    final sc = t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
    expect(sc.focusOrderId, 77);
    await close(t);
  });

  testWidgets('delivery لحساب مش مندوب: شاشة الإشعارات مش اللوحة', (t) async {
    live.active = true; // حساب حقيقي مش مندوب: الفلتر بيمنع لوحة المندوب
    live.canCourier = false;
    await expectOpens(t, {'kind': 'delivery', 'url': '/', 'oid': '77'},
        NotificationsScreen);
  });
}
