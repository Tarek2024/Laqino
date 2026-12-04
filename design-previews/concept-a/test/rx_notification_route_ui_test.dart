// الإشعار بيفتح نفس الشاشة اللي المسار الداخلي بيوصلها، بنفس الرقم:
// - إشعار «رد على روشتتك» في شاشة الإشعارات (ref_type=prescription) → شاشة
//   الروشتة/الردود بالرقم اللي في الإشعار.
// - البوش (kind=medical + oid_kind=prescription) → نفس الشاشة، مش شاشة الإشعارات.
// - البوش (kind=order_update + oid_kind=delivery) → شاشة تتبع الطلب.
//   flutter test test/rx_notification_route_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/rx_customer.dart';

class FakeNotifApi extends api.LaqinoApi {
  FakeNotifApi() : super(base: 'http://127.0.0.1:9');
  final read = <int>[];
  @override
  Future<Map> notifications({int? limit, int? before}) async => {
        'items': [
          {
            'id': 11,
            'kind': 'rx.quote',
            'title': 'وصلك رد على روشتتك',
            'body': 'روشتة #5 — راجع الردود',
            'link': 'medical',
            'ref_type': 'prescription',
            'ref_id': 5,
            'created_at': 1,
            'read': false,
          }
        ],
        'unread': 1,
        'latest_id': 11,
      };
  @override
  Future<void> notificationRead(int id) async => read.add(id);
  @override
  Future<List<api.Prescription>> prescriptions() async => [
        api.Prescription(5, 'rx', 'forwarded', '', 0, 'quoted', '', const [],
            [api.RxOffer(7, 'صيدلية النور', 'available', 90, '', 0, null)])
      ];
  @override
  Future<Map> prescriptionQuotes(int id) async => {
        'quotes': const [],
        'has_reply': true,
        'awaiting_reply': false,
        'remaining_enabled': false,
      };
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 2));
}

Widget host(Widget w) => MaterialApp(
      navigatorKey: Push.navigatorKey,
      scaffoldMessengerKey: Push.messengerKey,
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> setup(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = FakeNotifApi();
  live.active = true;
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('الضغط على إشعار «رد على روشتتك» يفتح شاشة الروشتة بنفس الرقم',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(const NotificationsScreen()));
    await settle(t);

    expect(find.text('وصلك رد على روشتتك'), findsOneWidget);
    await t.tap(find.text('وصلك رد على روشتتك'));
    await settle(t);

    final screen = t.widget<RxDetailScreen>(find.byType(RxDetailScreen));
    expect(screen.id, 5, reason: 'نفس رقم الروشتة اللي في الإشعار');
    // نفس الشاشة اللي المسار الداخلي بيوصلها: الرد المعتمد ظاهر عليها.
    expect(find.byKey(const Key('rx_offer_cart_7')), findsOneWidget);
    await end(t);
  });

  testWidgets('البوش: oid_kind=prescription يفتح شاشة الروشتة مش الإشعارات',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(const Scaffold(body: Center(child: Text('الرئيسية')))));
    Push.openData({'kind': 'medical', 'url': '/', 'oid': '5', 'oid_kind': 'prescription'});
    await settle(t);

    expect(find.byType(RxDetailScreen), findsOneWidget);
    expect(find.byType(NotificationsScreen), findsNothing);
    expect(t.widget<RxDetailScreen>(find.byType(RxDetailScreen)).id, 5);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await end(t);
  });

  testWidgets('البوش: oid_kind=delivery يفتح شاشة تتبع الطلب', (t) async {
    await setup(t);
    await t.pumpWidget(host(const Scaffold(body: Center(child: Text('الرئيسية')))));
    Push.openData({'kind': 'order_update', 'url': '/', 'oid': '77', 'oid_kind': 'delivery'});
    await settle(t);

    expect(find.byType(DeliveryLiveTrackingPage), findsOneWidget);
    expect(find.byType(NotificationsScreen), findsNothing);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await end(t);
  });
}
