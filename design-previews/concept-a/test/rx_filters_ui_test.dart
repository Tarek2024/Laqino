// إصلاحات موانع الإطلاق (fix/flutter-launch-blockers):
//   D-07/C1-09 — روشتة مستنية قرار العميل مابتنزلش تاب «خلصت».
//   flutter test test/rx_filters_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy.dart';

class FakeCustomerApi extends api.LaqinoApi {
  FakeCustomerApi() : super(base: 'http://127.0.0.1:9');
  List<api.Prescription> list = const [];
  @override
  Future<List<api.Prescription>> prescriptions() async => list;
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
      home: Directionality(
          textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

/// روشتة وصلها رد كامل والسيرفر قفل البحث (stage=completed) لكن العميل لسه
/// ما اختارش عرض ولا طلب توصيل — status لسه مش closed.
api.Prescription awaitingChoice(int id) => api.Prescription(
      id,
      'rx',
      'reviewed',
      '',
      0,
      'completed',
      '',
      const [],
      [api.RxOffer(7, 'صيدلية النور', 'available', 90, '', 0, null)],
    );

void main() {
  testWidgets('D-07/C1-09: روشتة مستنية قرار العميل بتفضل في «الجارية»',
      (t) async {
    await loadFonts();
    final f = FakeCustomerApi()..list = [awaitingChoice(70)];
    live.client = f;
    live.active = true;
    live.prescriptions = f.list;
    t.view.physicalSize = const Size(430, 3600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);

    expect(find.byKey(const Key('rx_open_70')), findsOneWidget,
        reason: 'الرد اللي مستني قرار العميل لازم يبان في التاب الافتراضي');
    expect(find.text('مفيش روشتات شغالة دلوقتي — اللي خلصت في تاب «خلصت»'),
        findsNothing);

    // وفي تاب «خلصت» مش موجودة (مش مكررة ولا مخفية هناك).
    await t.tap(find.byKey(const Key('rx_filter_1')));
    await settle(t);
    expect(find.byKey(const Key('rx_open_70')), findsNothing,
        reason: 'الروشتة اللي مستنية قرار مش «خلصت»');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
