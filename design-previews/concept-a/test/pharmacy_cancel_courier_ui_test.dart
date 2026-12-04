// لوحة الصيدلية: طلب مندوب لسه ما اتسلّمش ليه زر «إلغاء» (زي main: dlx) بيستدعي /delivery/orders/<id>/cancel؛
// وبعد الاستلام مفيش إلغاء. كله بعميل مزيف.
//   flutter test test/pharmacy_cancel_courier_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  final cancelled = <int>[];
  @override
  Future<List> providerInquiries() async => [];
  @override
  Future<List> providerPrescriptions() async => [];
  @override
  Future<List> providerDeliveries() async => [];
  @override
  Future<List> providerStockList() async => [];
  @override
  Future<Map> providerDeliveryRequests() async => {
        'enabled': true,
        'items': [
          {'id': 11, 'status': 'searching', 'dropoff_text': 'شارع أ'},
          {'id': 12, 'status': 'picked_up', 'dropoff_text': 'شارع ب'},
        ]
      };
  @override
  Future<void> cancelDeliveryOrder(int id) async => cancelled.add(id);
}

void main() {
  testWidgets('إلغاء طلب المندوب: يظهر قبل الاستلام فقط ويستدعي cancel', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakePharmacyApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: const Directionality(textDirection: TextDirection.rtl, child: PharmacyDashboardScreen())));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle();
    expect(find.byKey(const Key('pd_cancel_11'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(const Key('pd_cancel_12'), skipOffstage: false), findsNothing);
    await t.ensureVisible(find.byKey(const Key('pd_cancel_11')));
    await t.tap(find.byKey(const Key('pd_cancel_11')));
    await settle();
    await t.tap(find.byKey(const Key('courier_cancel_confirm')));
    await settle();
    expect(f.cancelled, [11]);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
