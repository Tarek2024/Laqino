// إصلاحات موانع الإطلاق (fix/flutter-launch-blockers): C1-01, C1-02, D-02, C1-10.
//   flutter test test/launch_blockers_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/screens/restaurants.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  Map<String, Object?> meData = {};
  Map<String, Object?> apps = {};
  List<Map<String, Object?>> notifs = [];

  @override
  Future<Map> me() async => meData;
  @override
  Future<Map> myApplications() async => apps;
  @override
  Future<List> ownerShops() async => [];
  @override
  Future<Map> courierStatus() async => {'status': 'none'};
  @override
  Future<Map> shopProfile(int shopId) async => {'id': shopId, 'is_open': false};
  @override
  Future<api.MenuPage> menuPage(int shopId,
          {int? categoryId,
          String q = '',
          int limit = 200,
          int offset = 0,
          bool allPages = true}) async =>
      api.MenuPage(categories: [], items: [
        api.MenuItem(11, 'صنف أول', 'وصف', 30, const []),
        api.MenuItem(12, 'صنف تاني', 'وصف', 40, const []),
      ], total: 2, hasMore: false);
  @override
  Future<Map> notifications({int limit = 50, int? before}) async =>
      {'items': notifs, 'unread': 0, 'latest_id': 99};
  // السلة على السيرفر مقفولة في التست: الشاشة بتكمل بالسلة المحلية.
  @override
  Future<List<api.CartOrder>> cartOrders() async =>
      throw api.ApiError(404, 'closed');
  @override
  Future<api.Cart> cart() async => throw api.ApiError(404, 'closed');
}

Future<void> loadFonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

void main() {
  testWidgets('C1-01: محل مقفول — رسالة من أول خطوة والسلة ما بتتلوثش',
      (t) async {
    await loadFonts();
    live.active = true; // المنيو بييجي من السيرفر (الفيك) — الديمو مافيهوش منيو
    live.client = FakeApi();
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final cart = CartModel();
    const shop = Restaurant('محل مقفول', 'بقالة', 'الرياض', 'شارع الاختبار', 4,
        Icons.storefront_outlined, Colors.orange, Colors.red,
        id: 7, open: false);
    await t.pumpWidget(host(RestaurantPage(cart: cart, restaurant: shop)));
    await settle(t);

    expect(find.byKey(const Key('shop_closed_banner')), findsOneWidget,
        reason: 'لافتة «المحل مقفول» لازم تبان في صفحة المحل قبل أي إضافة');

    final add = find.byIcon(Icons.add_outlined);
    expect(add, findsWidgets, reason: 'صفحة المحل فيها أزرار إضافة أصناف');
    await t.tap(add.first);
    await settle(t);

    expect(cart.count, 0, reason: 'محل مقفول مايدخلش أصناف في السلة');
    expect(find.textContaining('مقفول حاليًا'), findsWidgets,
        reason: 'الرسالة بتظهر للعميل بدل الرفض الصامت');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('C1-02: «اطلب توصيل» بعنوان فاضي — رسالة على الحقل نفسه',
      (t) async {
    await loadFonts();
    live.active = true;
    live.client = FakeApi();
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final cart = CartModel();
    cart.add(
        const MenuItem('صنف اختبار', 'وصف', 25, Icons.fastfood_outlined,
            Colors.orange, Colors.red,
            id: 11),
        shop: 'محل الاختبار',
        shopId: 7);
    await t.pumpWidget(host(LiveCartPage(cart: cart)));
    await settle(t);

    await t.tap(find.text('اطلب توصيل'));
    await settle(t);

    expect(find.text('اكتب عنوان التسليم بالتفصيل'), findsWidgets,
        reason: 'رسالة التحقق لازم تظهر — على الحقل (errorText) و/أو كسناك');
    expect(cart.count, 1, reason: 'الطلب مااتبعتش والسلة زي ما هي');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('D-02: شارة الدور لحساب صيدلية معتمد = «صيدلية» مش «عميل»',
      (t) async {
    await loadFonts();
    final f = FakeApi()
      ..meData = {
        'name': 'صيدلية النور',
        'phone': '01000000001',
        'role': 'customer',
        'region_id': null
      }
      ..apps = {
        'pharmacy': {'status': 'approved'}
      };
    live.client = f;
    live.active = true;
    live.canPharmacy = true;
    live.userName = 'صيدلية النور';
    live.userPhone = '01000000001';
    live.userRole = 'customer';
    t.view.physicalSize = const Size(430, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(ProfileTab(onLogout: _noop)));
    await settle(t);

    expect(find.textContaining('• صيدلية'), findsWidgets,
        reason: 'الشارة بتتبني من صلاحية الحساب (canPharmacy) مش من role');
    expect(find.textContaining('• عميل'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

}

void _noop() {}
