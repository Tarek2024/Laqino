// دورة طلب السلة عند المندوب — الإصلاحات اللي طلبها المراجع:
//   1) الانتقال لتاب «طلبي الحالي» بعد القبول يحصل بس لما القبول ينجح.
//   2) قراءة الأجرة: أرقام عربي، فاصلة عشرية/آلاف، ورفض NaN/Infinity والفواصل الملخبطة.
//   3) زر الرفض: تأكيد → endpoint الرفض → الطلب يفضل متاح لباقي المناديب.
//   flutter test test/cart_cycle_fixes_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  List<Map> available = [];
  List<Map> mine = [];
  bool acceptFails = false;
  final accepted = <int>[];
  final rejected = <int>[];
  double? fareSent;

  Map order({int id = 5}) => {
        'id': id,
        'status': 'searching',
        'items_total': 100,
        'reference_fee': 25,
        'stops': [
          {'id': 1, 'seq': 1, 'shop_id': 3, 'shop_name': 'مطعم الأمل', 'stop_status': 'new'}
        ],
      };

  @override
  Future<List> cartCourierAvailable() async => available;
  @override
  Future<List> cartCourierMine() async => mine;
  @override
  Future<Map> cartCourierAccept(int id) async {
    if (acceptFails) throw Exception('409 الطلب اتاخد من مندوب تاني');
    accepted.add(id);
    available = [];
    mine = [
      {
        'id': id, 'status': 'assigned', 'fare_status': 'draft', 'fee': 25,
        'items_total': 100,
        'stops': [
          {'id': 1, 'seq': 1, 'shop_id': 3, 'shop_name': 'مطعم الأمل', 'stop_status': 'accepted'}
        ],
      }
    ];
    return {'ok': true};
  }

  @override
  Future<Map> cartCourierReject(int id) async {
    rejected.add(id);
    available = available.where((o) => (o['id'] as num).toInt() != id).toList();
    return {'ok': true};
  }

  @override
  Future<Map> cartCourierFare(int id, double fee) async {
    fareSent = fee;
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
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

Widget host({required bool mine, ValueChanged<int>? onAccepted}) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: SingleChildScrollView(
            child: CourierCartPanel(
                mine: mine, onAccepted: onAccepted),
          ),
        ),
      ),
    );

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
}

void main() {
  group('parseFareText', () {
    test('أرقام عربي وفارسي', () {
      expect(parseFareText('٤٠'), 40);
      expect(parseFareText('۴۰'), 40);
      expect(parseFareText('١٢٣٤'), 1234);
      expect(parseFareText(' ٤٠ '), 40);
    });
    test('فواصل عشرية عربي وإنجليزي', () {
      expect(parseFareText('40٫5'), 40.5);
      expect(parseFareText('40,5'), 40.5);
      expect(parseFareText('40.5'), 40.5);
    });
    test('فاصل الآلاف', () {
      expect(parseFareText('1,500'), 1500);
      expect(parseFareText('١٬٥٠٠'), 1500);
    });
    test('سالب بيتقرا والسالب بيترفض في التحقق', () {
      expect(parseFareText('-5'), -5);
    });
    test('فاضي أو ملخبط أو NaN/Infinity = null', () {
      expect(parseFareText(''), isNull);
      expect(parseFareText('   '), isNull);
      expect(parseFareText('أربعين'), isNull);
      expect(parseFareText('NaN'), isNull);
      expect(parseFareText('Infinity'), isNull);
      expect(parseFareText('-Infinity'), isNull);
      expect(parseFareText('1,5,0'), isNull);
      expect(parseFareText('1.500.000'), isNull);
      expect(parseFareText('1,500.5'), isNull);
    });
  });

  testWidgets('قبول ناجح: بينده onAccepted والطلب بيدخل «طلبي من السلة»', (t) async {
    final f = await setup(t);
    f.available = [f.order()];
    int? jumped;
    await t.pumpWidget(host(mine: false, onAccepted: (id) => jumped = id));
    await settle(t);
    await t.tap(find.text('قبول الطلب واقتراح أجرة'));
    await settle(t);
    expect(f.accepted, [5]);
    expect(jumped, 5, reason: 'القبول الناجح لازم ينقل المندوب لتاب «طلبي الحالي»');
    await end(t);
  });

  testWidgets('قبول فاشل (الطلب اتاخد / الرصيد): مفيش انتقال', (t) async {
    final f = await setup(t);
    f.available = [f.order()];
    f.acceptFails = true;
    int? jumped;
    await t.pumpWidget(host(mine: false, onAccepted: (id) => jumped = id));
    await settle(t);
    await t.tap(find.text('قبول الطلب واقتراح أجرة'));
    await settle(t);
    expect(f.accepted, isEmpty);
    expect(jumped, isNull, reason: 'قبول فاشل ماينقلش المندوب على تاب فاضي');
    // والطلب لسه معروض في «متاح» عشان يجرّب تاني.
    expect(find.text('قبول الطلب واقتراح أجرة'), findsOneWidget);
    await end(t);
  });

  testWidgets('زر الرفض: تأكيد ثم تسجيل rejected والطلب يختفي من القايمة', (t) async {
    final f = await setup(t);
    f.available = [f.order(), f.order(id: 6)];
    await t.pumpWidget(host(mine: false));
    await settle(t);
    await t.tap(find.byKey(const Key('cart_reject_5')));
    await settle(t, 2);
    expect(find.text('رفض طلب السلة'), findsOneWidget);
    // «رجوع» ما بيسجّلش رفض.
    await t.tap(find.text('رجوع'));
    await settle(t, 2);
    expect(f.rejected, isEmpty);
    // التأكيد بيسجّله.
    await t.tap(find.byKey(const Key('cart_reject_5')));
    await settle(t, 2);
    await t.tap(find.byKey(const Key('cart_reject_ok_5')));
    await settle(t);
    expect(f.rejected, [5]);
    expect(find.byKey(const Key('cart_reject_5')), findsNothing);
    expect(find.byKey(const Key('cart_reject_6')), findsOneWidget);
    await end(t);
  });
}
