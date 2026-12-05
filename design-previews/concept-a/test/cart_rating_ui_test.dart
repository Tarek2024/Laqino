// تقييم طلب السلة (قرار المالك 6:18م): طلب السلة زي الطلب العادي —
// زرار تقييم بعد التسليم، مرة واحدة، ويختفي بعد التقييم.
//   flutter test test/cart_rating_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';

class FakeCartApi extends api.LaqinoApi {
  FakeCartApi() : super(base: 'http://127.0.0.1:9');
  bool rated = false;
  String status = 'completed';
  int? lastStars;
  String? lastComment;
  int rateCalls = 0;

  Map<String, dynamic> _order() => {
        'id': 5,
        'status': status,
        'fare_status': 'approved',
        'fee': 25,
        'items_total': 100,
        'grand_total': 125,
        'rated': rated,
        'courier_id': 900,
        'courier': {'name': 'أحمد', 'phone': '01000000000'},
        'created_at': DateTime.now().millisecondsSinceEpoch ~/ 1000,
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

  @override
  Future<api.CartOrder> cartOrder(int id) async =>
      api.CartOrder.fromJson(_order());

  @override
  Future<void> rateCartOrder(int orderId, int stars, {String comment = ''}) async {
    rateCalls++;
    lastStars = stars;
    lastComment = comment;
    rated = true;
  }
}

Widget app() => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(
          textDirection: TextDirection.rtl,
          child: LiveTrackingPage(orderId: 5)),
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

/// الصفحة فيها polling كل 5 ثواني وأنيميشن متكرر — تتقفل قبل نهاية الاختبار
/// (بـ MaterialApp بدل SizedBox عشان تفكيك الشجرة يلاقي MediaQuery).
Future<void> closePage(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const SizedBox()));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('طلب سلة مكتمل وغير مقيَّم: زرار التقييم ظاهر والتقييم يوصل للسيرفر',
      (t) async {
    await loadFont();
    final fake = FakeCartApi();
    live.client = fake;
    live.active = true;
    await t.pumpWidget(app());
    await flush(t);
    expect(find.text('قيّم المندوب'), findsWidgets, reason: 'الزرار يظهر بعد التسليم');
    await t.ensureVisible(find.byKey(const Key('cart_rate_3')));
    await t.pump();
    await t.tap(find.byKey(const Key('cart_rate_3')));
    await t.pump();
    await t.enterText(find.byKey(const Key('cart_rate_comment')), 'سريع');
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('cart_rate_submit')));
    await t.pump();
    await t.tap(find.byKey(const Key('cart_rate_submit')));
    await flush(t);
    expect(fake.rateCalls, 1, reason: 'التقييم يتبعت مرة واحدة');
    expect(fake.lastStars, 3, reason: 'النجوم اللي اتاختارت');
    expect(fake.lastComment, 'سريع');
    await closePage(t);
  });

  testWidgets('طلب سلة مقيَّم قبل كده: مفيش زرار تقييم', (t) async {
    await loadFont();
    final fake = FakeCartApi()..rated = true;
    live.client = fake;
    live.active = true;
    await t.pumpWidget(app());
    await flush(t);
    expect(find.byKey(const Key('cart_rate_submit')), findsNothing);
    expect(find.byKey(const Key('cart_rate_3')), findsNothing);
    await closePage(t);
  });

  testWidgets('طلب لسه ما اتسلّمش: مفيش تقييم', (t) async {
    await loadFont();
    final fake = FakeCartApi()..status = 'heading_customer';
    live.client = fake;
    live.active = true;
    await t.pumpWidget(app());
    await flush(t);
    expect(find.byKey(const Key('cart_rate_submit')), findsNothing);
    await closePage(t);
  });
}
