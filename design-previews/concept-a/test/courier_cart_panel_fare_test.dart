// زرار «اقترح» في طلبي من السلة لازم يبعت الأجرة للسيرفر، والقايمة الفاضية
// ماتوقفش التحديث الدوري.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  List<Map> mine = [];
  int mineCalls = 0;
  double? fareSent;
  final picked = <String>[];
  @override
  Future<Map> cartCourierPicked(int id, int stopId) async { picked.add('shop:$stopId'); return {}; }
  @override
  Future<Map> cartCourierRxPicked(int id, int stopId) async { picked.add('rx:$stopId'); return {}; }
  @override
  Future<Map> cartCourierProductPicked(int id, int stopId) async { picked.add('product:$stopId'); return {}; }
  Map order() => {
        'id': 5, 'status': 'assigned', 'fare_status': 'draft', 'fee': 30,
        'items_total': 100,
        'stops': [
          {'id': 1, 'seq': 1, 'shop_id': 3, 'shop_name': 'مطعم العمدة', 'stop_status': 'accepted'}
        ],
      };
  @override
  Future<List> cartCourierMine() async { mineCalls++; return mine; }
  @override
  Future<List> cartCourierAvailable() async => [];
  @override
  Future<Map> cartCourierFare(int id, double fee) async {
    fareSent = fee;
    mine = [order()..['fare_status'] = 'proposed'];
    return {'fare_status': 'proposed'};
  }
}

Future<FakeApi> setup(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakeApi();
  live.client = f;
  live.active = true;
  t.view.physicalSize = const Size(430, 2000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

Widget host() => MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(
        textDirection: TextDirection.rtl,
        child: const Scaffold(body: SingleChildScrollView(child: CourierCartPanel(mine: true)))));

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  testWidgets('اقترح يبعت الأجرة ويتحول لـ «عدّل»', (t) async {
    final f = await setup(t);
    f.mine = [f.order()];
    await t.pumpWidget(host());
    await settle(t);
    await t.enterText(find.byKey(const Key('cart_fare_5')), '40');
    await t.tap(find.text('اقترح'));
    await settle(t);
    expect(f.fareSent, 40);
    expect(find.text('عدّل'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('قايمة فاضية مرة ماتوقفش التحديث: الطلب اللي بعدها يظهر', (t) async {
    final f = await setup(t);
    f.mine = [];
    await t.pumpWidget(host());
    await settle(t);
    final before = f.mineCalls;
    f.mine = [f.order()];
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(seconds: 3));
    }
    expect(f.mineCalls, greaterThan(before), reason: 'المؤقت وقف');
    expect(find.text('اقترح'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('إشارة «تحديث البيانات» بترجّع قايمة السلة فورًا', (t) async {
    final f = await setup(t);
    f.mine = [];
    await t.pumpWidget(host());
    await settle(t);
    expect(find.text('اقترح'), findsNothing);
    f.mine = [f.order()];
    cartPanelRefresh.value++;
    await settle(t);
    expect(find.text('اقترح'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('استلام محطة الصيدلية بينده endpoint الصيدلية مش المحل (نفس الـid)', (t) async {
    final f = await setup(t);
    f.mine = [
      {
        'id': 5, 'status': 'assigned', 'fare_status': 'approved', 'fee': 30, 'items_total': 100,
        'stops': [
          {'id': 1, 'seq': 1, 'stop_type': 'shop', 'shop_name': 'مطعم العمدة', 'stop_status': 'ready'},
          {'id': 1, 'seq': 2, 'stop_type': 'pharmacy', 'shop_name': 'صيدلية الشفاء', 'stop_status': 'ready'},
          {'id': 1, 'seq': 3, 'stop_type': 'pharmacy_product', 'shop_name': 'صيدلية النور', 'stop_status': 'ready'},
        ],
      }
    ];
    await t.pumpWidget(host());
    await settle(t);
    await t.tap(find.textContaining('استلمت من صيدلية الشفاء'));
    await settle(t);
    expect(f.picked, ['rx:1']);
    await t.tap(find.textContaining('استلمت من صيدلية النور'));
    await settle(t);
    await t.tap(find.textContaining('استلمت من مطعم العمدة'));
    await settle(t);
    expect(f.picked, ['rx:1', 'product:1', 'shop:1']);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('التطبيق في الخلفية: اللوحة مابتـpollش، ولما يرجع بتكمل', (t) async {
    final f = await setup(t);
    f.mine = [f.order()];
    await t.pumpWidget(host());
    await settle(t);
    for (final st in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      t.binding.handleAppLifecycleStateChanged(st);
    }
    await t.pump();
    final n = f.mineCalls;
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(seconds: 10));
    }
    expect(f.mineCalls, n, reason: 'بتـpoll وهي في الخلفية');
    for (final st in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      t.binding.handleAppLifecycleStateChanged(st);
    }
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump(const Duration(seconds: 5));
    }
    expect(f.mineCalls, greaterThan(n), reason: 'ما كملتش بعد الرجوع');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
