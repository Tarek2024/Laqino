// طلب «استلام من صيدلية»: شاشة المندوب لازم تعرف النوع (بلا أجرة، بلا «وصلت»، التسليم يقفل بـ completed)
// وتعرض رقم العميل وسعر الأوردر وتفاصيل الصيدلية. بيانات الاختبار كلها مزيفة جوه الملف.
//   flutter test test/courier_pickup_order_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakePickupApi extends api.LaqinoApi {
  FakePickupApi() : super(base: 'http://127.0.0.1:9');
  String status = 'heading_customer';
  final advances = <String>[];
  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true, 'region_id': 3, 'user_id': 900};
  @override
  Future<List> courierOrders() async => [
        {
          'id': 77,
          'status': status,
          'origin_type': 'provider_pickup',
          'pickup_text': 'صيدلية النور',
          'dropoff_text': 'شارع الهرم 5',
          'customer_name': 'صيدلية النور',
          'customer_phone': '01011112222',
          'pd_cust_phone': '01099998888',
          'pd_price': 130,
          'pd_note': 'الدور الثالث',
          'fee': 0,
          'fare_status': 'approved',
          'created_at': 1733400000,
        }
      ];
  @override
  Future<Map> courierAdvanceOrder(int id, String to) async {
    advances.add(to);
    status = 'completed';
    return {'status': to};
  }
  @override
  Future<List> courierAvailable() async => [];
  @override
  Future<Map> courierWallet() async => {'balance': 120};
  @override
  Future<Map> courierStats() async => {'rating_avg': 4.7, 'rating_count': 12};
  @override
  Future<List> courierRatings() async => [];
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};
  @override
  Future<Map> courierSetOnline(bool online) async => {'ok': true};
}

Future<void> flush(WidgetTester t, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('طلب صيدلية: بلا أجرة ولا «وصلت»، يعرض بيانات العميل، والتسليم يقفل completed', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakePickupApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(textDirection: TextDirection.rtl, child: CourierDashboardScreen())));
    await flush(t, 14);
    await t.tap(find.text('طلبي الحالي'));
    await flush(t, 4);

    expect(find.byKey(const Key('courier_pd_phone')), findsOneWidget);
    expect(find.textContaining('01099998888'), findsOneWidget);
    expect(find.textContaining('130'), findsWidgets);
    expect(find.textContaining('الدور الثالث'), findsOneWidget);
    expect(find.byKey(const Key('courier_no_fare')), findsOneWidget);
    expect(find.byKey(const Key('courier_pickup_kind')), findsOneWidget);
    expect(find.text('🏪 استلام من صيدلية'), findsOneWidget);
    expect(find.textContaining('لسه بتتفاوض'), findsNothing);
    expect(find.text('وصلت للعميل'), findsNothing);

    await t.tap(find.text('سلّمت الأوردر للعميل ✓'));
    await flush(t, 3);
    await t.tap(find.byKey(const Key('courier_confirm_delivered')));
    await flush(t, 6);
    expect(f.advances, ['completed']);
  });
}
