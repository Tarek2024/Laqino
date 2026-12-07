// D-06 + شرط المالك (7 ديسمبر 2026): خانة كود التسليم في لوحة المندوب لازم تقبل
// أرقام عربية-هندية (٦٩٩٥٢٢) وإنجليزية (699522) وتوحّدهم قبل ما تتبعت للسيرفر.
// قبل الإصلاح الفورماتر كان FilteringTextInputFormatter.digitsOnly اللي بيرمي
// الأرقام العربية كلها — فالمستخدم بيكتب وما بيدخلش حاجة.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/ui.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  String? codeSent;
  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true};
  @override
  Future<Map> courierHeartbeat() async => {'ok': true};
  @override
  Future<List> courierAvailable() async => const [];
  @override
  Future<List> courierOrders() async => [
        {
          'id': 77,
          'status': 'awaiting_confirmation',
          'fare_status': 'approved',
          'fee': 25,
          'region_name': 'الجيزة',
          'origin_type': 'delivery'
        }
      ];
  @override
  Future<Map> courierWallet() async => {'balance': 0};
  @override
  Future<Map> courierStats() async => const {};
  @override
  Future<List> courierRatings() async => const [];
  @override
  Future<List> cartCourierMine() async => const [];
  @override
  Future<List> cartCourierAvailable() async => const [];
  @override
  Future<Map> courierHandover(int id, String code) async {
    codeSent = code;
    return {'ok': true};
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> settle(WidgetTester t, int n) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  test('normalizeDigits: عربي-هندي وفارسي → ASCII', () {
    expect(normalizeDigits('٦٩٩٥٢٢'), '699522');
    expect(normalizeDigits('۶۹۹۵۲۲'), '699522');
    expect(normalizeDigits('699522'), '699522');
    expect(normalizeDigits('٦٩٩-٥٢٢'), '699-522');
    expect(normalizeDigits('abc٦٩'), 'abc69');
  });

  testWidgets('D-06: خانة كود التسليم في اللوحة تقبل ٦٩٩٥٢٢ وتوحّدها', (t) async {
    await boot(t);
    final f = FakeApi();
    live.client = f;
    live.active = true;
    live.canCourier = true;
    await t.pumpWidget(host(const CourierDashboardScreen()));
    await settle(t, 12);
    final tab = find.textContaining('طلبي الحالي');
    expect(tab, findsWidgets);
    await t.tap(tab.first);
    await settle(t, 12);
    final field = find.byKey(const Key('courier_code_77'));
    expect(field, findsOneWidget,
        reason: 'خانة الكود مش ظاهرة في حالة بانتظار التأكيد');
    await t.tap(field);
    await t.pump(const Duration(milliseconds: 50));
    final ed = t.widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)));
    expect(ed.focusNode.hasFocus, isTrue, reason: 'الخانة مش واخدة تركيز');
    await t.enterText(field, '٦٩٩٥٢٢');
    await t.pump(const Duration(milliseconds: 50));
    expect(ed.controller.text, '699522', reason: 'الأرقام العربية ما اتوحّدتش');
    await t.tap(find.text('تأكيد التسليم'));
    await settle(t, 12);
    expect(f.codeSent, '699522');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
