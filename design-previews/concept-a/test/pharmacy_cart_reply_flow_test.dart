// «اطلب المتاح» في كارت رد الصيدلية (تاب الصحة) لازم يمشي على مسار السلة:
// الرد يدخل السلة (POST /api/cart/rx-reply) والسلة بتتفتح — مش طلب دليفري
// مستقل (POST /api/medical/delivery → delivery_orders بأجرة 0).
// والأصناف اللي في السلة قبلها بتفضل مكانها.
//   flutter test test/pharmacy_cart_reply_flow_test.dart
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/rx_cart_flow.dart';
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

  // مسار السلة (الصح)
  @override
  Future<Map> cartRxReply(int rxId, int providerId) async {
    calls.add('cart.rxReply.$rxId.$providerId');
    return {'ok': true};
  }

  // المسار القديم (الممنوع): طلب دليفري مستقل
  @override
  Future<Map> createMedicalDelivery(
      {required String sourceType,
      required int sourceId,
      required int providerId,
      required String dropoffText}) async {
    calls.add('medical.delivery');
    return {'id': 1};
  }

  // السلة بتتفتح: بيانات فاضية كفاية للصفحة
  @override
  Future<api.Cart> cart() async => api.Cart(true, 0, 0, null, const []);
  @override
  Future<List<api.CartOrder>> cartOrders() async => const [];
  @override
  Future<List> cartProviderStops() async => const [];
  @override
  Future<List> cartPharmacyStops() async => const [];
}

api.Prescription rxWithOffer(int id, int providerId, {String stage = 'at_pharmacies'}) => api.Prescription(
      id,
      'rx',
      'forwarded',
      '',
      0,
      stage,
      '',
      const [],
      [api.RxOffer(providerId, 'صيدلية النور', 'available', 90, '', 0, null)],
    );

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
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

  testWidgets('«اطلب المتاح» بينادي مسار السلة مش /delivery/orders', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final list = [rxWithOffer(55, 7)];
    final f = _Api()..list = list;
    live.client = f;
    live.active = true;
    live.prescriptions = list;
    t.view.physicalSize = const Size(430, 3600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    // صنف موجود في السلة قبلها (من محل) — لازم يفضل بعدها
    CartModel.shared.add(
        const MenuItem('شاورما', 'وصف', 40, Icons.lunch_dining, Colors.orange, Colors.red),
        shop: 'محل النور',
        shopId: 3);
    final before = CartModel.shared.lines.length;
    expect(before, 1);

    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);
    expect(find.byKey(const Key('rx_open_55')), findsOneWidget);

    await t.tap(find.text('اطلب المتاح'));
    await settle(t);

    // المسار الصح: الرد دخل السلة، ومفيش طلب دليفري مستقل
    expect(f.calls, contains('cart.rxReply.55.7'));
    expect(f.calls.where((c) => c.startsWith('medical')), isEmpty);
    // السلة اتفتحت
    expect(find.byType(LiveCartPage), findsOneWidget);
    // والصنف اللي كان في السلة لسه موجود
    expect(CartModel.shared.lines.length, before);
    expect(CartModel.shared.lines.first.name, 'شاورما');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الدالة المشتركة rxOrderFromCart: تضيف للسلة وتفتحها بلا delivery_orders', (t) async {
    // «اختر العرض» و«اطلب المتاح» بيمشوا على نفس الدالة دي، فده بيغطي المسار
    // المشترك اللي الاتنين بيستخدموه.
    final f = _Api();
    live.client = f;
    live.active = true;
    CartModel.shared.add(
        const MenuItem('شاورما', 'وصف', 40, Icons.lunch_dining, Colors.orange, Colors.red),
        shop: 'محل النور',
        shopId: 3);
    final before = CartModel.shared.lines.length;

    await t.pumpWidget(MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              key: const Key('go'),
              onPressed: () => rxOrderFromCart(ctx, rxId: 56, providerId: 7),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.byKey(const Key('go')));
    await settle(t);

    expect(f.calls, contains('cart.rxReply.56.7'));
    expect(f.calls.where((c) => c.startsWith('medical')), isEmpty);
    expect(find.byType(LiveCartPage), findsOneWidget);
    expect(CartModel.shared.lines.length, before);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
