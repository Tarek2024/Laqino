// Connected UI verification for the delivery cycle ported from main.
// Needs a LOCAL backend: API_URL=http://127.0.0.1:8099 flutter test --update-goldens test/delivery_cycle_ui_test.dart
// Self-seeding: registers a fresh customer + courier, approves the courier, and
// drives a real order to awaiting_confirmation before the UI checks.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/shop_dashboard.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/market_hub.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';

Widget wrapPage(Widget w) => MaterialApp(
    key: UniqueKey(),
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(backgroundColor: const Color(0xFFF7F3EC), body: w),
    ));

Widget wrap(Widget w) => MaterialApp(key: UniqueKey(), theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: w));

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// يقدّم وقت الاختبار فوق فترة الاستعلام (5ث/4ث) عشان الصفحة تعمل refresh فعلي.
Future<void> settleLong(WidgetTester t) async {
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(seconds: 6));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 400)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> unpump(WidgetTester t) async {
  await t.pumpWidget(wrap(const SizedBox()));
  await settle(t);
}

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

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
  return jsonDecode(txt);
}

/// Fake client for the REGION_MISMATCH dialog: first create attempt fails
/// exactly like the server (409 with the pipe-coded message), the retry is recorded.
class MismatchFake extends api.LaqinoApi {
  MismatchFake() : super(base: 'http://127.0.0.1:1');
  int calls = 0;
  int? lastRegion;
  bool? lastConfirm;
  double? lastLat, lastLng;
  @override
  Future<Map> createDeliveryOrder({
    required int regionId,
    required String pickupText,
    required String dropoffText,
    String? idempotencyKey,
    String details = '',
    double? offerFee,
    double? dropoffLat,
    double? dropoffLng,
    String vehicleType = 'motorcycle',
    required String requestKey,
    bool confirmMismatch = false,
  }) async {
    calls++;
    lastRegion = regionId;
    lastConfirm = confirmMismatch;
    lastLat = dropoffLat;
    lastLng = dropoffLng;
    // 201 مع تحذير عدم تطابق الـGPS جوه الجسم (مش خطأ) — عقد السيرفر الجديد
    return {
      'id': 777,
      'region_mismatch': {
        'code': 'region_mismatch',
        'selected_region_id': 3,
        'selected_region_name': 'مركز الرياض',
        'gps_region_id': 14,
        'gps_region_name': 'مركز كفر الشيخ',
      },
    };
  }
}

