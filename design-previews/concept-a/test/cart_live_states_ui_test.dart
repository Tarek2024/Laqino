// السلة بطلبات حقيقية (عميل مزيف بدل السيرفر): سلة فاضية، طلب جديد، قيد البحث، مع مندوب (اسم + رقم)،
// في الطريق، اتسلم، ملغي، 404 من السيرفر، وزائر مش مسجّل. مفيش بيانات ديمو (رقم 4821) في أي حالة.
//   flutter test test/cart_live_states_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_page.dart';
import 'package:concept_a/screens/live_screens.dart';

class FakeCartApi extends api.LaqinoApi {
  FakeCartApi() : super(base: 'http://127.0.0.1:9');
  List<api.CartOrder> orders = [];
  Map<int, api.CartOrder> byId = {};
  bool notFound = false;
  final cancelled = <int>[];
  @override
  Future<List<api.CartOrder>> cartOrders() async => orders;
  @override
  Future<api.Cart> cart() async => api.Cart(true, 3, 0, null, const []);
  @override
  Future<api.CartOrder> cartOrder(int id) async {
    if (notFound) throw api.ApiError(404, 'غير موجود');
    return byId[id]!;
  }
  @override
  Future<void> cancelOrder(int orderId) async => cancelled.add(orderId);
}

api.CartOrder order(int id, String status,
        {String? courier, String? phone, String fare = 'none', double? fee, bool code = true}) =>
    api.CartOrder(id, status, fare, fee, 30, 120, 'شارع الاختبار 9', code ? '4455' : null,
        DateTime.now().millisecondsSinceEpoch ~/ 1000, courier, phone, [api.CartStop(1, 1, 7, 'محل النور', 'new', null)],
        courierId: courier == null ? null : 9);

Widget host(Widget w) => MaterialApp(
    key: UniqueKey(),
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)));

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

Future<FakeCartApi> setup(WidgetTester t, {bool active = true}) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakeCartApi();
  live.client = f;
  live.active = active;
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

Future<void> openTracking(WidgetTester t, FakeCartApi f, api.CartOrder o) async {
  f.byId[o.id] = o;
  await t.pumpWidget(host(LiveTrackingPage(orderId: o.id)));
  await settle(t);
}

void main() {
  testWidgets('سلة فاضية: لا طلبات ولا ديمو', (t) async {
    await setup(t);
    await t.pumpWidget(host(CartPage(cart: CartModel())));
    await settle(t);
    expect(find.byType(LiveCartPage), findsOneWidget);
    expect(find.text('السلة فاضية'), findsOneWidget);
    expect(find.text('مفيش طلبات لسه'), findsOneWidget);
    expect(find.textContaining('4821'), findsNothing);
    expect(find.text('اطلب توصيل'), findsNothing);
    await end(t);
  });

  testWidgets('سلة فيها طلبات حقيقية: القايمة من السيرفر بحالتها', (t) async {
    final f = await setup(t);
    f.orders = [order(31, 'searching'), order(30, 'completed', courier: 'حسن', phone: '01011112222')];
    await t.pumpWidget(host(CartPage(cart: CartModel())));
    await settle(t);
    expect(find.textContaining('طلب #31'), findsOneWidget);
    expect(find.textContaining('طلب #30'), findsOneWidget);
    expect(find.text('بندوّر على مندوب'), findsOneWidget);
    expect(find.text('تم التوصيل'), findsOneWidget);
    expect(find.textContaining('4821'), findsNothing);
    await end(t);
  });

  testWidgets('طلب جديد/قيد البحث: بندوّر على مندوب + كود + إلغاء بيستدعي السيرفر', (t) async {
    final f = await setup(t);
    await openTracking(t, f, order(41, 'searching'));
    expect(find.textContaining('طلب #41'), findsWidgets);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    expect(find.text('4455'), findsOneWidget);
    expect(find.text('المندوب'), findsNothing);
    expect(find.textContaining('4821'), findsNothing);
    await t.ensureVisible(find.text('إلغاء الطلب'));
    await t.tap(find.text('إلغاء الطلب'));
    await settle(t);
    expect(f.cancelled, [41]);
    await end(t);
  });

  testWidgets('طلب مع مندوب: اسمه ورقمه، وأزرار الاتصال/واتساب شغالة', (t) async {
    final f = await setup(t);
    await openTracking(t, f, order(42, 'assigned', courier: 'حسن علي', phone: '01011112222'));
    expect(find.text('حسن علي'), findsOneWidget);
    expect(find.text('01011112222'), findsOneWidget);
    expect(find.text('اتصال'), findsOneWidget);
    expect(find.text('واتساب'), findsOneWidget);
    expect(find.text('مندوب قبل الطلب'), findsWidgets);
    await end(t);
  });

  testWidgets('في الطريق: الحالة + مفيش زر إلغاء', (t) async {
    final f = await setup(t);
    await openTracking(t, f, order(43, 'heading_customer', courier: 'حسن علي', phone: '01011112222', fare: 'approved', fee: 25));
    expect(find.text('المندوب في الطريق إليك'), findsWidgets);
    expect(find.text('إلغاء الطلب'), findsNothing);
    await end(t);
  });

  testWidgets('اتسلم: تم التوصيل + التقييم، ومفيش إلغاء', (t) async {
    final f = await setup(t);
    await openTracking(t, f, order(44, 'completed', courier: 'حسن علي', phone: '01011112222', fare: 'approved', fee: 25, code: false));
    expect(find.text('تم التوصيل'), findsWidgets);
    expect(find.text('قيّم المندوب'), findsWidgets);
    expect(find.text('إلغاء الطلب'), findsNothing);
    await end(t);
  });

  testWidgets('ملغي: اتلغى، مفيش إلغاء ولا كود ولا بحث', (t) async {
    final f = await setup(t);
    await openTracking(t, f, order(45, 'cancelled'));
    expect(find.text('اتلغى'), findsWidgets);
    expect(find.text('إلغاء الطلب'), findsNothing);
    expect(find.text('كود الاستلام'), findsNothing);
    await end(t);
  });

  testWidgets('السيرفر رجّع 404: رسالة واضحة، من غير crash ولا أزرار', (t) async {
    final f = await setup(t);
    f.notFound = true;
    await t.pumpWidget(host(const LiveTrackingPage(orderId: 999)));
    await settle(t);
    expect(find.text('غير موجود'), findsOneWidget);
    expect(find.text('إلغاء الطلب'), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(t.takeException(), isNull);
    await end(t);
  });

  testWidgets('زائر من غير حساب: السلة المحلية بس، مفيش زر طلب ولا نداءات للسيرفر', (t) async {
    await setup(t, active: false);
    final cart = CartModel();
    cart.add(const MenuItem('بيتزا', 'وصف', 80, Icons.local_pizza, Color(0xFFFF8A00), Color(0xFFFFB300)), shop: 'محل النور', shopId: 7);
    await t.pumpWidget(host(CartPage(cart: cart)));
    await settle(t);
    expect(find.text('اطلب توصيل'), findsNothing);
    expect(find.byKey(const Key('cart_login_needed')), findsOneWidget);
    expect(find.textContaining('4821'), findsNothing);
    await end(t);
  });
}
