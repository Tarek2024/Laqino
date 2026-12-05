// لوحة المندوب: فشل نداء واحد (المحفظة) مايفضّيش قائمة الطلبات، والـpolling
// بيحدّث لوحده من غير pull، وبيقف في الخلفية.
//   flutter test test/courier_refresh_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

/// عميل مزيف: كل النداءات ناجحة إلا اللي بنفشّله بنفسنا.
class FakeCourierApi extends api.LaqinoApi {
  FakeCourierApi() : super(base: 'http://127.0.0.1:9');
  bool failWallet = true;
  int ordersCalls = 0;
  String status = 'assigned';
  final order = <String, dynamic>{
    'id': 501,
    'status': 'assigned',
    'pickup_text': 'صيدلية النور',
    'dropoff_text': 'شارع الهرم',
    'customer_name': 'عميل',
    'fee': 25,
    'fare_status': 'approved',
    'delivery_code': '123456',
    'created_at': 1733400000,
  };
  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true, 'region_id': 3, 'user_id': 900};
  @override
  Future<List> courierOrders() async {
    ordersCalls++;
    return [ {...order, 'status': status} ];
  }
  @override
  Future<List> courierAvailable() async => [];
  @override
  Future<Map> courierWallet() async {
    if (failWallet) throw api.ApiError(500, 'wallet down');
    return {'balance': 120};
  }
  @override
  Future<Map> courierStats() async => {'rating_avg': 4.7, 'rating_count': 12};
  @override
  Future<List> courierRatings() async => [];
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};
  @override
  Future<Map> courierSetOnline(bool online) async => {'ok': true};
}

Widget app() => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(textDirection: TextDirection.rtl, child: CourierDashboardScreen()),
    );

/// يخلّي النداءات الحقيقية (async) تخلص جوه زمن الاختبار.
Future<void> flush(WidgetTester t, [int rounds = 10]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// خط القاهرة الحقيقي: من غيره النص في الاختبار بيتقاس بخط الاختبار الواسع
/// فبيطلع overflow مش موجود على الجهاز.
Future<void> loadFont() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

void main() {
  testWidgets('المحفظة فشلت: الطلبات ظاهرة ومفيش تحديث اتلغى', (t) async {
    await loadFont();
    final f = FakeCourierApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t, 14);

    // الفشل مش مخفي: مكتوب للمندوب إن جزء من البيانات مش واصل.
    expect(find.textContaining('مش واصل دلوقتي'), findsOneWidget);
    expect(find.textContaining('المحفظة'), findsWidgets);
    // والطلب النشط لسه موجود في «طلبي الحالي» رغم فشل المحفظة.
    await t.tap(find.text('طلبي الحالي'));
    await flush(t, 4);
    expect(find.textContaining('صيدلية النور'), findsOneWidget);
  });

  testWidgets('polling: بيحدّث لوحده وبعدين يقف لما التطبيق يروح الخلفية', (t) async {
    await loadFont();
    final f = FakeCourierApi()..failWallet = false;
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t, 14);
    final afterLoad = f.ordersCalls;
    expect(afterLoad, greaterThan(0));

    // عنده طلب نشط → إيقاع 15 ثانية: من غير أي لمس، الطلبات بتتقرأ تاني.
    await t.pump(const Duration(seconds: 16));
    await flush(t, 8);
    expect(f.ordersCalls, greaterThan(afterLoad));

    // التطبيق في الخلفية: الـpolling يقف.
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    final inBackground = f.ordersCalls;
    await t.pump(const Duration(seconds: 90));
    await flush(t, 6);
    expect(f.ordersCalls, inBackground);
  });
}
