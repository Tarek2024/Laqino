// صفحة تتبع الطلب: الشاشتين الشغالين على السيرفر (مش شاشة ديمو) —
// LiveTrackingPage لطلبات السلة على GET /api/cart/orders/<id> و
// DeliveryLiveTrackingPage لطلبات الدليفري على GET /api/delivery/orders.
// الحالات المطلوبة: قيد البحث، مندوب اتحدد باسمه ورقمه، اتسلّم، اتلغي،
// وفشل شبكة (مع رسالة واضحة وزرار تحديث بيشتغل) — وممنوع صفحة فاضية.
//   flutter test test/tracking_states_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/live_screens.dart';

/// سيرفر وهمي بنفس شكل ردود السيرفر الحقيقي (نفس المفاتيح اللي
/// CartOrder.fromJson و _refresh بيقروا منها).
class FakeTrackingApi extends api.LaqinoApi {
  FakeTrackingApi() : super(base: 'http://127.0.0.1:9');

  String cartStatus = 'searching';
  String deliveryStatus = 'searching';
  bool hasCourier = false;
  bool failCart = false;
  bool failDelivery = false;
  bool deliveryVisible = true;
  bool rated = false;
  int cartCalls = 0;
  int deliveryCalls = 0;

  static int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Map<String, dynamic> cartJson() => {
        'id': 5,
        'status': cartStatus,
        'fare_status': 'approved',
        'fee': 25,
        'items_total': 100,
        'grand_total': 125,
        'rated': rated,
        'delivery_code': '483920',
        'dropoff_text': 'شارع الهرم 15',
        'courier_id': hasCourier ? 900 : null,
        'courier': hasCourier
            ? {'name': 'أحمد المندوب', 'phone': '01000000001'}
            : null,
        'created_at': _now,
        'stops': [
          {
            'id': 1,
            'seq': 1,
            'shop_id': 3,
            'shop_name': 'مطعم العمدة',
            'stop_status': 'done',
            'items_total': 100,
            'stop_type': 'shop',
          }
        ],
      };

  Map<String, dynamic> deliveryJson() => {
        'id': 77,
        'status': deliveryStatus,
        'pickup_text': 'من المحل',
        'dropoff_text': 'إلى البيت',
        'courier_id': hasCourier ? 900 : null,
        'courier_name': hasCourier ? 'أحمد المندوب' : null,
        'courier_phone': hasCourier ? '01000000001' : null,
        'fee': 30,
        'fare_status': 'approved',
        'rated': rated,
        'created_at': _now,
      };

  @override
  Future<api.CartOrder> cartOrder(int id) async {
    cartCalls++;
    if (failCart) throw api.ApiError(503, 'تعذّر الاتصال بالسيرفر');
    return api.CartOrder.fromJson(cartJson());
  }

  @override
  Future<List> deliveryOrders() async {
    deliveryCalls++;
    if (failDelivery) throw api.ApiError(503, 'اتأكد من الاتصال');
    return deliveryVisible ? [deliveryJson()] : <Map>[];
  }

  @override
  Future<Map> deliveryCourierLocation(int id) async =>
      throw api.ApiError(404, 'مفيش موقع');
}

Future<void> loadFont() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> flush(WidgetTester t, [int rounds = 8]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// شاشة عريضة وطويلة عشان كارت المندوب والزرارين يبقوا مبنيين في الـListView
/// (الـListView بيبني اللي ظاهر بس).
void bigView(WidgetTester t) {
  t.view.physicalSize = const Size(430, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Future<void> openCart(WidgetTester t) async {
  bigView(t);
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(
          textDirection: TextDirection.rtl,
          child: LiveTrackingPage(orderId: 5))));
  await flush(t);
}

Future<void> openDelivery(WidgetTester t) async {
  bigView(t);
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(
          textDirection: TextDirection.rtl,
          child: DeliveryLiveTrackingPage(orderId: 77))));
  await flush(t);
}

