// D-06: حقل «كود التسليم» في لوحة المندوب (حالة arrived) لازم ياخد تركيز
// ويقبل كتابة، والزرار يبعت الكود المكتوب.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  List<Map> mine = [];
  String? codeSent;
  @override
  Future<List> cartCourierMine() async => mine;
  @override
  Future<List> cartCourierAvailable() async => [];
  @override
  Future<Map> cartCourierHandover(int id, String code) async {
    codeSent = code;
    mine = [order()..['status'] = 'completed'];
    return {'status': 'completed'};
  }

  Map order() => {
        'id': 5, 'status': 'arrived', 'fare_status': 'approved', 'fee': 30, 'items_total': 100,
        'stops': [
          {'id': 1, 'seq': 1, 'shop_id': 3, 'stop_type': 'shop', 'shop_name': 'مطعم العمدة', 'stop_status': 'picked'}
        ],
      };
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
  testWidgets('D-06: حقل كود التسليم ياخد تركيز ويقبل كتابة ويبعت الكود', (t) async {
    final f = await setup(t);
    f.mine = [f.order()];
    await t.pumpWidget(host());
    await settle(t);
    final field = find.byKey(const Key('cart_code_5'));
    expect(field, findsOneWidget);
    await t.tap(field);
    await t.pump(const Duration(milliseconds: 50));
    final focus = FocusManager.instance.primaryFocus;
    expect(focus, isNotNull, reason: 'مفيش أي عنصر واخد التركيز بعد النقر');
    final ed = t.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));
    expect(ed.focusNode.hasFocus, isTrue, reason: 'الحقل مش واخد التركيز بعد النقر');
    await t.enterText(field, '1234');
    await t.pump(const Duration(milliseconds: 50));
    expect(ed.controller.text, '1234', reason: 'الكتابة مشيت في الحقل');
    await t.tap(find.text('تم التسليم'));
    await settle(t);
    expect(f.codeSent, '1234');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('D-06: أرقام عربية-هندية بتتحوّل ASCII والكود بيتبعت صح', (t) async {
    final f = await setup(t);
    f.mine = [f.order()];
    await t.pumpWidget(host());
    await settle(t);
    final field = find.byKey(const Key('cart_code_5'));
    await t.tap(field);
    await t.pump(const Duration(milliseconds: 50));
    final ed = t.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText)));
    await t.enterText(field, '٦٩٩٥٢٢');
    await t.pump(const Duration(milliseconds: 50));
    expect(ed.controller.text, '699522', reason: 'الأرقام العربية ما اتوحّدتش لـASCII');
    await t.tap(find.text('تم التسليم'));
    await settle(t);
    expect(f.codeSent, '699522');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
