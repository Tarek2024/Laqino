// الضغط على إشعار في شاشة الإشعارات يفتح الشاشة المناسبة لكل ref_type.
//   flutter test test/notif_tap_routes_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/chat_list.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/circle/request_detail_live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/inquiries_live.dart';
import 'package:concept_a/screens/delivery_dashboard_live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

Map<String, Object?> item(int id, String title, String refType, int refId,
        [String link = '']) =>
    {
      'id': id,
      'kind': 'x.$refType',
      'title': title,
      'body': '',
      'link': link,
      'ref_type': refType,
      'ref_id': refId,
      'created_at': 1,
      'read': true,
    };

class FakeNotifApi extends api.LaqinoApi {
  FakeNotifApi(this.items) : super(base: 'http://127.0.0.1:9');
  final List<Map<String, Object?>> items;
  @override
  Future<Map> notifications({int? limit, int? before}) async =>
      {'items': items, 'unread': 0, 'latest_id': 99};
  @override
  Future<void> notificationRead(int id) async {}
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Widget host(Widget w) => MaterialApp(
      navigatorKey: Push.navigatorKey,
      scaffoldMessengerKey: Push.messengerKey,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

/// يفتح الشاشة بإشعار واحد، يضغط عليه، ويرجّع الـfinder-check بعد الفتح.
Future<void> tapOpens(WidgetTester t, Map<String, Object?> n, void Function() check) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = FakeNotifApi([n]);
  live.active = true;
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(host(const NotificationsScreen()));
  await settle(t);
  await t.tap(find.text('${n['title']}'));
  await settle(t);
  check();
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 4));
}

