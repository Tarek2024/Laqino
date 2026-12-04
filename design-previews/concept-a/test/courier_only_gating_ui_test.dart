// حساب عميل (مش مندوب): مفيش بانر «طلب توصيل جديد» ولا لوحة دليفري (شاشة «سجّل كمندوب» بس، من غير سويتش/محفظة/إحصائيات).
// حساب مندوب: البانر واللوحة شغالين. الصلاحية من /me (role) و/courier/status.
//   flutter test test/courier_only_gating_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

class FakeApi extends api.LaqinoApi {
  final bool courier;
  FakeApi(this.courier) : super(base: 'http://127.0.0.1:9');
  int statsCalls = 0;
  @override
  Future<Map> me() async => {'id': 5, 'name': 'طارق', 'phone': '01022588880', 'role': courier ? 'courier' : 'customer', 'region_id': 3};
  @override
  Future<bool> communityEnabledOnServer() async => false;
  @override
  Future<Map> courierStatus() async {
    if (!courier) throw api.ApiError(404, 'لا يوجد طلب انضمام');
    return {'status': 'approved', 'receiving': true, 'region_id': 3, 'user_id': 5};
  }
  @override
  Future<Map> myApplications() async => {'courier': null, 'pharmacy': null};
  @override
  Future<List> ownerShops() async => const [];
  @override
  Future<List> courierOrders() async => [];
  @override
  Future<List> courierAvailable() async => [];
  @override
  Future<Map> courierWallet() async => {'balance': 120};
  @override
  Future<Map> courierStats() async {
    statsCalls++;
    return {'rating_avg': 4.7, 'rating_count': 12};
  }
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

Widget host(Widget child) => MaterialApp(
    scaffoldMessengerKey: Push.messengerKey,
    navigatorKey: Push.navigatorKey,
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: child));

Future<void> setup(WidgetTester t, bool courier) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = FakeApi(courier);
  live.active = true;
  await t.runAsync(() => live.refreshAccount());
  t.view.physicalSize = const Size(430, 2200);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('حساب عميل: لا بانر مندوب ولا لوحة دليفري', (t) async {
    await setup(t, false);
    expect(live.userRole, 'customer');
    expect(live.isCourierAccount, false);
    await t.pumpWidget(host(const Scaffold(body: Text('كل الصيدليات'))));
    Push.showBanner(title: 'لاقينو', body: 'طلب توصيل جديد في منطقتك', data: {'kind': 'order'});
    await t.pump();
    expect(find.byKey(const Key('push_banner')), findsNothing);
    // إشعار غير خاص بالمندوبين لسه بيظهر
    Push.showBanner(title: 'لاقينو', body: 'عندك رسالة جديدة', data: {'kind': 'chat'});
    await t.pump();
    expect(find.byKey(const Key('push_banner')), findsOneWidget);
    Push.messengerKey.currentState!.hideCurrentMaterialBanner();
    await t.pump();

    await t.pumpWidget(host(const CourierDashboardScreen()));
    await flush(t, 10);
    expect(find.byKey(const Key('not_courier_apply')), findsOneWidget);
    expect(find.textContaining('سجّل كمندوب'), findsOneWidget);
    expect(find.textContaining('متاح للتوضيح'), findsNothing);
    expect(find.textContaining('المحفظة'), findsNothing);
    expect(find.textContaining('طلبي الحالي'), findsNothing);
    expect((live.client as FakeApi).statsCalls, 0);
  });

  testWidgets('حساب مندوب: البانر واللوحة شغالين', (t) async {
    await setup(t, true);
    expect(live.isCourierAccount, true);
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await flush(t, 14);
    expect(find.byKey(const Key('not_courier_apply')), findsNothing);
    expect(find.text('طلبي الحالي'), findsOneWidget);
    expect((live.client as FakeApi).statsCalls, greaterThan(0));
    Push.showBanner(title: 'لاقينو', body: 'طلب توصيل جديد في منطقتك', data: {'kind': 'order'});
    await t.pump();
    expect(find.byKey(const Key('push_banner')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