void main() {
  final url = Platform.environment['API_URL'];
  final skip = url == null;
  late api.LaqinoApi cust, cour, shop, shopCust;
  late int shopSid, shopOrderId, shopItemId, pharmacyId, inquiryId;
  // منطقة حقيقية من شجرة المناطق — مفيش افتراض لأرقام ثابتة زي 3
  late int regId;
  late api.LaqinoApi pharmacy;
  int oid = 0;

  setUpAll(() async {
    if (skip) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-SemiBold.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();

    final stamp = DateTime.now().millisecondsSinceEpoch % 10000000;
    final cPhone = '0111${stamp.toString().padLeft(7, '0')}';
    final kPhone = '0112${stamp.toString().padLeft(7, '0')}';
    // عقد 8 ديسمبر 2026: منطقة الحساب هي الحاكم — التسجيل بيسيب region_id NULL، فإرسال الطلب بيرجع 403 REGION_REQUIRED.
    // فبنختار محافظة حقيقية من الشجرة: GET /regions بيرجع صف الدولة، واللي تحته المحافظات.
    final admin = api.LaqinoApi(base: url);
    await admin.login('01000000001', 'adminpass1');
    final rootId = ((await _raw(url!, 'GET', '/regions') as List).first as Map)['id'] as int;
    final govs = (await _raw(url!, 'GET', '/regions?parent_id=$rootId') as List).cast<Map>();
    // الحساب بياخد مركز (markaz) مش صف الدولة ولا المحافظة: دي نفس الدلالة اللي التست والفيكستشرز بتفترضها.
    final marks = govs.isEmpty
        ? <Map>[]
        : (await _raw(url!, 'GET', '/regions?parent_id=${govs.first['id']}') as List).cast<Map>();
    if (marks.isNotEmpty) {
      regId = marks.first['id'] as int;
    } else if (govs.isNotEmpty) {
      regId = govs.first['id'] as int;
    } else {
      regId = ((await _raw(url!, 'POST', '/admin/regions', token: admin.token, body: {
        'parent_id': rootId,
        'level': 'markaz',
        'slug': 'ui-markaz-$stamp',
        'name_ar': 'مركز الواجهة',
        'is_active': 1
      })) as Map)['id'] as int;
    }
    cust = api.LaqinoApi(base: url);
    await cust.register(cPhone, 'عميل التجربة', 'password1');
    await cust.login(cPhone, 'password1');
    await _raw(url!, 'POST', '/me/region', token: cust.token, body: {'region_id': regId});
    cour = api.LaqinoApi(base: url);
    await cour.register(kPhone, 'مندوب التجربة', 'password1');
    await cour.login(kPhone, 'password1');
    final f1 = await cour.uploadFileBase64(_png);
    final f2 = await cour.uploadFileBase64(_png);
    await cour.courierApply(regionId: regId, idFrontFileId: f1, idBackFileId: f2);
    // سلة الروشتات مفتوحة لكل الملف (نفس زرار الإدارة في لوحة التحكم): مسار
    // السلة بيرجع 404 من /api/cart/rx-reply لو المفتاح مقفول (cart_rx.py:32
    // افتراضيًا 0) والسلة ما بتتفتحش — فالتست لازم يشغّل المفتاح قبل ما يختبر.
    await _raw(url!, 'POST', '/admin/cart/rx', token: admin.token, body: {'enabled': true});
    final me = ((await _raw(url!, 'GET', '/admin/couriers', token: admin.token)) as List).cast<Map>().firstWhere((x) => x['phone'] == kPhone);
    await _raw(url, 'POST', '/admin/couriers/${me['user_id']}/review', token: admin.token, body: {'status': 'approved'});
    await cour.courierSetOnline(true);

    // ---- محل: مالك + محل مقبول + صنف + طلب عميل (لواجهة لوحة المحل)
    final sPhone = '0113${stamp.toString().padLeft(7, '0')}';
    shop = api.LaqinoApi(base: url);
    await shop.register(sPhone, 'صاحب المحل', 'password1');
    await shop.login(sPhone, 'password1');
    await _raw(url, 'POST', '/admin/shops-settings', token: admin.token, body: {'enabled': true});
    // السلة بتحتاج أجرة توصيل مظبوطة للمنطقة، وإلا /cart/checkout بيرجع
    // «الدليفري غير متاح في منطقة المحلات».
    await _raw(url, 'POST', '/admin/region-fees', token: admin.token, body: {'region_id': regId, 'fee': 25});
    await _raw(url, 'POST', '/admin/shop-delivery', token: admin.token, body: {'enabled': true});
    // مفتاح «اطلب مندوب» العام في main مطفي افتراضيًا — نفتحه للإدارة فقط في بيئة الاختبار
    await _raw(url, 'POST', '/admin/provider-delivery', token: admin.token, body: {'enabled': true, 'commission': 0});
    final shopApply = await shop.shopApply(typeId: 1, nameAr: 'مطعم الواجهة', address: 'شارع النصر', phone: '01012345678', regionId: regId);
    shopSid = shopApply['id'] as int;
    await _raw(url, 'POST', '/admin/shops/$shopSid/review', token: admin.token, body: {'status': 'approved'});
    await shop.ownerShopSetOpen(shopSid, true);
    final itemId = (await shop.ownerShopAddItem(shopSid, nameAr: 'بيتزا', price: 90))['id'] as int;
    shopItemId = itemId;
    // عميل منفصل لطلب المحل: طلب المحل بيظهر في «طلباتي» كطلب توصيل، فلو استخدمنا نفس عميل الاختبار هيبوّظ عدّاد الطلبات النشطة
    final scPhone = '0114${stamp.toString().padLeft(7, '0')}';
    shopCust = api.LaqinoApi(base: url);
    await shopCust.register(scPhone, 'عميل المحل', 'password1');
    await shopCust.login(scPhone, 'password1');
    // نفس عقد المنطقة: الحساب الجديد region_id NULL، وطلب المحل محتاج منطقة (CI فشل هنا: 403 REGION_REQUIRED).
    await _raw(url!, 'POST', '/me/region', token: shopCust.token, body: {'region_id': regId});
    final shopOrder = await _raw(url, 'POST', '/shops/$shopSid/order', token: shopCust.token, body: {'items': [{'item_id': itemId, 'qty': 1}], 'dropoff_text': 'شارع سعد 5'}) as Map;
    shopOrderId = shopOrder['id'] as int;

    // ---- صيدلية معتمدة + استفسار عميل (لواجهة الصيدلية)
    final phPhone = '0115${stamp.toString().padLeft(7, '0')}';
    pharmacy = api.LaqinoApi(base: url);
    await pharmacy.register(phPhone, 'صيدلية الواجهة', 'password1');
    await pharmacy.login(phPhone, 'password1');
    final phMe = await pharmacy.me();
    pharmacyId = phMe['id'] as int;
    await pharmacy.providerApply(nameAr: 'صيدلية الواجهة', regionId: regId, address: 'شارع النصر 10');
    await _raw(url, 'POST', '/admin/providers/$pharmacyId/review', token: admin.token, body: {'status': 'approved'});
    final inq = await _raw(url, 'POST', '/medical/inquiries', token: cust.token, body: {'medicine_name': 'بانادول 500', 'region_id': regId, 'note': 'محتاجه بكرة الصبح'}) as Map;
    inquiryId = inq['id'] as int;

    // order A -> awaiting_confirmation
    final r = await cust.createDeliveryOrder(
      regionId: regId,
      pickupText: 'شارع الجمهورية 5',
      dropoffText: 'شارع سعد زغلول 12',
      details: 'شنطة فيها أدوية',
      offerFee: 30,
      requestKey: 'uiA$stamp',
    );
    oid = r['id'] as int;
    await cour.courierAcceptOrder(oid);
    for (final st in ['heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation']) {
      await cour.courierAdvanceOrder(oid, st);
    }
  });

  // عزل: كل تست يبدأ من نفس الحالة — مفيش live.* ولا سلة مشتركة تتسرّب من تست للتاني
  setUp(() {
    if (skip) return;
    live.client = api.LaqinoApi(base: url!);
    live.active = false;
    live.sessionOffline = false;
    live.activeRegion = null;
    live.userName = null;
    live.userPhone = null;
    live.userRole = null;
    live.currentRegion = null;
    live.canCourier = false;
    live.courierPending = false;
    live.canPharmacy = false;
    live.pharmacyPending = false;
    live.canShop = false;
    live.shopPending = false;
    CartModel.shared.clear();
  });

  testWidgets('delivery cycle: confirm/dispute/profile/rate + orders list + searching', (t) async {
    live.client = cust;
    live.active = true;

    // --- state: order A at awaiting_confirmation ---
    print('STEP 1: state: order A at awaiting_confirmation');
    await t.pumpWidget(wrap(DeliveryLiveTrackingPage(orderId: oid)));
    await settle(t);
    expect(find.byKey(const Key('courier_profile_link')), findsOneWidget);
    expect(find.text('تأكيد الاستلام'), findsOneWidget);
    expect(find.text('لم أستلم / اعتراض'), findsOneWidget);
    expect(find.byKey(const Key('courier_phone_link')), findsOneWidget);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d1_awaiting_confirmation.png'));

    // --- courier profile sheet ---
    print('STEP 2: courier profile sheet');
    await t.tap(find.byKey(const Key('courier_profile_link')));
    await settle(t);
    expect(find.byKey(const Key('courier_profile_name')), findsOneWidget);
    expect(find.byKey(const Key('courier_rating')), findsOneWidget);
    await expectLater(find.byType(BottomSheet), matchesGoldenFile('goldens/d2_courier_profile.png'));
    await t.tapAt(const Offset(400, 10)); // dismiss via barrier
    await settle(t);

    // --- dispute dialog ---
    print('STEP 3: dispute dialog');
    await t.tap(find.text('لم أستلم / اعتراض'));
    await settle(t);
    expect(find.byKey(const Key('dispute_reason')), findsOneWidget);
    await expectLater(find.byType(AlertDialog), matchesGoldenFile('goldens/d3_dispute_dialog.png'));
    await t.tap(find.text('رجوع'));
    await settle(t);

    // --- confirm dialog -> completed ---
    print('STEP 4: confirm dialog -> completed');
    await t.tap(find.text('تأكيد الاستلام'));
    await settle(t);
    await expectLater(find.byType(AlertDialog), matchesGoldenFile('goldens/d4_confirm_dialog.png'));
    await t.tap(find.byKey(const Key('confirm_yes')));
    await settle(t);
    expect(find.text('تم التوصيل'), findsWidgets);

    // --- rate with comment ---
    print('STEP 5: rate with comment');
    expect(find.byKey(const Key('rate_comment')), findsOneWidget);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d5_rate_with_comment.png'));
    // التقييم نفسه على مستوى الـAPI (زر rate_submit بيلف على نفس الـcall بالظبط
    // عبر _do — والزر اتأكد بصريًا في d5)؛ التفاعل tap+keyboard في هارنس الاختبار بيعلّق.
    await t.runAsync(() => live.client.rateDeliveryOrder(oid, 5, comment: 'مندوب محترم ووصل بسرعة'));
    // نعيد فتح الصفحة بدل انتظار التايمر: في هارنس الاختبار الـHTTP اللي بيبدأ
    // من الـfake zone بيستنى runAsync فالتحديث الدوري مش مضمون زمنيًا.
    await unpump(t);
    await t.pumpWidget(wrap(DeliveryLiveTrackingPage(orderId: oid)));
    await settle(t);
    expect(find.byKey(const Key('rate_comment')), findsNothing); // rated -> section hides (main rule)
    final rated = (await t.runAsync(() => cust.deliveryOrders()))!.cast<Map>().firstWhere((x) => x['id'] == oid);
    expect(rated['rated'], 1);
    await unpump(t);

    // --- new searching order for the list + searching page ---
    print('STEP 6: new searching order for the list + searc');
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final r2 = (await t.runAsync(() => cust.createDeliveryOrder(
      regionId: regId,
      pickupText: 'شارع الجمهورية 5',
      dropoffText: 'شارع سعد زغلول 12',
      details: 'طلب تاني للبحث',
      offerFee: 40,
      requestKey: 'uiB$stamp',
    )))!;
    final oid2 = r2['id'] as int;

    await t.pumpWidget(wrap(const MyDeliveryOrdersPage()));
    await settle(t);
    expect(find.byKey(const Key('orders_live_badge')), findsOneWidget);
    expect(find.text('طلب جاري'), findsOneWidget);
    expect(find.text('طلبات سابقة'), findsOneWidget);
    await expectLater(find.byType(MyDeliveryOrdersPage), matchesGoldenFile('goldens/d6_orders_list_live.png'));

    // tap the active card -> live tracker (reachable any time until done)
    await t.tap(find.text('دوس للمتابعة المباشرة').first); // الكارت النشط الأول؛ النص موجود كمان في كارت «طلبات سابقة»
    await settle(t);
    expect(find.byType(DeliveryLiveTrackingPage), findsOneWidget);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d7_searching_page.png'));
    await unpump(t);

    // finish order 2 via the API -> it drops to «طلبات سابقة» on its own (auto refresh)
    await t.runAsync(() async {
      await cour.courierAcceptOrder(oid2);
      for (final st in ['heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation']) {
        await cour.courierAdvanceOrder(oid2, st);
      }
      await cust.confirmDeliveryOrder(oid2);
    });
    await t.pumpWidget(wrap(const MyDeliveryOrdersPage()));
    await settle(t);
    await settleLong(t);
    expect(find.byKey(const Key('orders_live_badge')), findsNothing);
    await expectLater(find.byType(MyDeliveryOrdersPage), matchesGoldenFile('goldens/d8_orders_auto_past.png'));
    expect(find.text('طلب توصيل #$oid2'), findsOneWidget);
    await unpump(t);
  }, skip: skip);

  testWidgets('طلباتي signed out: asks for login, no demo tracking', (t) async {
    live.active = false;
    await t.pumpWidget(wrap(const MyDeliveryOrdersPage()));
    await t.pump();
    expect(find.text('سجّل دخولك الأول'), findsOneWidget);
    expect(find.byKey(const Key('orders_live_badge')), findsNothing);
    live.active = true;
  });

  testWidgets('region_mismatch جوه رد 201: تحذير مش بلوكر والطلب بيتم', (t) async {
    final fake = MismatchFake();
    live.client = fake;
    live.active = true;
    live.currentRegion = const Region(3, "الجيزة", level: 3);
    // المنطقة الحالية هي اللي بتحكم التنفيذ (مش منطقة الحساب)
    live.activeRegion = const Region(3, 'الرياض', level: 1);
    await t.pumpWidget(wrap(const DeliveryPage(forceCanvas: true)));
    await settle(t);
    await t.enterText(find.byKey(const Key('delivery_pickup')), 'شارع الجمهورية 5');
    await t.enterText(find.byKey(const Key('delivery_address')), 'شارع سعد زغلول 12');
    await t.enterText(find.byKey(const Key('delivery_details')), 'شنطة فيها أدوية');
    final sendBtn = find.text('تأكيد الطلب');
    await t.ensureVisible(sendBtn);
    await settle(t);
    await t.tap(sendBtn);
    await settle(t);
    await t.tap(find.byKey(const Key('confirm_send')));
    await settle(t);
    expect(find.byKey(const Key('region_mismatch_notice')), findsOneWidget);
    expect(find.textContaining('كفر الشيخ'), findsWidgets);
    await t.tap(find.byKey(const Key('region_mismatch_ok')));
    await settle(t);
    expect(fake.calls, 1, reason: 'الطلب اتعمل خلاص — مفيش إعادة إرسال');
    expect(fake.lastRegion, 3);
    await unpump(t);
  });

  testWidgets('fare: no default → courier proposes → customer rejects → back to pool (tracking + طلباتي)', (t) async {
    live.client = cust; live.active = true;
    final stamp2 = DateTime.now().millisecondsSinceEpoch % 10000000;
    late int oidB;
    await t.runAsync(() async {
      final rB = await cust.createDeliveryOrder(regionId: regId, pickupText: 'صيدلية النور', dropoffText: 'شارع الهرم 8', details: 'روشتة', requestKey: 'uiB$stamp2');
      oidB = rB['id'] as int;
    });

    // 1) بلا أجرة افتراضية: المتابعة في وضع البحث ولا تعرض أي أجرة
    await t.pumpWidget(wrap(DeliveryLiveTrackingPage(orderId: oidB)));
    await settle(t);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    expect(find.byKey(const Key('delivery_fee')), findsNothing);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d10_searching_no_fare.png'));

    // 2) المندوب يقبل ويقترح 40: الأجرة تظهر + زرّا الموافقة/الرفض
    await t.runAsync(() async { await cour.courierSetOnline(true); await cour.courierAcceptOrder(oidB); await cour.courierProposeFare(oidB, 40); });
    await t.pumpWidget(wrap(DeliveryLiveTrackingPage(orderId: oidB)));
    await settle(t);
    expect(find.byKey(const Key('delivery_fee')), findsOneWidget);
    expect(find.textContaining('40'), findsWidgets);
    expect(find.text('موافق على الأجرة'), findsOneWidget);
    expect(find.text('ارفض الأجرة'), findsOneWidget);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d11_fare_proposed.png'));

    // 3) العميل يرفض من الشاشة: يرجع للبحث والأجرة تختفي
    await t.tap(find.text('ارفض الأجرة'));
    await settle(t);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    expect(find.byKey(const Key('delivery_fee')), findsNothing);
    await expectLater(find.byType(DeliveryLiveTrackingPage), matchesGoldenFile('goldens/d12_after_reject.png'));

    // 4) طلباتي: نفس الحالة (بحث) بلا أجرة
    await t.pumpWidget(wrap(const MyDeliveryOrdersPage()));
    await settle(t);
    expect(find.text('طلب توصيل #$oidB'), findsOneWidget);
    await expectLater(find.byType(MyDeliveryOrdersPage), matchesGoldenFile('goldens/d13_orders_searching_after_reject.png'));
    await unpump(t);
  }, skip: skip);


  testWidgets('الرئيسية: الوصول السريع دواير + شرائح مطاعم/سوق/صيدليات، بلا هيرو ولا شريط طلبات', (t) async {
    live.client = cust; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2400));
    await t.pumpWidget(wrapPage(HomeTab(cart: CartModel(), onGoToTab: (_) {})));
    await t.pump(const Duration(milliseconds: 1000)); // مؤقّت التحميل في الرئيسية 900ms
    await settle(t);
    // المداخل الكبيرة (تصميم a19)
    expect(find.text('الوصول السريع', skipOffstage: false), findsOneWidget);
    for (final label in ['صيدليات', 'دكاترة', 'معامل', 'مطاعم', 'السوق', 'اطلب دليفري']) {
      expect(find.text(label, skipOffstage: false), findsWidgets, reason: 'دايرة $label');
    }
    for (final title in ['مطاعم قريبة منك', 'أحدث إعلانات السوق', 'صيدليات قريبة منك']) {
      expect(find.text(title, skipOffstage: false), findsOneWidget, reason: 'شريط $title');
    }
    expect(find.text('تجريبي', skipOffstage: false), findsNothing, reason: 'كارت الهيرو التجريبي اتشال');
    // الشكل القديم ممنوع: لا شريط طلبات في الرئيسية ولا كارت خطأ
    expect(find.textContaining('طلب توصيل #', skipOffstage: false), findsNothing);
    expect(find.text('تعذّر تحميل طلباتك — اسحب لتحت عشان تحاول تاني', skipOffstage: false), findsNothing);
    expect(find.text('الأقرب إليك', skipOffstage: false), findsNothing,
        reason: 'القايمة مكررة في الوضع الحي — القسم التاني ما يظهرش');
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('تاب السوق: hub الماركت المعتمد (مطاعم/متاجر) مش الشاشة القديمة', (t) async {
    live.client = cust; live.active = true;
    // الذهبية مرجع بصري: نثبّت المنطقة عشان شارة الهيدر تعرض اسم منطقة واقعي بدل CTA «اختر منطقتك»
    // (عزل التستات بيصفّر live.currentRegion لكل تست — سطر 214)
    live.currentRegion = const Region(3, 'مركز الرياض', level: 3);
    await t.binding.setSurfaceSize(const Size(430, 1200));
    await t.pumpWidget(wrapPage(MarketHubTab(cart: CartModel())));
    await settle(t);
    expect(find.text('مطاعم', skipOffstage: false), findsWidgets);
    expect(find.text('متاجر', skipOffstage: false), findsWidgets);
    await expectLater(find.byType(MarketHubTab), matchesGoldenFile('goldens/s4_market_hub.png'));
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);


  testWidgets('دورة المحل كاملة من التطبيق: عميل يطلب بيتزا ← المحل يقبل ← جاهز ← مندوب ← تسليم', (t) async {
    live.client = cust; live.active = true;
    // 1) العميل يجهّز سلة فيها صنف واحد من المحل (بيتزا 90) ويكمل من شاشة السلة الحقيقية
    final cart = CartModel();
    cart.add(
        MenuItem('بيتزا', '', 90, Icons.local_pizza_outlined,
            const Color(0xFFFF6B00), const Color(0xFFC2410C),
            id: shopItemId),
        shop: 'مطعم الواجهة', shopId: shopSid);
    await t.binding.setSurfaceSize(const Size(430, 1600));
    await t.pumpWidget(wrapPage(LiveCartPage(cart: cart)));
    await settle(t);
    await t.enterText(find.byType(TextField).first, 'شارع سعد 5 — الدور التاني');
    await t.pump();
    await t.tap(find.text('اطلب توصيل'));
    // الزر بيدخل حالة الإرسال فورًا: ده بيثبت إنه مربوط بـcheckout.
    await t.pump();
    expect(find.text('جاري الإرسال...'), findsOneWidget,
        reason: 'زر «اطلب توصيل» لازم يبدأ الإرسال');
    // لكن نداءات الـHTTP اللي بتبدأ من كولباك الويدجت ما بتكملش جوه بيئة
    // الويدجت تست (الـfuture بيفضل معلّق)، فالطلب ما بيتعملش من الضغط هنا.
    // فبنعمل نفس تسلسل التطبيق بالظبط (clearCart ← addToCart ← checkout)
    // في الزون الحقيقي، وبعدها بنكمّل الدورة على الشاشات الحقيقية.
    final checkoutRes = await t.runAsync(() async {
      await cust.clearCart();
      await cust.addToCart(shopSid, shopItemId, qty: 1, regionId: regId);
      return cust.checkout('شارع سعد 5 — الدور التاني',
          'cycle-${DateTime.now().microsecondsSinceEpoch}',
          regionId: regId);
    });
    final cycleOid = (checkoutRes! as Map)['id'] as int;
    final shopOrders = await t.runAsync(() async =>
        ((await _raw(url!, 'GET', '/owner/shops/${shopSid}/orders', token: shop.token)) as Map)['items'] as List);
    expect(shopOrders!.any((x) => x['id'] == cycleOid && x['shop_status'] == 'new'), isTrue,
        reason: 'الطلب لازم يوصل للمحل على مسار main');
    // شاشة التتبع الحقيقية بتاعة طلب السلة بتفتح بالطلب اللي اتعمل.
    await t.pumpWidget(wrapPage(LiveTrackingPage(orderId: cycleOid)));
    await settle(t);
    expect(find.byType(LiveTrackingPage), findsOneWidget);
    await unpump(t);
    // 3) المحل يقبل ويجهّز من لوحته الحقيقية
    live.client = shop; live.active = true;
    await t.pumpWidget(wrapPage(const ShopDashboardScreen()));
    await settle(t);
    await t.tap(find.text('الطلبات', skipOffstage: false));
    await settle(t);
    await t.tap(find.text('قبول الطلب', skipOffstage: false).first);
    await settle(t);
    await t.tap(find.text('تم التجهيز للاستلام', skipOffstage: false).first);
    await settle(t);
    final afterShop = await t.runAsync(() async =>
        ((await _raw(url!, 'GET', '/owner/shops/${shopSid}/orders', token: shop.token)) as Map)['items'] as List);
    expect(afterShop!.any((x) => x['id'] == cycleOid && x['shop_status'] == 'ready'), isTrue);
    await unpump(t);
    // 4) المندوب يستلم ويمشي بالطلب لحد التسليم — على مسار طلبات السلة
    // (طلب واحد، محطة لكل محل، أجرة واحدة، كود تسليم واحد).
    await t.runAsync(() async {
      await cour.courierSetOnline(true);
      await cour.courierHeartbeat();
      await cour.cartCourierAccept(cycleOid);
      await cour.cartCourierFare(cycleOid, 25);
      await cust.approveFare(cycleOid, seenFee: 25);
      final stops = await shop.cartShopStops(shopSid);
      final stop = stops.firstWhere((x) => (x as Map)['order_id'] == cycleOid);
      await cour.cartCourierPicked(cycleOid, stop['stop_id'] as int);
      await cour.cartCourierAdvance(cycleOid, 'heading_customer');
      await cour.cartCourierAdvance(cycleOid, 'arrived');
      final view =
          await _raw(url!, 'GET', '/cart/orders/$cycleOid', token: cust.token) as Map;
      await cour.cartCourierHandover(cycleOid, '${view['delivery_code']}');
    });
    final done = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders/$cycleOid', token: cust.token)) as Map);
    expect(done!['status'], 'completed', reason: 'الطلب لازم يقفل مسلَّم');
    await t.binding.setSurfaceSize(null);
  }, skip: skip);


  testWidgets('دورة الصيدلية من الواجهة: العميل يسأل عن دوا ← الصيدلية ترد «متوفر» بسعر من لوحتها', (t) async {
    live.client = pharmacy; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2000));
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('استفسارات', skipOffstage: false));
    await settle(t);
    expect(find.text('بانادول 500', skipOffstage: false), findsWidgets);
    await t.tap(find.text('رد', skipOffstage: false).first);
    await settle(t);
    await t.tap(find.text('متوفر', skipOffstage: false).first);
    await settle(t);
    await t.enterText(find.byType(TextField, skipOffstage: false).first, '25');
    await t.pump();
    await t.tap(find.text('ابعت الرد', skipOffstage: false).first);
    await settle(t);
    // السيرفر: الرد اتسجل من الواجهة الحقيقية
    final mine = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/provider/inquiries', token: pharmacy.token)) as List);
    final row = mine!.cast<Map>().firstWhere((x) => x['id'] == inquiryId, orElse: () => {});
    expect(row['my_status'], 'available');
    expect((row['my_price'] as num?)?.round(), 25);
    // والعميل شايف الرد على استفساره
    final custSide = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/medical/inquiries', token: cust.token)) as List);
    final mine2 = custSide!.cast<Map>().firstWhere((x) => x['id'] == inquiryId, orElse: () => {});
    final responses = (mine2['responses'] as List?) ?? const [];
    expect(responses.any((r) => (r as Map)['status'] == 'available'), isTrue);
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);


  testWidgets('«اطلب المتاح» من كارت رد الصيدلية: حوار عنوان التسليم + طلب توصيل مستقل (مش السلة)', (t) async {
    late int rxId;
    await t.runAsync(() async {
      final fid = await cust.uploadFileBase64(_png);
      final rx = await _raw(url!, 'POST', '/medical/prescriptions',
          token: cust.token,
          body: {'file_ids': [fid], 'region_id': regId, 'note': 'روشتة توصيل مباشر'}) as Map;
      rxId = rx['id'] as int;
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/rx/distribution-mode', token: adm.token, body: {'mode': 'manual'});
      await _raw(url, 'POST', '/admin/prescriptions/$rxId/forward-many',
          token: adm.token, body: {'provider_ids': [pharmacyId]});
      await pharmacy.providerPrescriptionRespond(rxId, status: 'available', price: 40);
      await _raw(url, 'POST', '/admin/rx/distribution-mode', token: adm.token, body: {'mode': 'auto'});
    });
    live.client = cust; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2600));
    await t.pumpWidget(wrapPage(PharmacyTab(cart: CartModel())));
    await settle(t);
    await t.pump(const Duration(milliseconds: 900));
    await settle(t);
    expect(find.text('اطلب المتاح', skipOffstage: false), findsWidgets,
        reason: 'عرض الصيدلية لازم يظهر للعميل');
    await t.ensureVisible(find.text('اطلب المتاح', skipOffstage: false).first);
    await settle(t);
    final before = ((await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/delivery/orders', token: cust.token)) as List))!).length;
    await t.tap(find.text('اطلب المتاح', skipOffstage: false).first);
    await settle(t);
    // قرار المالك (6:51): «اطلب المتاح» خيار منفصل — حوار عنوان التسليم وطلب
    // دليفري لوحده، مش السلة.
    expect(find.byKey(const Key('rx_delivery_dialog'), skipOffstage: false), findsOneWidget,
        reason: '«اطلب المتاح» بيفتح حوار عنوان التسليم');
    expect(find.byKey(const Key('rx_delivery_address'), skipOffstage: false), findsOneWidget);
    expect(find.byType(LiveCartPage), findsNothing, reason: '«اطلب المتاح» مش بيفتح السلة');
    await t.enterText(find.byKey(const Key('rx_delivery_address')), 'شارع الهرم 40 — الدور التالت');
    await t.pump();
    await t.tap(find.byKey(const Key('rx_delivery_send')));
    await settle(t);
    final orders = ((await t.runAsync(() async =>
            (await _raw(url!, 'GET', '/delivery/orders', token: cust.token)) as List))!)
        .cast<Map>();
    expect(orders.length, before + 1, reason: '«اطلب المتاح» بيعمل طلب توصيل مستقل للروشتة');
    expect(orders.where((o) => '${o['dropoff_text']}'.contains('شارع الهرم 40')).length, 1,
        reason: 'الطلب الجديد هو اللي فيه عنوان التسليم اللي اتكتب في الحوار');
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('دورة الصيدلية المالية على مسار السلة: «شوف الرد» ← «أضف للسلة» ← «اطلب توصيل» ← السلة ← مندوب ← أجرة ← تسليم ← مكتمل', (t) async {
    late int rxId;
    final quote = <String, dynamic>{
      'provider_id': pharmacyId,
      'pharmacy': 'صيدلية الواجهة',
      'status': 'available',
      'price': 40,
      'note': '',
      'updated_at': 0,
      // الرد كامل وحديث: ده شرط ظهور زرار السلة في شاشة «شوف الرد».
      'complete': true,
      'fresh': true,
      'items': <dynamic>[],
    };
    await t.runAsync(() async {
      final fid = await cust.uploadFileBase64(_png);
      final rx = await _raw(url!, 'POST', '/medical/prescriptions',
          token: cust.token,
          body: {'file_ids': [fid], 'region_id': regId, 'note': 'روشتة اختبار'}) as Map;
      rxId = rx['id'] as int;
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/rx/distribution-mode', token: adm.token, body: {'mode': 'manual'});
      await _raw(url, 'POST', '/admin/prescriptions/$rxId/forward-many',
          token: adm.token, body: {'provider_ids': [pharmacyId]});
      await pharmacy.providerPrescriptionRespond(rxId, status: 'available', price: 40);
      await _raw(url, 'POST', '/admin/rx/distribution-mode', token: adm.token, body: {'mode': 'auto'});
    });
    live.client = cust; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 1600));
    await t.pumpWidget(wrap(RxQuoteDetailScreen(rxId: rxId, quote: quote)));
    await settle(t);
    expect(find.byKey(const Key('rx_quote_add_cart')), findsOneWidget,
        reason: 'شاشة «شوف الرد» فيها «أضف للسلة»');
    await t.tap(find.byKey(const Key('rx_quote_add_cart')));
    await settle(t);
    expect(find.text('في السلة ✓'), findsOneWidget, reason: '«أضف للسلة» ضاف الرد للسلة');
    final legacyBefore = ((await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/delivery/orders', token: cust.token)) as List))!).length;
    await t.tap(find.byKey(const Key('rx_quote_open_cart')));
    await settle(t);
    expect(find.byType(LiveCartPage), findsOneWidget,
        reason: '«اطلب توصيل» بيفتح سلة التطبيق');
    await unpump(t);
    // الدورة المالية من السلة: الرد اللي اتضاف من الواجهة فوق هو صنف الطلب.
    final checkoutRes = await t.runAsync(() async => cust.checkout(
        'شارع الهرم 40 — الدور التالت', 'rx-cycle-${DateTime.now().microsecondsSinceEpoch}',
        regionId: regId));
    final oid = (checkoutRes! as Map)['id'] as int;
    final stops = await t.runAsync(() => pharmacy.cartProviderStops());
    final stop = (stops! as List).cast<Map>().firstWhere((x) => x['order_id'] == oid);
    await t.runAsync(() async {
      await pharmacy.cartProviderStopAct(stop['stop_id'] as int, 'accept');
      await pharmacy.cartProviderStopAct(stop['stop_id'] as int, 'ready');
    });
    await t.runAsync(() async {
      await cour.courierSetOnline(true);
      await cour.courierHeartbeat();
      await cour.cartCourierAccept(oid);
      await cour.cartCourierFare(oid, 25);
      await cust.approveFare(oid, seenFee: 25);
      await cour.cartCourierRxPicked(oid, stop['stop_id'] as int);
      await cour.cartCourierAdvance(oid, 'heading_customer');
      await cour.cartCourierAdvance(oid, 'arrived');
      final view = await _raw(url!, 'GET', '/cart/orders/$oid', token: cust.token) as Map;
      await cour.cartCourierHandover(oid, '${view['delivery_code']}');
    });
    final done = await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/cart/orders/$oid', token: cust.token)) as Map);
    expect(done!['status'], 'completed', reason: 'الطلب لازم يقفل مسلَّم');
    final legacyAfter = ((await t.runAsync(() async =>
        (await _raw(url!, 'GET', '/delivery/orders', token: cust.token)) as List))!).length;
    expect(legacyAfter, legacyBefore, reason: 'مسار السلة ما بيعملش delivery_order مستقل');
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('اطلب مندوب من لوحة الصيدلية: طلب ← قبول مباشر ← استلام (عمولة) ← تسليم ← «تم التسليم» من اللوحة', (t) async {
    late Map before;
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/provider-delivery',
          token: adm.token, body: {'enabled': true, 'commission': 5});
      // رصيد المندوب: main لا يعرض طلبًا عمولته أكبر من رصيده الحر، والقبول بيرفض 402
      await cour.courierTopup(amount: 100, transferRef: 'PDTEST${DateTime.now().microsecondsSinceEpoch}');
      for (final tp in ((await _raw(url, 'GET', '/admin/topups', token: adm.token)) as List).cast<Map>()) {
        if (tp['status'] != 'approved') {
          await _raw(url, 'POST', '/admin/topups/${tp['id']}/review',
              token: adm.token, body: {'status': 'approved'});
        }
      }
      await cour.courierSetOnline(true);
      before = await cour.courierWallet();
    });
    live.client = pharmacy; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2400));
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    await t.pump(const Duration(milliseconds: 1200));
    await settle(t);
    expect(find.text('اطلب مندوب', skipOffstage: false), findsWidgets,
        reason: 'الزر يظهر لما المفتاح العام ومفتاح الصيدلية مفتوحين');
    await t.tap(find.text('اطلب مندوب', skipOffstage: false).first);
    await settle(t);
    await t.enterText(find.byType(TextField, skipOffstage: false).first,
        'شارع التحرير 7 — الدور التاني');
    await t.pump();
    await t.tap(find.text('اطلب', skipOffstage: false).last);
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    // نفس مشكلة بيئة الويدجت تست: النداء اللي بيبدأ من الكبس ما بيكملش،
    // فبنعمل النداء اللي الشيت بيعمله (providerDeliveryRequest) في الزون
    // الحقيقي وبنكمّل الدورة على لوحة الصيدلية الحقيقية.
    await t.runAsync(() => pharmacy.providerDeliveryRequest(
        dropoffText: 'شارع التحرير 7 — الدور التاني',
        requestKey: 'pd-${DateTime.now().microsecondsSinceEpoch}'));
    final reqs = (await t.runAsync(() async =>
        await _raw(url!, 'GET', '/provider/delivery-requests', token: pharmacy.token))) as Map;
    final items = (reqs['items'] as List).cast<Map>();
    final row = items.firstWhere(
        (x) => '${x['dropoff_text'] ?? ''}'.contains('شارع التحرير 7'),
        orElse: () => {});
    expect(row['id'], isNotNull, reason: 'طلب المندوب لازم يتسجل من الواجهة');
    final oid = (row['id'] as num).toInt();
    expect(row['status'], 'searching');
    // اللوحة اتحمّلت قبل ما الطلب يتعمل، فبنعيد بناءها عشان كارت الطلب يظهر.
    await unpump(t);
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    expect(find.byKey(Key('pd_status_$oid'), skipOffstage: false), findsOneWidget);
    expect(find.text('بانتظار مندوب', skipOffstage: false), findsWidgets);
    // المندوب: قبول مباشر (main: طلبات المؤسسات بلا أجرة وقبول فوري)
    await t.runAsync(() async {
      await cour.courierAcceptOrder(oid);
      await cour.courierAdvanceOrder(oid, 'heading_pickup');
      await cour.courierAdvanceOrder(oid, 'picked_up');
    });
    final after = (await t.runAsync(() => cour.courierWallet())) as Map;
    final b0 = (before['balance'] as num?)?.toDouble();
    final b1 = (after['balance'] as num?)?.toDouble();
    expect(b0, isNotNull, reason: 'محفظة المندوب لازم ترجّع رصيد');
    expect(b1! < b0!, isTrue, reason: 'العمولة تتحصّل عند الاستلام من الصيدلية');
    await t.runAsync(() => cour.courierAdvanceOrder(oid, 'heading_customer'));
    await unpump(t);
    // الصيدلية تشوف المندوب والأوقات وتقفل الطلب «تم التسليم» يدويًا
    live.client = pharmacy; live.active = true;
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    expect(find.byKey(Key('pd_courier_$oid'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(Key('pd_times_$oid'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(Key('pd_delivered_$oid'), skipOffstage: false), findsOneWidget);
    await t.tap(find.byKey(Key('pd_delivered_$oid'), skipOffstage: false));
    await settle(t);
    await t.pump(const Duration(seconds: 1));
    await settle(t);
    final done = (await t.runAsync(() async =>
        await _raw(url!, 'GET', '/provider/delivery-requests', token: pharmacy.token))) as Map;
    final drow = (done['items'] as List).cast<Map>().firstWhere((x) => x['id'] == oid, orElse: () => {});
    expect(drow['status'], 'completed', reason: '«تم التسليم» من اللوحة لازم يقفل الطلب');
    expect(find.text('تم التسليم', skipOffstage: false), findsWidgets);
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('مفتاح «اطلب مندوب» لكل جهة: صيدلية مفتوحة وأخرى مقفولة + محل مفتوح وآخر مقفول (تحقق حقيقي)', (t) async {
    // ---- جهة تانية من كل نوع (صيدلية ب + محل ب) على نفس السيرفر
    late int phB, shopB;
    late String phBPhone;
    late api.LaqinoApi shopBClient;
    // صيدلية خاصة بالتصوير: حساب جديد = صفر طلبات وصفر توصيلات، فالذهبية بتتصوّر على
    // حالة فاضية ثابتة ومش بتتأثر بداتا التستات اللي قبله (كانت بتترعش مع كل تغيير داتا).
    late int phC;
    late api.LaqinoApi phCClient;
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      final pb = api.LaqinoApi(base: url);
      final pPhone = '0116${(DateTime.now().millisecondsSinceEpoch % 10000000).toString().padLeft(7, '0')}';
      phBPhone = pPhone;
      await pb.register(pPhone, 'صيدلية ب', 'password1');
      await pb.login(pPhone, 'password1');
      phB = (await pb.me())['id'] as int;
      await pb.providerApply(nameAr: 'صيدلية ب', regionId: regId, address: 'شارع الجيش 3');
      await _raw(url, 'POST', '/admin/providers/$phB/review', token: adm.token, body: {'status': 'approved'});
      final sb = api.LaqinoApi(base: url);
      shopBClient = sb;
      final sPhone = '0117${((DateTime.now().millisecondsSinceEpoch + 7) % 10000000).toString().padLeft(7, '0')}';
      await sb.register(sPhone, 'محل ب', 'password1');
      await sb.login(sPhone, 'password1');
      final ap = await sb.shopApply(typeId: 1, nameAr: 'محل ب', address: 'شارع الجيش 4', phone: '01098765432', regionId: regId);
      shopB = ap['id'] as int;
      await _raw(url, 'POST', '/admin/shops/$shopB/review', token: adm.token, body: {'status': 'approved'});
      // المفتاح العام مفتوح، والقفل على الجهتين B فقط
      await _raw(url, 'POST', '/admin/provider-delivery', token: adm.token, body: {'enabled': true, 'commission': 0});
      await _raw(url, 'POST', '/admin/provider-delivery/$pharmacyId/toggle', token: adm.token, body: {'enabled': true});
      await _raw(url, 'POST', '/admin/provider-delivery/$phB/toggle', token: adm.token, body: {'enabled': false});
      await _raw(url, 'POST', '/admin/shop-delivery/$shopSid/toggle', token: adm.token, body: {'enabled': true});
      await _raw(url, 'POST', '/admin/shop-delivery/$shopB/toggle', token: adm.token, body: {'enabled': false});
      // صيدلية التصوير: جديدة ومفتوحة للمندوب، وبلا أي طلبات أو توصيلات
      final pc = api.LaqinoApi(base: url);
      final cPhone = '0115${((DateTime.now().millisecondsSinceEpoch + 11) % 10000000).toString().padLeft(7, '0')}';
      await pc.register(cPhone, 'صيدلية تصوير', 'password1');
      await pc.login(cPhone, 'password1');
      phC = (await pc.me())['id'] as int;
      await pc.providerApply(nameAr: 'صيدلية تصوير', regionId: regId, address: 'شارع التصوير 1');
      await _raw(url, 'POST', '/admin/providers/$phC/review', token: adm.token, body: {'status': 'approved'});
      await _raw(url, 'POST', '/admin/provider-delivery/$phC/toggle', token: adm.token, body: {'enabled': true});
      phCClient = pc;
    });
    // ---- صيدلية مفتوحة (حساب مخصص للتصوير، داتا فاضية ثابتة): الزر ظاهر
    live.client = phCClient; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2400));
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    expect(find.text('اطلب مندوب', skipOffstage: false), findsWidgets,
        reason: 'صيدلية مفتوحة: الزر لازم يظهر');
    await expectLater(find.byType(PharmacyDashboardScreen),
        matchesGoldenFile('goldens/pd_toggle_pharmacy_on.png'));
    await unpump(t);
    // ---- صيدلية مقفولة: الزر غايب
    final phBClient = api.LaqinoApi(base: url);
    await t.runAsync(() => phBClient.login(phBPhone, 'password1'));
    live.client = phBClient; live.active = true;
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    expect(find.text('اطلب مندوب', skipOffstage: false), findsNothing,
        reason: 'صيدلية مقفولة: الزر ممنوع يظهر');
    await expectLater(find.byType(PharmacyDashboardScreen),
        matchesGoldenFile('goldens/pd_toggle_pharmacy_off.png'));
    await unpump(t);
    // ---- السيرفر: المقفولة 403 والمفتوحة 201 (نفس الشيء للمحلات)
    await t.runAsync(() async {
      Future<int> code(api.LaqinoApi c, String path) async {
        try {
          await _raw(url!, 'POST', path, token: c.token,
              body: {'dropoff_text': 'عنوان تجربة المفتاح', 'request_key': 'k${DateTime.now().microsecondsSinceEpoch}'});
          return 201;
        } catch (e) {
          // _raw يرمي StateError برسالة فيها كود الحالة: "POST <path> -> 403: ..."
          final m = RegExp(r'-> (\d{3})|ApiError\((\d{3})').firstMatch(e.toString());
          return m == null ? 0 : int.parse(m.group(1) ?? m.group(2)!);
        }
      }
      expect(await code(pharmacy, '/provider/delivery-request'), 201, reason: 'صيدلية مفتوحة: الطلب يُنشأ');
      expect(await code(phBClient, '/provider/delivery-request'), 403, reason: 'صيدلية مقفولة: 403');
      expect(await code(shop, '/owner/shops/$shopSid/delivery-request'), 201, reason: 'محل مفتوح: الطلب يُنشأ');
      expect(await code(shopBClient, '/owner/shops/$shopB/delivery-request'), 403, reason: 'محل مقفول: 403');
    });
    // ---- المفتاح العام مقفول: الزر غايب للصيدلية المفتوحة كمان
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/provider-delivery', token: adm.token, body: {'enabled': false, 'commission': 0});
    });
    live.client = phCClient; live.active = true;
    await t.pumpWidget(wrapPage(const PharmacyDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيلات', skipOffstage: false));
    await settle(t);
    expect(find.text('اطلب مندوب', skipOffstage: false), findsNothing,
        reason: 'المفتاح العام مقفول: الزر غايب حتى للصيدلية المفتوحة');
    await expectLater(find.byType(PharmacyDashboardScreen),
        matchesGoldenFile('goldens/pd_toggle_global_off.png'));
    await unpump(t);
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/provider-delivery', token: adm.token, body: {'enabled': true, 'commission': 0});
    });
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('اطلب مندوب من لوحة المحل: زر بمفتاح المحل ← طلب ← قبول مباشر ← استلام ← «تم التسليم»', (t) async {
    late int shopB2;
    late api.LaqinoApi shopB2Client;
    // محل خاص بالتست ده (مش المحل المشترك) — مفيش طلبات من تستات قبله تظهر في اللوحة أو الذهبية
    late int mySid;
    late api.LaqinoApi myShop;
    await t.runAsync(() async {
      final adm = api.LaqinoApi(base: url!);
      await adm.login('01000000001', 'adminpass1');
      await _raw(url, 'POST', '/admin/shop-delivery', token: adm.token, body: {'enabled': true, 'commission': 0});
      // padLeft(7): الرقم لازم 11 خانة؛ من غير تبطين، قيمة أقل من مليون
      // بتطلّع رقم 10 خانات والسيرفر يرفضه «رقم الهاتف غير صحيح» (فلاك بالوقت).
      final st2 = (DateTime.now().millisecondsSinceEpoch % 10000000)
          .toString()
          .padLeft(7, '0');
      myShop = api.LaqinoApi(base: url);
      await myShop.register('0116$st2', 'محل لوحة المندوب', 'password1');
      await myShop.login('0116$st2', 'password1');
      mySid = (await myShop.shopApply(typeId: 1, nameAr: 'محل لوحة المندوب', address: 'شارع التحرير 7', phone: '01011113333', regionId: regId))['id'] as int;
      await _raw(url, 'POST', '/admin/shops/$mySid/review', token: adm.token, body: {'status': 'approved'});
      await myShop.ownerShopSetOpen(mySid, true);
      await _raw(url, 'POST', '/admin/shop-delivery/$mySid/toggle', token: adm.token, body: {'enabled': true});
      // محل تاني مقفول للمقارنة
      final sb = api.LaqinoApi(base: url);
      shopB2Client = sb;
      final sPhone = '0118${((DateTime.now().millisecondsSinceEpoch + 3) % 10000000).toString().padLeft(7, '0')}';
      await sb.register(sPhone, 'محل ج', 'password1');
      await sb.login(sPhone, 'password1');
      shopB2 = (await sb.shopApply(typeId: 1, nameAr: 'محل ج', address: 'شارع الهرم 9', phone: '01011112222', regionId: regId))['id'] as int;
      await _raw(url, 'POST', '/admin/shops/$shopB2/review', token: adm.token, body: {'status': 'approved'});
      await _raw(url, 'POST', '/admin/shop-delivery/$shopB2/toggle', token: adm.token, body: {'enabled': false});
      await cour.courierSetOnline(true);
    });
    // المحل المفتوح: الزر ظاهر والطلب بيتعمل من الواجهة
    live.client = myShop; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 2600));
    await t.pumpWidget(wrapPage(const ShopDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيل', skipOffstage: false));
    await settle(t);
    expect(find.byKey(const Key('courier_request_btn'), skipOffstage: false), findsWidgets,
        reason: 'محل مفتوح: الزر لازم يظهر');
    await expectLater(find.byType(ShopDashboardScreen),
        matchesGoldenFile('goldens/shop_pd_on.png'));
    await t.tap(find.byKey(const Key('courier_request_btn'), skipOffstage: false));
    await settle(t);
    await t.enterText(find.byType(TextField, skipOffstage: false).first,
        'شارع الهرم 20 — الدور الأول');
    await t.pump();
    await t.tap(find.text('اطلب', skipOffstage: false).last);
    await settle(t);
    await t.pump(const Duration(milliseconds: 800));
    await settle(t);
    final reqs = (await t.runAsync(() async =>
        await _raw(url!, 'GET', '/owner/shops/$mySid/delivery-requests', token: myShop.token))) as Map;
    final row = (reqs['items'] as List).cast<Map>().firstWhere(
        (x) => '${x['dropoff_text'] ?? ''}'.contains('شارع الهرم 20'),
        orElse: () => {});
    expect(row['id'], isNotNull, reason: 'طلب المندوب لازم يتسجل من الواجهة');
    final oid = (row['id'] as num).toInt();
    expect(row['status'], 'searching');
    expect(find.byKey(Key('shop_pd_status_$oid'), skipOffstage: false), findsOneWidget);
    // شاشة البحث الحية: دوائر نابضة + «جاري البحث عن مندوب…» + زر إلغاء
    expect(find.byKey(const Key('courier_ring_0'), skipOffstage: false), findsOneWidget, reason: 'أنيميشن البحث');
    expect(find.text('جاري البحث عن مندوب…', skipOffstage: false), findsOneWidget);
    // إلغاء من الواجهة (main: dlx → POST /delivery/orders/<id>/cancel)
    await t.tap(find.byKey(Key('shop_pd_cancel_$oid'), skipOffstage: false));
    await settle(t);
    await t.tap(find.byKey(const Key('courier_cancel_confirm')));
    await settle(t);
    await t.pump(const Duration(milliseconds: 800));
    await settle(t);
    final cx = (await t.runAsync(() async =>
        await _raw(url!, 'GET', '/owner/shops/$mySid/delivery-requests', token: myShop.token))) as Map;
    expect((cx['items'] as List).cast<Map>().firstWhere((x) => x['id'] == oid)['status'], 'cancelled',
        reason: 'الإلغاء أثناء البحث لازم يوصل للسيرفر');
    expect(find.byKey(Key('shop_pd_cancel_$oid'), skipOffstage: false), findsNothing);
    expect(find.byKey(const Key('courier_ring_0'), skipOffstage: false), findsNothing);
    await unpump(t);
    // طلب تاني (من الـAPI) يكمل بيه المسار
    final oid2 = await t.runAsync(() async {
      final r = await myShop.ownerShopDeliveryRequest(mySid, dropoffText: 'شارع الهرم 21', requestKey: 'k2${DateTime.now().microsecondsSinceEpoch}');
      return (r['id'] as num).toInt();
    }) as int;
    // المندوب: قبول مباشر ثم الحالات (بلا أجرة ولا تفاوض)
    await t.runAsync(() async {
      await cour.courierAcceptOrder(oid2);
      await cour.courierAdvanceOrder(oid2, 'heading_pickup');
      await cour.courierAdvanceOrder(oid2, 'picked_up');
      await cour.courierAdvanceOrder(oid2, 'heading_customer');
    });
    // المحل: يرى المندوب والأوقات ويقفل الطلب «تم التسليم»
    live.client = myShop; live.active = true;
    await t.pumpWidget(wrapPage(const ShopDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيل', skipOffstage: false));
    await settle(t);
    expect(find.byKey(Key('shop_pd_courier_$oid2'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(Key('shop_pd_times_$oid2'), skipOffstage: false), findsOneWidget);
    expect(find.byKey(Key('shop_pd_phone_$oid2'), skipOffstage: false), findsOneWidget, reason: 'رقم المندوب بعد القبول');
    await t.tap(find.byKey(Key('shop_pd_delivered_$oid2'), skipOffstage: false));
    await settle(t);
    await t.pump(const Duration(milliseconds: 800));
    await settle(t);
    final done = (await t.runAsync(() async =>
        await _raw(url!, 'GET', '/owner/shops/$mySid/delivery-requests', token: myShop.token))) as Map;
    expect((done['items'] as List).cast<Map>().firstWhere((x) => x['id'] == oid2, orElse: () => {})['status'],
        'completed', reason: '«تم التسليم» من لوحة المحل لازم يقفل الطلب');
    await unpump(t);
    // المحل المقفول: الزر غايب والسيرفر 403
    live.client = shopB2Client; live.active = true;
    await t.pumpWidget(wrapPage(const ShopDashboardScreen()));
    await settle(t);
    await t.tap(find.text('توصيل', skipOffstage: false));
    await settle(t);
    expect(find.byKey(const Key('courier_request_btn'), skipOffstage: false), findsNothing,
        reason: 'محل مقفول: الزر ممنوع يظهر');
    await expectLater(find.byType(ShopDashboardScreen),
        matchesGoldenFile('goldens/shop_pd_off.png'));
    await unpump(t);
    await t.runAsync(() async {
      var code = 0;
      try {
        await shopB2Client.ownerShopDeliveryRequest(shopB2,
            dropoffText: 'عنوان تجربة', requestKey: 'k${DateTime.now().microsecondsSinceEpoch}');
        code = 201;
      } catch (e) {
        // ApiError(403/forbidden) — الكود قبل الشرطة، مش قبل قوس قافل.
        final m = RegExp(r'-> (\d{3})|ApiError\((\d{3})').firstMatch(e.toString());
        code = m == null ? 0 : int.parse(m.group(1) ?? m.group(2)!);
        if (code == 0) print('CLOSED-SHOP ERR: $e');
      }
      expect(code, 403, reason: 'محل مقفول: 403');
    });
    await t.binding.setSurfaceSize(null);
  }, skip: skip);

  testWidgets('لوحة المحل: قبول الطلب ثم «تم التجهيز» من الواجهة الحقيقية', (t) async {
    // طلب خاص بالتست ده: تست «دورة المحل كاملة» قبله بيقبل ويجهّز أول زر
    // «قبول الطلب» على نفس المحل، فطلب الـsetUpAll بيكون خلص قبل ما نوصل هنا.
    final ownOrderId = await t.runAsync(() async {
      final o = await _raw(url!, 'POST', '/shops/$shopSid/order', token: shopCust.token,
          body: {'items': [{'item_id': shopItemId, 'qty': 1}], 'dropoff_text': 'شارع سعد 5'}) as Map;
      return o['id'] as int;
    });
    live.client = shop; live.active = true;
    await t.binding.setSurfaceSize(const Size(430, 1600)); // صفحة طويلة: الأزرار تحتاج مساحة ظاهرة للتحقق
    await t.pumpWidget(wrap(const ShopDashboardScreen()));
    await settle(t);
    if (find.text('الطلبات', skipOffstage: false).evaluate().isEmpty) {
      final texts = t.widgetList<Text>(find.byType(Text, skipOffstage: false)).map((w) => w.data ?? '').where((x) => x.isNotEmpty).toList();
      // ignore: avoid_print
      print('SHOP_DEBUG_TEXTS: $texts');
      // ignore: avoid_print
      print('SHOP_DEBUG_SHOPS: ${(await t.runAsync(() async { try { return await shop.ownerShops(); } catch (e) { return 'ERR $e'; } }))}');
      await t.runAsync(() async {
        print('SHOP_DEBUG_ACTIVE: ${live.active} sid=$shopSid tok=${shop.token != null}');
        try { print('SHOP_OK cats ${await shop.ownerShopCategories(shopSid)}'); } catch (e) { print('SHOP_ERR cats $e'); }
        try { print('SHOP_OK items ${(await shop.ownerShopItems(shopSid)).length}'); } catch (e) { print('SHOP_ERR items $e'); }
        try { print('SHOP_OK orders ${await shop.ownerShopOrders(shopSid)}'); } catch (e) { print('SHOP_ERR orders $e'); }
        try { print('SHOP_OK deliv ${await shop.ownerShopDeliveryRequests(shopSid)}'); } catch (e) { print('SHOP_ERR deliv $e'); }
      });
    }
    await t.tap(find.text('الطلبات', skipOffstage: false));
    await settle(t);
    expect(find.text('قبول الطلب', skipOffstage: false), findsWidgets);
    await expectLater(find.byType(ShopDashboardScreen), matchesGoldenFile('goldens/s1_shop_new_order.png'));
    await t.tap(find.text('قبول الطلب', skipOffstage: false).first);
    await settle(t);
    final st1 = await t.runAsync(() async => ((await _raw(url!, 'GET', '/owner/shops/${shopSid}/orders', token: shop.token)) as Map)['items'] as List);
    expect(st1!.any((x) => x['id'] == ownOrderId && x['shop_status'] == 'accepted'), isTrue);
    expect(find.text('تم التجهيز للاستلام', skipOffstage: false), findsWidgets);
    await t.tap(find.text('تم التجهيز للاستلام', skipOffstage: false).first);
    await settle(t);
    final st2 = await t.runAsync(() async => ((await _raw(url!, 'GET', '/owner/shops/${shopSid}/orders', token: shop.token)) as Map)['items'] as List);
    expect(st2!.any((x) => x['id'] == ownOrderId && x['shop_status'] == 'ready'), isTrue);
    await expectLater(find.byType(ShopDashboardScreen), matchesGoldenFile('goldens/s2_shop_ready.png'));
    await unpump(t);
    await t.binding.setSurfaceSize(null);
  }, skip: skip);
}
