// الأجرة المقترحة: صورة المندوب واسمه وتقييمه قبل زرارَي موافقة/رفض.
//   flutter test test/fare_courier_card_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/ui.dart' as ui;

class FakeDeliveryApi extends api.LaqinoApi {
  FakeDeliveryApi() : super(base: 'http://127.0.0.1:9');
  bool hasPhoto = true;
  bool profileFails = false;
  @override
  Future<List> deliveryOrders() async => [
        {
          'id': 77,
          'status': 'assigned',
          'pickup_text': 'من هنا',
          'dropoff_text': 'لهنا',
          'fee': 30,
          'fare_status': 'proposed',
          'courier_id': 900,
          'courier_name': 'أحمد',
          'created_at': 1733400000,
        }
      ];
  // مفيش موقع: الخريطة بتستخدم path_provider اللي مش موجود في الاختبار،
  // والكارت اللي بنختبره مش محتاج خريطة.
  @override
  Future<Map> deliveryCourierLocation(int id) async => {};
  @override
  Future<Map> courierPublicProfile(int id) async {
    if (profileFails) throw api.ApiError(500, 'down');
    return {'id': id, 'name': 'أحمد مندوب', 'has_photo': hasPhoto, 'rating_avg': 4.6, 'rating_count': 20, 'completed': 33, 'comments': []};
  }
}

Widget app() => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(textDirection: TextDirection.rtl, child: DeliveryLiveTrackingPage(orderId: 77)),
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

/// الصفحة فيها polling كل 5 ثواني — لازم تتقفل قبل نهاية الاختبار.
Future<void> closePage(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('الأجرة المقترحة: كارت المندوب (صورة + اسم + تقييم) قبل الأزرار', (t) async {
    await loadFont();
    live.client = FakeDeliveryApi();
    live.active = true;
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t);

    expect(find.byKey(const Key('fare_courier_card')), findsOneWidget);
    expect(find.byKey(const Key('fare_courier_photo')), findsOneWidget);
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_name')))).data, 'أحمد مندوب');
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_rating')))).data, '4.6 (20 تقييم)');

    // الكارت فوق زرار الموافقة (قرار على معلومات قبل الضغط)
    final cardY = t.getTopLeft(find.byKey(const Key('fare_courier_card'))).dy;
    final approveY = t.getTopLeft(find.text('موافق على الأجرة')).dy;
    expect(cardY, lessThan(approveY));

    await closePage(t);
  });

  testWidgets('من غير صورة أو بروفايل: الاسم بس ومفيش كراش', (t) async {
    await loadFont();
    live.client = FakeDeliveryApi()..hasPhoto = false;
    live.active = true;
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t);

    expect(find.byKey(const Key('fare_courier_card')), findsOneWidget);
    expect(find.byKey(const Key('fare_courier_photo')), findsNothing);
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_name')))).data, 'أحمد مندوب');
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_rating')))).data, '4.6 (20 تقييم)');

    await closePage(t);
  });

  testWidgets('البروفايل فشل: الاسم من الطلب والتقييم «مش متاح» ومفيش كراش', (t) async {
    await loadFont();
    live.client = FakeDeliveryApi()..profileFails = true;
    live.active = true;
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t);

    expect(find.byKey(const Key('fare_courier_card')), findsOneWidget);
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_name')))).data, 'أحمد');
    expect((t.widget<ui.Text>(find.byKey(const Key('fare_courier_rating')))).data, 'التقييم مش متاح دلوقتي');

    await closePage(t);
  });
}