/// الصفحتين فيهم polling كل 5 ثواني وأنيميشن متكرر — لازم يتقفلوا قبل نهاية
/// الاختبار عشان ميفضلش تايمر معلّق.
Future<void> closePage(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'), home: const SizedBox()));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  late FakeTrackingApi fake;

  setUpAll(loadFont);

  setUp(() {
    fake = FakeTrackingApi();
    live.client = fake;
    live.active = true;
  });

  tearDown(() => live.active = false);

  // ---------------- طلب السلة (LiveTrackingPage) ----------------

  testWidgets('طلب سلة قيد البحث: «بندوّر على مندوب» ومفيش كارت مندوب',
      (t) async {
    fake.cartStatus = 'searching';
    await openCart(t);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    expect(find.byKey(const Key('cart_courier_card')), findsNothing);
    expect(find.byKey(const Key('tracking_empty_state')), findsNothing);
    expect(fake.cartCalls, greaterThan(0));
    await closePage(t);
  });

  testWidgets('طلب سلة مع مندوب: اسمه ورقمه وزرار اتصال وواتساب شغالين',
      (t) async {
    fake.cartStatus = 'heading_customer';
    fake.hasCourier = true;
    await openCart(t);
    expect(find.byKey(const Key('cart_courier_card')), findsOneWidget);
    expect(find.byKey(const Key('cart_courier_name')), findsOneWidget);
    expect(find.text('أحمد المندوب'), findsOneWidget);
    expect(find.text('01000000001'), findsOneWidget);
    expect(find.byKey(const Key('cart_courier_call')), findsOneWidget);
    expect(find.byKey(const Key('cart_courier_whatsapp')), findsOneWidget);
    // الزرار بيعمل حاجة حقيقية (مش سنيكبار ديمو): في التست مفيش تطبيق
    // اتصال، فبيقولها بصراحة بدل ما يبقى بلا تأثير.
    await t.tap(find.byKey(const Key('cart_courier_call')));
    await flush(t);
    expect(find.textContaining('مش قادر أفتح التطبيق على الجهاز ده'), findsOneWidget);
    await closePage(t);
  });

  testWidgets('طلب سلة اتسلّم: «تم التوصيل» وزرار التقييم، ومفيش زرار إلغاء',
      (t) async {
    fake.cartStatus = 'completed';
    fake.hasCourier = true;
    await openCart(t);
    expect(find.text('تم التوصيل'), findsWidgets);
    expect(find.byKey(const Key('cart_rate_submit')), findsOneWidget);
    expect(find.text('إلغاء الطلب'), findsNothing);
    await closePage(t);
  });

  testWidgets('طلب سلة اتلغي: «اتلغى» ومفيش كود استلام ولا زرار إلغاء',
      (t) async {
    fake.cartStatus = 'cancelled';
    await openCart(t);
    expect(find.text('اتلغى'), findsWidgets);
    expect(find.text('كود الاستلام'), findsNothing);
    expect(find.text('إلغاء الطلب'), findsNothing);
    await closePage(t);
  });

  testWidgets('فشل شبكة في طلب السلة: رسالة واضحة وزرار تحديث بيرجّع الطلب',
      (t) async {
    fake.failCart = true;
    await openCart(t);
    expect(find.byKey(const Key('tracking_empty_state')), findsOneWidget);
    expect(find.text('تعذّر الاتصال بالسيرفر'), findsOneWidget);
    expect(find.byKey(const Key('tracking_refresh')), findsOneWidget);
    // مفيش صفحة فاضية: مفيش لودر لوحده من غير كلام.
    expect(find.text('تم تأكيد الطلب'), findsNothing);

    // الشبكة رجعت → زرار تحديث بيجيب الطلب فعلاً.
    fake.failCart = false;
    fake.cartStatus = 'assigned';
    fake.hasCourier = true;
    await t.tap(find.byKey(const Key('tracking_refresh')));
    await flush(t);
    expect(find.byKey(const Key('tracking_empty_state')), findsNothing);
    expect(find.byKey(const Key('cart_courier_name')), findsOneWidget);
    await closePage(t);
  });

  // ---------------- طلب الدليفري (DeliveryLiveTrackingPage) ----------------

  testWidgets('طلب دليفري قيد البحث: شاشة البحث مش صفحة فاضية', (t) async {
    fake.deliveryStatus = 'searching';
    await openDelivery(t);
    expect(find.byKey(const Key('delivery_status')), findsOneWidget);
    expect(find.text('بندوّر على مندوب'), findsWidgets);
    expect(find.byKey(const Key('tracking_empty_state')), findsNothing);
    await closePage(t);
  });

  testWidgets('طلب دليفري مع مندوب: اسمه ورقمه ظاهرين', (t) async {
    fake.deliveryStatus = 'heading_customer';
    fake.hasCourier = true;
    await openDelivery(t);
    expect(find.textContaining('أحمد المندوب'), findsWidgets);
    expect(find.byKey(const Key('courier_phone_link')), findsOneWidget);
    await closePage(t);
  });

  testWidgets('طلب دليفري اتسلّم: «تم التوصيل»', (t) async {
    fake.deliveryStatus = 'completed';
    fake.hasCourier = true;
    await openDelivery(t);
    expect(find.text('تم التوصيل'), findsWidgets);
    await closePage(t);
  });

  testWidgets('طلب دليفري اتلغي: «اتلغى»', (t) async {
    fake.deliveryStatus = 'cancelled';
    await openDelivery(t);
    expect(find.text('اتلغى'), findsWidgets);
    await closePage(t);
  });

  testWidgets('فشل شبكة في الدليفري: رسالة وزرار تحديث بيرجّع الطلب',
      (t) async {
    fake.failDelivery = true;
    await openDelivery(t);
    expect(find.text('اتأكد من الاتصال'), findsOneWidget);
    expect(find.byKey(const Key('tracking_refresh')), findsOneWidget);

    fake.failDelivery = false;
    fake.deliveryStatus = 'heading_customer';
    fake.hasCourier = true;
    await t.tap(find.byKey(const Key('tracking_refresh')));
    await flush(t);
    expect(find.text('اتأكد من الاتصال'), findsNothing);
    expect(find.textContaining('أحمد المندوب'), findsWidgets);
    await closePage(t);
  });

  testWidgets('الإشعار بيفتح الطلب قبل ما يظهر على السيرفر: انتظار واضح '
      'وزرار تحديث، مش «مش موجود»', (t) async {
    fake.deliveryVisible = false;
    await openDelivery(t);
    expect(find.text('بيتم تحميل تفاصيل الطلب...'), findsOneWidget);
    expect(find.byKey(const Key('tracking_refresh')), findsOneWidget);
    expect(find.text('الطلب مش ظاهر في حسابك'), findsNothing);

    // لسه مش ظاهر بعد محاولتين كمان: بنفضل ننتظر مش بنقول «مش موجود».
    await t.tap(find.byKey(const Key('tracking_refresh')));
    await flush(t);
    expect(find.text('الطلب مش ظاهر في حسابك'), findsNothing);

    // ظهر على السيرفر → زرار تحديث بيعرضه فورًا.
    fake.deliveryVisible = true;
    fake.deliveryStatus = 'searching';
    await t.tap(find.byKey(const Key('tracking_refresh')));
    await flush(t);
    expect(find.byKey(const Key('delivery_status')), findsOneWidget);
    await closePage(t);
  });
}
