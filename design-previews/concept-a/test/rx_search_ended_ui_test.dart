// روشتة خلص البحث فيها من غير أي رد (stage = search_ended من السيرفر):
// - الشيب بيقول «انتهى البحث» مش «قيد المراجعة».
// - بتتنقل تاب «خلصت» لأن مفيش حد هيرد، مش تفضل في الجارية.
// - الشيب لونه من الثيم، ففي الوضع الليلي مش بيبان لوحة فاتحة ثابتة.
//   flutter test test/rx_search_ended_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/theme.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  List<api.Prescription> list = const [];
  @override
  Future<List<api.Prescription>> prescriptions() async => list;
}

api.Prescription rx(int id, {required String stage}) =>
    api.Prescription(id, 'rx', 'forwarded', '', 0, stage, '', const [], const []);

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> setup(WidgetTester t, List<api.Prescription> list) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = FakeApi()..list = list;
  live.active = true;
  live.prescriptions = list;
  t.view.physicalSize = const Size(430, 3600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> end(WidgetTester t) async {
  AppColors.use(lightPalette);
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('search_ended: شيب «انتهى البحث» وفي تاب «خلصت»', (t) async {
    await setup(t, [rx(5, stage: 'search_ended')]);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);

    expect(find.text('قيد المراجعة'), findsNothing,
        reason: 'البحث خلص — مفيش مراجعة جارية');
    expect(find.text('انتهى البحث'), findsNothing,
        reason: 'التاب الافتراضي للجارية، والروشتة دي خلصت');

    await t.tap(find.byKey(const Key('rx_filter_1')));
    await settle(t);

    expect(find.text('انتهى البحث'), findsOneWidget,
        reason: 'في تاب خلصت لازم يقول انتهى البحث');
    expect(find.text('مفيش رد من الصيدليات'), findsOneWidget);
    await end(t);
  });

  testWidgets('شيب الروشتة في الوضع الليلي بلون الثيم مش أبيض ثابت', (t) async {
    await setup(t, [rx(5, stage: 'search_ended')]);
    AppColors.use(darkPalette);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);
    await t.tap(find.byKey(const Key('rx_filter_1')));
    await settle(t);

    final tag = t.widget<Container>(find.byKey(const Key('rx_tag_5')));
    final color = (tag.decoration as BoxDecoration).color;
    expect(color, AppColors.blueSoft, reason: 'الشيب بياخد لون الثيم');
    expect(color, isNot(const Color(0xFFF1F4F9)),
        reason: 'اللون الفاتح الثابت ده هو الباج نفسه في الدارك');
    final txt = t.widget<Text>(find.text('انتهى البحث'));
    expect(txt.style?.color, AppColors.onBlueSoft,
        reason: 'النص بلون يقرا على خلفية الشيب الغامقة');
    await end(t);
  });
}