void main() {
  testWidgets('inquiry للصيدلية: تاب الاستفسارات في لوحة الصيدلية مش شاشة العميل', (t) async {
    await tapOpens(t, item(20, 'استفسار دواء جديد في منطقتك', 'inquiry', 7, 'pharmacy'), () {
      expect(t.widget<PharmacyDashboardScreen>(find.byType(PharmacyDashboardScreen)).initialTab, 1);
    });
  });

  testWidgets('inquiry للعميل: قايمة «استعلاماتي»', (t) async {
    await tapOpens(t, item(21, 'صيدلية ردّت: الدواء متوفر', 'inquiry', 7, 'medical'), () {
      expect(find.byType(MedicineInquiriesPage), findsOneWidget);
    });
  });

  testWidgets('chat: يفتح المحادثة برقم ref_id', (t) async {
    await tapOpens(t, item(1, 'رسالة جديدة', 'chat', 9), () {
      expect(t.widget<ChatListScreen>(find.byType(ChatListScreen)).openThreadId, 9);
    });
  });

  testWidgets('topup: لوحة المندوب على تاب المحفظة', (t) async {
    await tapOpens(t, item(2, 'تم قبول شحن الرصيد', 'topup', 4, 'courier'), () {
      expect(t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen)).initialTab, 2);
    });
  });

  testWidgets('exchange (صيدلية): سوق الصيدليات تاب 4', (t) async {
    await tapOpens(t, item(3, 'تحديث إعلان الرواكد', 'exchange', 5, 'pharmacy'), () {
      expect(t.widget<PharmacyDashboardScreen>(find.byType(PharmacyDashboardScreen)).initialTab, 4);
    });
  });

  testWidgets('product_order للصيدلية: لوحة الصيدلية', (t) async {
    await tapOpens(t, item(4, 'طلب منتجات جديد', 'product_order', 6, 'pharmacy'), () {
      expect(find.byType(PharmacyDashboardScreen), findsOneWidget);
    });
  });

  testWidgets('product_order للعميل: طلبات المنتجات', (t) async {
    await tapOpens(t, item(5, 'تحديث طلب المنتجات', 'product_order', 6, 'orders'), () {
      expect(find.byType(MyProductOrdersPage), findsOneWidget);
    });
  });

  testWidgets('product (صيدلية): لوحة الصيدلية', (t) async {
    await tapOpens(t, item(6, 'تحديث منتج', 'product', 7, 'pharmacy'), () {
      expect(find.byType(PharmacyDashboardScreen), findsOneWidget);
    });
  });

  testWidgets('application / couriers: طلبات الانضمام', (t) async {
    await tapOpens(t, item(7, 'تم اعتماد حسابك', 'couriers', 3, 'courier'), () {
      expect(find.byType(JoinApplicationsPage), findsOneWidget);
    });
    await tapOpens(t, item(8, 'استلمنا طلب الانضمام', 'providers', 3, 'pharmacy'), () {
      expect(find.byType(JoinApplicationsPage), findsOneWidget);
    });
  });

  testWidgets('order بلينك pharmacy: تاب توصيلات الصيدلية مش تتبع العميل', (t) async {
    await tapOpens(t, item(9, 'طلب توصيل جديد من عميل', 'order', 42, 'pharmacy'), () {
      expect(t.widget<PharmacyDashboardScreen>(find.byType(PharmacyDashboardScreen)).initialTab, 3);
    });
  });

  testWidgets('delivery_order: يفتح لوحة الدليفري على نفس الطلب مباشرة', (t) async {
    await tapOpens(t, item(11, 'طلب دليفري جديد', 'delivery_order', 77), () {
      // النوع ده كان مالوش case، وبعدها بقى يفتح تاب الدليفري بس. دلوقتي بيفتح
      // لوحة الدليفري نفسها على الطلب المستهدف عشان مايحسّش إنه اختفى.
      expect(find.byType(DeliveryDashboardPage), findsOneWidget,
          reason: 'لوحة الدليفري اتفتحت على طول من غير ضغطة زيادة');
      expect(
          t
              .widget<DeliveryDashboardPage>(find.byType(DeliveryDashboardPage))
              .focusOrderId,
          77);
    });
  });

  testWidgets('courier_order: لوحة المندوب على الطلب نفسه وعلى تاب «متاح»',
      (t) async {
    await tapOpens(t, item(10, 'تحديث طلب', 'courier_order', 55, 'courier'), () {
      final s =
          t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
      expect(s.focusOrderId, 55, reason: 'الرقم اللي في الإشعار هو اللي يفتح');
      expect(s.initialTab, 0,
          reason: 'الطلب المتاح مكانه تاب «متاح» — التاب 1 كان بيسيب المندوب على قايمة فاضية');
    });
  });

  testWidgets('order.available: إشعار «طلب متاح» يفتح الطلب نفسه على تاب «متاح»',
      (t) async {
    final n = item(13, 'طلب توصيل متاح في منطقتك', 'courier_order', 88, 'courier');
    n['kind'] = 'order.available';
    await tapOpens(t, n, () {
      final s =
          t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
      expect(s.focusOrderId, 88,
          reason: 'الإشعار بيفتح الطلب بمعرّفه، مش تاب عام');
      expect(s.initialTab, 0, reason: 'الطلب المتاح بيتعرض في تاب «متاح»');
    });
  });

  testWidgets('cart_order بلينك courier: لوحة المندوب على طلب السلة نفسه',
      (t) async {
    await tapOpens(t, item(14, 'تم تعيينك لطلب سلة', 'cart_order', 21, 'courier'), () {
      final s =
          t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
      expect(s.initialTab, 1, reason: 'الطلب مع المندوب فمكانه «طلبي الحالي»');
      expect(s.focusCartOrderId, 21,
          reason: 'رقم طلب السلة بيوصل للوحة، مش تاب عام');
      expect(s.focusOrderId, isNull,
          reason: 'مساحة أرقام السلة منفصلة عن التوصيل');
    });
  });

  testWidgets('order بلينك courier: لوحة المندوب على الطلب نفسه', (t) async {
    await tapOpens(t, item(15, 'طلبك في الطريق', 'order', 33, 'courier'), () {
      final s =
          t.widget<CourierDashboardScreen>(find.byType(CourierDashboardScreen));
      expect(s.initialTab, 1);
      expect(s.focusOrderId, 33, reason: 'رقم الطلب بيوصل للوحة');
    });
  });

  testWidgets('community_request برقم: يفتح الطلب نفسه', (t) async {
    await tapOpens(t, item(11, 'رد جديد على طلبك', 'community_request', 31, '/community.html'), () {
      expect(t.widget<CircleRequestLivePage>(find.byType(CircleRequestLivePage)).requestId, 31);
    });
  });

  testWidgets('community_request من غير رقم: صفحة الدايرة', (t) async {
    final n = item(12, 'طلب توثيق جديد', 'community_request', 0, '/community.html');
    n['ref_id'] = null;
    await tapOpens(t, n, () {
      expect(find.byType(CircleHomePage), findsOneWidget);
    });
  });
}
