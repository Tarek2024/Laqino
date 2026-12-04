// قاومة الأجرة في طلب السلة: العميل بيعدّل أجرة المندوب ويبعتها، والمندوب
// يقبل أو يعتذر. الحالات كلها هنا ضد عميل مزيف (مفيش سيرفر).
//   flutter test test/cart_fare_counter_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';
import 'package:concept_a/screens/live_screens.dart';

class FakeCounterApi extends api.LaqinoApi {
  FakeCounterApi() : super(base: 'http://127.0.0.1:9');
  num? counterAmount;
  int? counterExpiresAt;
  num? lastCounterSent;
  bool? lastRespond;
  int counterCalls = 0;
  int respondCalls = 0;
  String fareStatus = 'proposed';

  Map<String, dynamic> orderMap() => {
        'id': 5,
        'status': 'assigned',
        'fare_status': fareStatus,
        'fee': 30,
        'items_total': 100,
        'grand_total': 130,
        'courier_id': 900,
        'courier': {'name': 'أحمد', 'phone': '01000000000'},
        'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
        'stops': [
          {
            'id': 1,
            'seq': 1,
            'shop_id': 3,
            'shop_name': 'مطعم العمدة',
            'stop_status': 'accepted',
            'items_total': 100,
            'stop_type': 'shop',
          }
        ],
        if (counterAmount != null)
          'counter': {'amount': counterAmount, 'expires_at': counterExpiresAt},
      };

  @override
  Future<api.CartOrder> cartOrder(int id) async =>
      api.CartOrder.fromJson(orderMap());

  @override
  Future<Map> cartFareCounter(int orderId, num amount) async {
    counterCalls++;
    lastCounterSent = amount;
    counterAmount = amount;
    counterExpiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600;
    return {'ok': true};
  }

  @override
  Future<Map> courierPublicProfile(int id) async => {
        'name': 'أحمد',
        'rating_avg': 4.7,
        'rating_count': 12,
        'completed': 40,
      };

  @override
  Future<List> cartCourierMine() async => [orderMap()];

  @override
  Future<List> cartCourierAvailable() async => [];

  @override
  Future<Map> cartCourierCounterRespond(int id, bool accept) async {
    respondCalls++;
    lastRespond = accept;
    return {'ok': true};
  }
}

Widget app(Widget child) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    );

Future<void> flush(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> loadFont() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

void main() {
  setUp(() {
    AppSettings.instance.resetForTest();
  });

  testWidgets('العميل: موافقة أو تعديل الأجرة وتبعتها، وبعدها حالة انتظار',
      (t) async {
    await loadFont();
    final f = FakeCounterApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const LiveTrackingPage(orderId: 5)));
    await flush(t);

    // الخيارين ظاهرين: قبول، أو تعديل الأجرة وإرسالها.
    expect(find.text('قبول'), findsOneWidget);
    expect(find.byKey(const Key('cart_fare_edit')), findsOneWidget);

    await t.tap(find.byKey(const Key('cart_fare_edit')));
    await t.pump();
    // الحقل جاي مليان بالأجرة الأصلية (30) عشان يعدّلها.
    expect(find.byKey(const Key('cart_fare_counter_field')), findsOneWidget);
    expect(find.text('30'), findsWidgets);

    await t.enterText(
        find.byKey(const Key('cart_fare_counter_field')), '25');
    await t.tap(find.byKey(const Key('cart_fare_counter_send')));
    await flush(t);

    expect(f.counterCalls, 1);
    expect(f.lastCounterSent, 25);
    // حالة الانتظار: المبلغ اللي بعته + الوقت الباقي للمندوب.
    expect(find.byKey(const Key('cart_counter_waiting')), findsOneWidget);
    expect(find.textContaining('بعتت للمندوب أجرة 25 ج'), findsOneWidget);
    expect(find.textContaining('دقيقة'), findsWidgets);
    // مفيش زرار قبول وهو مستني رد المندوب.
    expect(find.text('قبول'), findsNothing);
  });

  testWidgets('المندوب: شايف القاومة ومهلتها ويقبلها', (t) async {
    await loadFont();
    final f = FakeCounterApi()
      ..counterAmount = 25
      ..counterExpiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 540;
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const Scaffold(body: CourierCartPanel(mine: true))));
    await flush(t);

    expect(find.text('العميل قاوم على الأجرة: 25 ج'), findsOneWidget);
    expect(find.byKey(const Key('cart_counter_left')), findsOneWidget);
    expect(find.textContaining('دقيقة'), findsWidgets);

    await t.tap(find.text('اقبل'));
    await flush(t);
    expect(f.respondCalls, 1);
    expect(f.lastRespond, true);
  });

  testWidgets('المندوب: يعتذر عن القاومة', (t) async {
    await loadFont();
    final f = FakeCounterApi()
      ..counterAmount = 25
      ..counterExpiresAt = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 540;
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const Scaffold(body: CourierCartPanel(mine: true))));
    await flush(t);
    await t.tap(find.text('اعتذر'));
    await flush(t);
    expect(f.lastRespond, false);
  });

  testWidgets('بالإنجليزي: نصوص القاومة مترجمة', (t) async {
    await loadFont();
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final f = FakeCounterApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app(const LiveTrackingPage(orderId: 5)));
    await flush(t);
    expect(find.text('Edit the fare and send it to the courier'), findsOneWidget);

    await t.tap(find.byKey(const Key('cart_fare_edit')));
    await t.pump();
    expect(find.text('Send to the courier'), findsOneWidget);
    expect(find.text('The fare you want (EGP)'), findsOneWidget);
  });
}
