// تاب «شوف الرد» لرد الصيدلية: الزرار اللي كان مكتوب عليه «اختر العرض» بقى
// «أضف للسلة» — نفس الشكل ونفس المكان، ونفس مسار السلة المشترك
// (cartRxReply ثم فتح السلة)، مش طلب دليفري مستقل.
// طلب المالك 8 ديسمبر 2026 (6:51 م).
//   flutter test test/rx_view_reply_add_to_cart_label_test.dart
import 'package:concept_a/cart.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart' show LiveCartPage;
import 'package:concept_a/screens/pharmacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class _Api extends api.LaqinoApi {
  _Api() : super(base: 'http://127.0.0.1:9');
  final List<String> calls = [];
  List<api.Prescription> list = const [];

  @override
  Future<List<api.Prescription>> prescriptions() async => list;
  @override
  Future<Map> cartRxReply(int rxId, int providerId) async {
    calls.add('cart.rxReply.$rxId.$providerId');
    return {'ok': true};
  }
  @override
  Future<Map> createMedicalDelivery(
      {required String sourceType,
      required int sourceId,
      required int providerId,
      required String dropoffText}) async {
    calls.add('medical.delivery');
    return {'id': 1};
  }
  @override
  Future<api.Cart> cart() async => api.Cart(true, 0, 0, null, const []);
  @override
  Future<List<api.CartOrder>> cartOrders() async => const [];
  @override
  Future<List> cartProviderStops() async => const [];
  @override
  Future<List> cartPharmacyStops() async => const [];
}

api.Prescription rxWithOffer(int id, int providerId) => api.Prescription(
      id,
      'rx',
      'forwarded',
      '',
      0,
      'at_pharmacies',
      '',
      const [],
      [api.RxOffer(providerId, 'صيدلية النور', 'available', 90, '', 0, null)],
    );

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUp(() => AppSettings.instance.resetForTest(lang: AppLang.ar));
  tearDown(() {
    CartModel.shared.clear();
    AppSettings.instance.resetForTest();
  });

  testWidgets('«شوف الرد»: الزرار اسمه «أضف للسلة» وبيروح مسار السلة',
      (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final list = [rxWithOffer(55, 7)];
    final f = _Api()..list = list;
    live.client = f;
    live.active = true;
    live.prescriptions = list;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);

    // «شوف الرد» بيفتح شيت الرد.
    await t.tap(find.byKey(const Key('rx_view_55')));
    await settle(t);

    expect(find.text('اختر العرض'), findsNothing,
        reason: 'الاسم القديم مش المفروض يفضل في تاب «شوف الرد»');
    expect(find.text('أضف للسلة'), findsOneWidget,
        reason: 'الزرار في تاب «شوف الرد» اسمه «أضف للسلة»');

    await t.tap(find.text('أضف للسلة'));
    await settle(t);

    expect(f.calls, contains('cart.rxReply.55.7'),
        reason: 'الرد يدخل السلة بنفس أرقام الروشتة والصيدلية');
    expect(f.calls.where((c) => c.startsWith('medical')), isEmpty,
        reason: 'مفيش طلب دليفري مستقل');
    expect(find.byType(LiveCartPage), findsOneWidget,
        reason: 'السلة بتتفتح زي مسار «اطلب المتاح» بالظبط');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
