// كل نوع إشعار من السيرفر (domains/fcm.py → TEXTS) بيفتح شاشته، والتطبيق
// مفتوح البانر بيظهر والضغط عليه بيفتح نفس الشاشة.
//   flutter test test/push_routing_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/chat_list.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/inquiries_live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/screens/my_listings_live.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/shop_dashboard.dart';

Widget app() => MaterialApp(
      navigatorKey: Push.navigatorKey,
      scaffoldMessengerKey: Push.messengerKey,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Scaffold(body: Center(child: Text('الرئيسية'))),
    );

/// يفتح نوع إشعار ويتأكد إن الشاشة الصح اتفتحت، وبعدين يقفلها (عشان
/// مؤقتات الشاشات (polling) تتلغي وميسبش الاختبار تايمر معلّق).
Future<void> expectOpens(WidgetTester t, Map<String, dynamic> data, Type screen) async {
  await t.pumpWidget(app());
  Push.openData(data);
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  expect(find.byType(screen), findsOneWidget, reason: 'data=$data');
  Push.navigatorKey.currentState!.pop();
  await t.pump();
  // شاشات الديمو بتحمّل بعد 900ms — لازم الوقت يعدّي قبل نهاية الاختبار
  // عشان مايفضلش تايمر معلّق.
  await t.pump(const Duration(seconds: 2));
}

void main() {
  testWidgets('order: طلب جديد للمندوب يفتح لوحة المندوب', (t) async {
    await expectOpens(t, {'kind': 'order'}, CourierDashboardScreen);
  });

  testWidgets('order برقم الطلب: اللوحة تفتح على تاب «متاح» والطلب مبروز',
      (t) async {
    await t.pumpWidget(app());
    Push.openData({'kind': 'order', 'oid': '55', 'oid_kind': 'delivery'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final screen =
        t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
    expect(screen.initialTab, 0, reason: 'الطلب المتاح في تاب «متاح»');
    expect(screen.focusOrderId, 55, reason: 'الطلب اللي جاله إشعار لازم يبرز');
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('chat برقم المحادثة: بيفتح المحادثة نفسها', (t) async {
    await t.pumpWidget(app());
    Push.openData({'kind': 'chat', 'oid': '9', 'oid_kind': 'chat'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    final screen = t.widget<ChatListScreen>(find.byType(ChatListScreen));
    expect(screen.openThreadId, 9);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('order_update: يفتح تتبع نفس الطلب (توصيل عادي)', (t) async {
    await expectOpens(t, {'kind': 'order_update', 'oid': '77', 'oid_kind': 'delivery'}, DeliveryLiveTrackingPage);
  });

  testWidgets('order_update: يفتح تتبع نفس الطلب (سلة)', (t) async {
    await expectOpens(t, {'kind': 'order_update', 'oid': '91', 'oid_kind': 'cart'}, LiveTrackingPage);
  });

  testWidgets('shop_update / product_update: يفتحوا طلباتي', (t) async {
    await expectOpens(t, {'kind': 'shop_update'}, MyDeliveryOrdersPage);
    await expectOpens(t, {'kind': 'product_update'}, MyProductOrdersPage);
  });

  testWidgets('product: طلب منتجات جديد يفتح لوحة الصيدلية', (t) async {
    await expectOpens(t, {'kind': 'product'}, PharmacyDashboardScreen);
  });

  testWidgets('shop: طلب جديد يفتح لوحة المحل', (t) async {
    await expectOpens(t, {'kind': 'shop'}, ShopDashboardScreen);
  });

  testWidgets('inquiry: استفسار دواء جديد يفتح تاب الاستفسارات في لوحة الصيدلية', (t) async {
    await expectOpens(t, {'kind': 'inquiry', 'url': '/pharmacy.html'}, PharmacyDashboardScreen);
  });

  testWidgets('medical: نسخة الصيدلية تفتح لوحة الصيدلية، والعميل شاشة الإشعارات', (t) async {
    await expectOpens(t, {'kind': 'medical', 'url': '/pharmacy.html'}, PharmacyDashboardScreen);
    await expectOpens(t, {'kind': 'medical', 'url': '/'}, NotificationsScreen);
  });

  testWidgets('medical برقم الروشتة: يفتح الروشتة نفسها مش الإشعارات', (t) async {
    // الشكل اللي السيرفر بيبعته فعلًا: oid كنص + oid_kind='prescription'
    await expectOpens(t, {'kind': 'medical', 'url': '/', 'oid': '12', 'oid_kind': 'prescription'}, RxDetailScreen);
    await expectOpens(t, {'kind': 'medical', 'url': '/', 'rx_id': '12'}, RxDetailScreen);
    await expectOpens(t, {'kind': 'medical', 'url': '/', 'oid': '12'}, RxDetailScreen);
    // نوع طلب توصيل/منتجات مش روشتة → شاشة الإشعارات زي الأول
    await expectOpens(t,
        {'kind': 'medical', 'url': '/', 'oid': '12', 'oid_kind': 'delivery'}, NotificationsScreen);
  });

  testWidgets('chat: يفتح المحادثات', (t) async {
    await expectOpens(t, {'kind': 'chat'}, ChatListScreen);
  });

  testWidgets('market: يفتح إعلاناتي', (t) async {
    await expectOpens(t, {'kind': 'market', 'url': '/market.html'}, MyListingsPage);
  });

  testWidgets('نوع مش معروف: شاشة الإشعارات مش الرئيسية', (t) async {
    await expectOpens(t, {'kind': 'something_new'}, NotificationsScreen);
  });

  testWidgets('التطبيق مفتوح: البانر بيظهر والضغط عليه يفتح الشاشة', (t) async {
    await t.pumpWidget(app());
    Push.showBanner(title: 'لاقينو', body: 'عندك طلب جديد', data: {'kind': 'chat'});
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('push_banner')), findsOneWidget);
    await t.tap(find.byKey(const Key('push_banner_open')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.byType(ChatListScreen), findsOneWidget);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await t.pump(const Duration(seconds: 2));
  });
}
