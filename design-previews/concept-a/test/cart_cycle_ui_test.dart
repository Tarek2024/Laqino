// Connected UI verification for the owner's decision (10:45 AM): every order
// goes through the cart. One shop or several = ONE order, one delivery, one
// courier, one fare (a stop per shop).
//
// Needs a TEST server with cart_enabled=1 and seeded data, passed at run time
// (API_URL + CART_SEED); no default server is baked in.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/screens/cart_page.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/screens/shop_dashboard.dart';
import 'package:concept_a/theme.dart';

Widget wrapPage(Widget w) => MaterialApp(
    key: UniqueKey(),
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(backgroundColor: const Color(0xFFF7F3EC), body: w),
    ));

Future<void> settle(WidgetTester t) async {
  // سيرفر الاختبار بعيد: كل نداء ~0.7-1 ثانية، والطلب الواحد 4 نداءات ورا بعض.
  for (var i = 0; i < 28; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// صفحة المطعم بتفيض ~9px في تخطيط صف الصنف على عرض 430 (مش جزء من التحقق
/// ده) — بنبلع فايض التخطيط بس، وأي استثناء تاني بيفشّل الاختبار زي العادي.
Future<void> settleTolerant(WidgetTester t) async {
  await settle(t);
  Object? e;
  while ((e = t.takeException()) != null) {
    final msg = '$e';
    if (!msg.contains('overflowed')) {
      fail('استثناء غير متوقع في الواجهة: $msg');
    }
    print('layout overflow ignored: ${msg.split('\n').first}');
  }
}

Future<void> unpump(WidgetTester t) async {
  await t.pumpWidget(const MaterialApp(home: SizedBox()));
  await settle(t);
  // عميل الـhttp بيسيب مؤقت اتصال 15 ثانية؛ بنقدّم وقت وهمي عشان يتقفل
  // قبل ما الاختبار يتأكد إن مفيش مؤقتات معلّقة.
  await t.pump(const Duration(seconds: 20));
}

Future<dynamic> _raw(String url, String method, String path, {String? token, Map? body}) async {
  final c = HttpClient();
  final req = await c.openUrl(method, Uri.parse('$url/api$path'));
  req.headers.set('Content-Type', 'application/json');
  if (token != null) req.headers.set('Authorization', 'Bearer $token');
  if (body != null) {
    final bytes = utf8.encode(jsonEncode(body));
    req.contentLength = bytes.length;
    req.add(bytes);
  }
  final res = await req.close();
  final txt = await res.transform(utf8.decoder).join();
  c.close();
  if (res.statusCode >= 400) throw StateError('$method $path -> ${res.statusCode}: $txt');
  return txt.trim().isEmpty ? null : jsonDecode(txt);
}

void main() {
  final url = Platform.environment['API_URL'];
  final seedPath = Platform.environment['CART_SEED'] ?? '/tmp/cartseed.json';
  final skip = url == null || !File(seedPath).existsSync();

  late api.LaqinoApi cust, cour, shopA, shopB;
  late Restaurant shopAObj, shopBObj;
  late int shopAId, shopBId, itemA;
  late String custToken, shopBToken;
  int multiId = 0, singleId = 0;

  setUpAll(() async {
    if (skip) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();

    final seed = jsonDecode(File(seedPath).readAsStringSync()) as Map;
    final custPhone = seed['customer']['phone'] as String;
    final custPass = seed['customer']['password'] as String;
    final shops = (seed['shops'] as List).cast<Map>();

    cust = api.LaqinoApi(base: url);
    custToken = (await cust.login(custPhone, custPass))['token'] as String;
    cour = api.LaqinoApi(base: url);
    await cour.login(seed['courier']['phone'] as String,
        seed['courier']['password'] as String);
    shopA = api.LaqinoApi(base: url);
    await shopA.login(shops[0]['phone'] as String, shops[0]['password'] as String);
    shopB = api.LaqinoApi(base: url);
    shopBToken = (await shopB.login(shops[1]['phone'] as String, shops[1]['password'] as String))['token'] as String;
    shopAId = shops[0]['shop_id'] as int;
    shopBId = shops[1]['shop_id'] as int;
    itemA = shops[0]['item_id'] as int;

    // المحلات الحقيقية زي ما التطبيق بيحمّلها بعد الدخول
    live.client = cust;
    live.active = true;
    // المنطقة زي ما التطبيق بيحلها بعد الدخول (من /me) — من غيرها loadShops
    // بيرجع قايمة فاضية والشاشة ما بتلاقيش المحلات.
    await live.resolveRegion(3);
    await live.loadShops();
    shopAObj = restaurants.firstWhere((r) => r.id == shopAId);
    shopBObj = restaurants.firstWhere((r) => r.id == shopBId);
    await cour.courierSetOnline(true);
    await cour.courierHeartbeat();
    // كل طلب سلة مفتوح من تشغيل سابق يتلغي، عشان الاختبار يبدأ نضيف.
    final open = await cust.cartOrders();
    for (final o in open) {
      if (!['completed', 'cancelled'].contains(o.status)) {
        try {
          await cust.cancelOrder(o.id);
        } catch (_) {}
      }
    }
  });

  testWidgets('سلة من محلين من الواجهة = أوردر واحد بمحطتين وتوصيلة واحدة', (t) async {
    live.client = cust;
    live.active = true;
    final cart = CartModel();
    await t.binding.setSurfaceSize(const Size(430, 1800));

    // 1) إضافة صنف من المحل الأول من شاشته الحقيقية (منيو السيرفر)
    await t.pumpWidget(wrapPage(RestaurantPage(cart: cart, restaurant: shopAObj)));
    await settleTolerant(t);
    await t.tap(find.byIcon(Icons.add_outlined).first);
    await settleTolerant(t);
    expect(cart.lines.length, 1, reason: 'الصنف الأول لازم يدخل السلة');
    expect(cart.lines.first.shopId, shopAId);
    expect(cart.lines.first.itemId, itemA);

    // 2) إضافة صنف من المحل التاني من شاشته
    await unpump(t);
    await t.pumpWidget(wrapPage(RestaurantPage(cart: cart, restaurant: shopBObj)));
    await settleTolerant(t);
    await t.tap(find.byIcon(Icons.add_outlined).first);
    await settleTolerant(t);
    expect(cart.shops.length, 2, reason: 'السلة فيها محلين');
    expect(cart.lines.length, 2);

    // 3) شاشة السلة الحقيقية: المحلين ظاهرين
    await unpump(t);
    await t.pumpWidget(wrapPage(CartPage(cart: cart)));
    await settle(t);
    expect(find.byType(LiveCartPage), findsOneWidget);
    expect(find.text(shopAObj.name), findsWidgets);
    expect(find.text(shopBObj.name), findsWidgets);

    // 4) تعديل الكمية (+ ثم -) وحذف سطر
    final beforeQty = cart.lines.first.qty;
    await t.tap(find.byIcon(Icons.add_outlined).first);
    await settle(t);
    expect(cart.lines.first.qty, beforeQty + 1, reason: 'زر + يزوّد الكمية');
    await t.tap(find.byIcon(Icons.remove_outlined).first);
    await settle(t);
    expect(cart.lines.first.qty, beforeQty, reason: 'زر − يرجّع الكمية');
    // الحذف: ننزّل الكمية لصفر
    await t.tap(find.byIcon(Icons.remove_outlined).first);
    await settle(t);
    expect(cart.lines.length, 1, reason: 'الكمية صفر تشيل السطر من السلة');

    // 5) نرجّع المحل اللي اتحذف من شاشته وبعدها نأكد الطلب
    await unpump(t);
    await t.pumpWidget(wrapPage(RestaurantPage(cart: cart, restaurant: shopAObj)));
    await settleTolerant(t);
    await t.tap(find.byIcon(Icons.add_outlined).first);
    await settleTolerant(t);
    expect(cart.shops.length, 2);

    await unpump(t);
    await t.pumpWidget(wrapPage(CartPage(cart: cart)));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'شارع الاختبار 9 — الدور التاني');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);
    // 6) شاشة التتبع = تتبع السلة (أوردر واحد بمحطات)
    expect(find.byType(LiveTrackingPage, skipOffstage: false), findsOneWidget,
        reason: 'كل الطلبات بتمر على السلة');

    final orders = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders', token: custToken)) as List);
    final fresh = (orders!.first as Map);
    multiId = fresh['id'] as int;
    expect((fresh['stops'] as List).length, 2, reason: 'أوردر واحد فيه محطتين');
    expect(fresh['status'], 'searching');
    // الأجرة المرجعية للرحلة (أجرة المنطقة) — المندوب بيقترح بعدين وأجرة واحدة للطلب كله.
    expect((fresh['reference_fee'] as num?)?.toDouble(), 30,
        reason: 'أجرة مرجعية واحدة للرحلة');
    expect(fresh['fee'], isNull, reason: 'مفيش أجرة مقترحة قبل المندوب');
    final deliv = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/delivery/orders', token: custToken)) as List);
    expect(deliv!.any((o) => (o as Map)['id'] == multiId), isFalse,
        reason: 'مش طلب دليفري منفصل على مسار main');
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('محل واحد كمان بيمر على السلة: أوردر واحد بمحطة واحدة', (t) async {
    live.client = cust;
    live.active = true;
    // أرقام الطلبات في جدول السلة مستقلة عن جدول الدليفري: بنقارن اللي كان
    // موجود قبل الطلب باللي بعده، مش الأرقام نفسها.
    final delivBefore = await t.runAsync(() async =>
        ((await _raw(url!, 'GET', '/delivery/orders', token: custToken)) as List)
            .map((o) => (o as Map)['id'])
            .toSet());
    final cartBefore = await t.runAsync(() async =>
        ((await _raw(url!, 'GET', '/cart/orders', token: custToken)) as List)
            .map((o) => (o as Map)['id'])
            .toSet());
    final cart = CartModel();
    await t.binding.setSurfaceSize(const Size(430, 1600));
    await t.pumpWidget(wrapPage(RestaurantPage(cart: cart, restaurant: shopAObj)));
    await settleTolerant(t);
    await t.tap(find.byIcon(Icons.add_outlined).first);
    await settleTolerant(t);
    expect(cart.lines.length, 1);
    await unpump(t);
    await t.pumpWidget(wrapPage(CartPage(cart: cart)));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'شارع الاختبار 11');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    await settle(t);
    expect(find.byType(LiveTrackingPage, skipOffstage: false), findsOneWidget);
    final orders = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders', token: custToken)) as List);
    final fresh = (orders!.first as Map);
    singleId = fresh['id'] as int;
    expect(cartBefore!.contains(singleId), isFalse, reason: 'طلب سلة جديد');
    expect((fresh['stops'] as List).length, 1, reason: 'طلب محل واحد = محطة واحدة');
    final deliv = await t.runAsync(() async =>
        ((await _raw(url!, 'GET', '/delivery/orders', token: custToken)) as List)
            .map((o) => (o as Map)['id'])
            .toSet());
    expect(deliv!.difference(delivBefore!), isEmpty,
        reason: 'محل واحد كمان بيمر على السلة — مفيش طلب دليفري جديد على مسار main');
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('لوحة المحل: محطة السلة تظهر وتتقبل وتتجهز من الواجهة', (t) async {
    live.client = shopB;
    live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2000));
    await t.pumpWidget(wrapPage(const ShopDashboardScreen()));
    await settle(t);
    await t.tap(find.text('الطلبات', skipOffstage: false));
    await settle(t);
    expect(find.text('طلبات السلة'), findsWidgets, reason: 'قسم السلة في تبويب الطلبات');
    expect(find.textContaining('محطة'), findsWidgets);
    await t.tap(find.text('قبول المحطة', skipOffstage: false).first);
    await settle(t);
    await t.tap(find.text('تم التجهيز للاستلام', skipOffstage: false).first);
    await settle(t);
    final stops = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/shop/$shopBId/stops', token: shopBToken)) as List);
    expect(stops!.any((s) => (s as Map)['order_id'] == multiId && s['status'] == 'ready'), isTrue,
        reason: 'محطة المحل بقت ready من الواجهة');
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('لوحة المندوب: قبول وأجرة واستلام المحطتين وتسليم بالكود', (t) async {
    live.client = cour;
    live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2400));
    // المندوب لازم يكون «متصل» دلوقتي: من غير إشارة حديثة اللوحة بتعرض «أنت مش متاح» ومفيش طلبات.
    await t.runAsync(() async {
      await cour.courierSetOnline(true);
      await cour.courierHeartbeat();
    });
    await t.pumpWidget(wrapPage(const CourierDashboardScreen()));
    // اللوحة بتحمّل 4 نداءات، وبعدها لوحة السلة بتحمّل لوحدها — بنستنى لحد 60 ثانية
    final avCount = await t.runAsync(() async => (await cour.cartCourierAvailable()).length);
    // ignore: avoid_print
    print('DBG cart available for courier = $avCount');
    var found = false;
    for (var i = 0; i < 6 && !found; i++) {
      await settle(t);
      found = find.text('طلبات سلة متاحة', skipOffstage: false).evaluate().isNotEmpty;
      if (!found) {
        // لوحة السلة بتحدّث نفسها كل 10 ثواني — بنقدّم الساعة الوهمية عشان التايمر يضرب
        await t.pump(const Duration(seconds: 11));
        await settle(t);
        found = find.text('طلبات سلة متاحة', skipOffstage: false).evaluate().isNotEmpty;
      }
    }
    final visible = [
      for (final e in find.byType(Text, skipOffstage: false).evaluate())
        if ((e.widget as Text).data != null) (e.widget as Text).data!
    ].toList();
    expect(found, isTrue, reason: 'لوحة طلبات السلة في تبويب «متاح» — اللي ظاهر: $visible');
    // اللوحة بترتّب الطلبات المتاحة من الأحدث، وفيه طلب المحل الواحد من
    // الاختبار اللي فات لسه بحث — لازم نقبل كارت الطلب متعدد المحطات بالظبط.
    final multiCard = find.ancestor(
        of: find.text('طلب سلة $multiId', skipOffstage: false),
        matching: find.byType(AppCard, skipOffstage: false));
    expect(multiCard, findsOneWidget, reason: 'كارت طلب السلة $multiId في المتاح');
    await t.tap(find.descendant(
        of: multiCard,
        matching: find.text('قبول الطلب واقتراح أجرة', skipOffstage: false)));
    await settle(t);
    // تبويب «طلبي الحالي» → كارت السلة: اقتراح الأجرة
    await t.tap(find.text('طلبي الحالي', skipOffstage: false));
    await settle(t);
    expect(find.byKey(Key('cart_fare_$multiId')), findsOneWidget);
    await t.enterText(find.byKey(Key('cart_fare_$multiId')), '45');
    await t.pump();
    await t.tap(find.text('اقترح', skipOffstage: false).first);
    await settle(t);
    // العميل يوافق على الأجرة (شاشة التتبع عند العميل فيها زر «قبول»)
    await t.runAsync(() async {
      await cust.approveFare(multiId, seenFee: 45);
    });
    // إعادة بناء اللوحة عشان كارت السلة يقرأ الحالة الجديدة
    await unpump(t);
    await t.pumpWidget(wrapPage(const CourierDashboardScreen()));
    await settle(t);
    await t.tap(find.text('طلبي الحالي', skipOffstage: false));
    await settle(t);
    expect(find.textContaining('استلمت من'), findsWidgets);
    await t.tap(find.textContaining('استلمت من').first);
    await settle(t);
    await t.tap(find.textContaining('استلمت من').first);
    await settle(t);
    await t.tap(find.text('في الطريق للعميل', skipOffstage: false).first);
    await settle(t);
    await t.tap(find.text('وصلت عند العميل', skipOffstage: false).first);
    await settle(t);
    final view = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders/$multiId', token: custToken)) as Map);
    final code = '${view!['delivery_code']}';
    await t.enterText(find.byKey(Key('cart_code_$multiId')), code);
    await t.pump();
    await t.tap(find.text('تم التسليم', skipOffstage: false).first);
    await settle(t);
    final done = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders/$multiId', token: custToken)) as Map);
    expect(done!['status'], 'completed', reason: 'الرحلة قفلت مسلَّمة بكود واحد');
    // العميل: شاشة التتبع بتقول «تم التوصيل»
    live.client = cust;
    await unpump(t);
    await t.pumpWidget(wrapPage(LiveTrackingPage(orderId: multiId)));
    await settle(t);
    expect(find.text('تم التوصيل'), findsWidgets);
    // و«طلباتي» بتحمّل من غير خطأ مع مفتاح السلة مفتوح
    await unpump(t);
    await t.pumpWidget(wrapPage(const MyDeliveryOrdersPage()));
    await settle(t);
    expect(find.text('حاول تاني'), findsNothing, reason: 'مفيش خطأ تحميل طلبات');
    expect(find.textContaining('طلب #'), findsWidgets, reason: 'طلبات السلة ظاهرة في طلباتي');
    await t.binding.setSurfaceSize(null);
  }, skip: skip);
}
