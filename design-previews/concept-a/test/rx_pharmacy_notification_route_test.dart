// إشعار/بوش الروشتة لحساب صيدلية: يفتح تاب «روشتات» (2) في لوحة الصيدلية على
// الروشتة نفسها — مش شاشة العميل (اللي بتنادي /medical/prescriptions وترجع
// فاضية لحساب صيدلية، فكانت بتقول «غير موجود»).
//   flutter test test/rx_pharmacy_notification_route_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/rx_router.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi({this.link = 'pharmacy'}) : super(base: 'http://127.0.0.1:9');
  final String link;
  @override
  Future<Map> notifications({int? limit, int? before}) async => {
        'items': [
          {
            'id': 21,
            'kind': 'rx.quote',
            'title': 'روشتة جديدة في منطقتك',
            'body': 'روشتة #5 — قدّم عرض سعر',
            'link': link,
            'ref_type': 'prescription',
            'ref_id': 5,
            'created_at': 1,
            'read': false,
          }
        ],
        'unread': 1,
        'latest_id': 21,
      };
  @override
  Future<void> notificationRead(int id) async {}
}

/// لوحة الصيدلية في الوضع الحي: كل نداءات الصيدلية ترجع فاضية، والروشتة
/// المستهدفة بتيجي من providerRxQuote لوحدها.
class FakeProviderApi extends api.LaqinoApi {
  FakeProviderApi({this.quoteItems, this.fail = false})
      : super(base: 'http://127.0.0.1:9');
  final List? quoteItems;
  final bool fail;
  @override
  Future<List> providerInquiries() async => const [];
  @override
  Future<List> providerPrescriptions() async => const [];
  @override
  Future<List> providerDeliveries() async => const [];
  @override
  Future<List> providerStockList() async => const [];
  @override
  Future<Map> providerDeliveryRequests() async =>
      {'enabled': false, 'items': const []};
  @override
  Future<Map> providerIdentityInfo() async => const {};
  @override
  Future<Map> providerRxQuote(int id) async {
    if (fail) throw api.ApiError(404, 'غير موجود');
    return {
      'items': const [],
      'requested_items': const [],
      'images': const [],
      'response': null,
      'quote_items': quoteItems,
    };
  }
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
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

Future<void> setup(WidgetTester t, {bool pharmacy = true, String link = 'pharmacy'}) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = FakeApi(link: link);
  live.active = true;
  live.canPharmacy = pharmacy;
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  tearDown(() => live.canPharmacy = false);

  testWidgets('إشعار صيدلية على روشتة: تاب الروشتات (2) على نفس الروشتة',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(const NotificationsScreen()));
    await settle(t);

    expect(find.text('روشتة جديدة في منطقتك'), findsOneWidget);
    await t.tap(find.text('روشتة جديدة في منطقتك'));
    await settle(t);

