// إصلاحات موانع الإطلاق (fix/flutter-launch-blockers):
//   D-05 — الصيدلية الحاملة حجز تقدر تعتذر عن الطلب من لوحتها.
//   flutter test test/rx_release_claim_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakeProviderApi extends api.LaqinoApi {
  FakeProviderApi() : super(base: 'http://127.0.0.1:9');
  List<Map<String, Object?>> rxs = [];
  final released = <int>[];
  Map<String, Object?> releaseReply = {'ok': true, 'next_provider': true};
  @override
  Future<List> providerInquiries() async => [];
  @override
  Future<List> providerDeliveries() async => [];
  @override
  Future<List> providerStockList() async => [];
  @override
  Future<Map> providerDeliveryRequests() async =>
      {'enabled': false, 'items': []};
  @override
  Future<List> providerPrescriptions() async => rxs;
  @override
  Future<Map> providerPrescriptionReleaseClaim(int id) async {
    released.add(id);
    return releaseReply;
  }
}

Future<void> loadFonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> settle(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 70));
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

void main() {
  testWidgets('D-05: زرار «اعتذار عن الطلب» بيظهر للحجز النشط وبيستدعي الـ endpoint',
      (t) async {
    await loadFonts();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final f = FakeProviderApi()
      ..rxs = [
        {
          'id': 5,
          'kind': 'rx',
          'status': 'forwarded',
          'stage': 'at_pharmacies',
          'created_at': now,
          'claim_expires_at': now + 600, // حجز نشط: 10 دقايق
          'requested_items': [],
          'images': [],
        },
        {
          'id': 6,
          'kind': 'rx',
          'status': 'forwarded',
          'stage': 'at_pharmacies',
          'created_at': now,
          'claim_expires_at': 0, // مش حاملة حجز
          'requested_items': [],
          'images': [],
        },
      ];
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 3200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('روشتات', skipOffstage: false));
    await settle(t);

    expect(find.byKey(const Key('rx_claim_banner_5'), skipOffstage: false),
        findsOneWidget);
    expect(find.byKey(const Key('rx_release_claim_6'), skipOffstage: false),
        findsNothing,
        reason: 'مفيش زرار اعتذار لروشتة مش حاملة حجز');

    final btn = find.byKey(const Key('rx_release_claim_5'), skipOffstage: false);
    await t.ensureVisible(btn);
    await t.tap(btn);
    await settle(t);
    // تأكيد قبل التحويل لصيدلية تانية.
    expect(find.byKey(const Key('rx_release_claim_dialog')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_release_claim_confirm')));
    await settle(t);
    expect(f.released, [5]);
    expect(find.text('اعتذرت عن الطلب — اتحوّل لصيدلية تانية'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('D-05: «رجوع» في التأكيد مايستدعيش الـ endpoint', (t) async {
    await loadFonts();
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final f = FakeProviderApi()
      ..rxs = [
        {
          'id': 8,
          'kind': 'rx',
          'status': 'forwarded',
          'stage': 'at_pharmacies',
          'created_at': now,
          'claim_expires_at': now + 300,
          'requested_items': [],
          'images': [],
        }
      ];
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 3200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('روشتات', skipOffstage: false));
    await settle(t);
    final btn = find.byKey(const Key('rx_release_claim_8'), skipOffstage: false);
    await t.ensureVisible(btn);
    await t.tap(btn);
    await settle(t);
    await t.tap(find.text('رجوع'));
    await settle(t);
    expect(f.released, isEmpty);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