    expect(find.byType(RxDetailScreen), findsNothing,
        reason: 'حساب صيدلية مايفتحش شاشة العميل');
    final d = t.widget<PharmacyDashboardScreen>(
        find.byType(PharmacyDashboardScreen));
    expect(d.initialTab, 2, reason: 'تاب «روشتات» مش تاب التوصيلات');
    expect(d.focusRxId, 5, reason: 'نفس رقم الروشتة اللي في الإشعار');
    await end(t);
  });

  testWidgets('بوش صيدلية على روشتة: تاب الروشتات (2) على نفس الروشتة',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(const Scaffold(body: Center(child: Text('الرئيسية')))));
    Push.openData(
        {'kind': 'medical', 'url': '/pharmacy.html', 'oid': '5', 'oid_kind': 'prescription'});
    await settle(t);

    expect(find.byType(RxDetailScreen), findsNothing);
    final d = t.widget<PharmacyDashboardScreen>(
        find.byType(PharmacyDashboardScreen));
    expect(d.initialTab, 2);
    expect(d.focusRxId, 5);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await end(t);
  });

  testWidgets('بوش صيدلية على طلب دليفري: لسه تاب التوصيلات (3)', (t) async {
    await setup(t);
    await t.pumpWidget(host(const Scaffold(body: Center(child: Text('الرئيسية')))));
    Push.openData({'kind': 'medical', 'url': '/pharmacy.html', 'oid': '9', 'oid_kind': 'delivery'});
    await settle(t);

    final d = t.widget<PharmacyDashboardScreen>(
        find.byType(PharmacyDashboardScreen));
    expect(d.initialTab, 3);
    expect(d.focusRxId, isNull);
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await end(t);
  });

  testWidgets('حارس مركزي: openRxReplies لحساب صيدلية مايفتحش شاشة العميل',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(Builder(
        builder: (c) => Scaffold(
            body: Center(
                child: TextButton(
                    key: const Key('go'),
                    onPressed: () => openRxReplies(c, 5),
                    child: const Text('go')))))));
    await t.tap(find.byKey(const Key('go')));
    await settle(t);

    expect(find.byType(RxDetailScreen), findsNothing,
        reason: 'الحارس المركزي بيمنع شاشة العميل لأي مدخل جديد');
    expect(find.byType(PharmacyDashboardScreen), findsOneWidget);
    await end(t);
  });

  testWidgets('مسار العميل ما اتكسرش: نفس الدالة بتفتح شاشة الروشتة',
      (t) async {
    await setup(t, pharmacy: false, link: 'medical');
    await t.pumpWidget(host(Builder(
        builder: (c) => Scaffold(
            body: Center(
                child: TextButton(
                    key: const Key('go'),
                    onPressed: () => openRxReplies(c, 5),
                    child: const Text('go')))))));
    await t.tap(find.byKey(const Key('go')));
    await settle(t);

    expect(find.byType(PharmacyDashboardScreen), findsNothing);
    final s = t.widget<RxDetailScreen>(find.byType(RxDetailScreen));
    expect(s.id, 5);
    await end(t);
  });

  testWidgets('بوش صيدلية بدون oid_kind (تم توصيل الطلب): لسه تاب 3', (t) async {
    await setup(t);
    await t.pumpWidget(host(const Scaffold(body: Center(child: Text('الرئيسية')))));
    // الشكل اللي _delivery_completed_push بيبعته: kind=medical + url=/pharmacy.html
    // + oid=رقم طلب الدليفري، من غير oid_kind خالص.
    Push.openData({'kind': 'medical', 'url': '/pharmacy.html', 'oid': '9'});
    await settle(t);

    final d = t.widget<PharmacyDashboardScreen>(
        find.byType(PharmacyDashboardScreen));
    expect(d.initialTab, 3, reason: 'إشعار توصيل = تاب التوصيلات مش الروشتات');
    expect(d.focusRxId, isNull, reason: 'الـoid الخام مش رقم روشتة');
    Push.navigatorKey.currentState!.pop();
    await t.pump();
    await end(t);
  });

  testWidgets('focusRxId: روشتة مش في القايمة المحمّلة بتتجاب وتتعرض', (t) async {
    await setup(t);
    live.client = FakeProviderApi();
    live.active = true;
    await t.pumpWidget(host(const PharmacyDashboardScreen(initialTab: 2, focusRxId: 55)));
    await settle(t);

    expect(find.byKey(const Key('rx_focus_55')), findsOneWidget,
        reason: 'الروشتة المستهدفة لازم تبان حتى لو مش في القايمة');
    expect(find.byKey(const Key('rx_q_name_55_0')), findsOneWidget,
        reason: 'فورم التسعير بتاعها شغال جوه الكارت');
    await end(t);
  });

  testWidgets('focusRxId: روشتة مش متاحة بتقول السبب بدل شاشة فاضية', (t) async {
    await setup(t);
    live.client = FakeProviderApi(fail: true);
    live.active = true;
    await t.pumpWidget(host(const PharmacyDashboardScreen(initialTab: 2, focusRxId: 55)));
    await settle(t);

    expect(find.byKey(const Key('rx_focus_missing_55')), findsOneWidget);
    expect(find.textContaining('مش متاحة في قايمتك'), findsOneWidget);
    await end(t);
  });
}
