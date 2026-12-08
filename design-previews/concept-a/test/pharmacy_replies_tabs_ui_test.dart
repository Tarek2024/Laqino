// «ردود على روشتتك»: تاب افتراضي للروشتات الجارية، والخلصانة في تاب لوحدها،
// والقايمة مش بتزحم الصفحة (أول 4 وبعدها «شوف كل الروشتات»).
//   flutter test test/pharmacy_replies_tabs_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  List<api.Prescription> list = const [];
  @override
  Future<List<api.Prescription>> prescriptions() async => list;
}

api.Prescription rx(int id, {required String stage, bool reply = false}) => api.Prescription(
    id,
    'rx',
    stage == 'completed' ? 'closed' : 'forwarded',
    '',
    0,
    stage,
    '',
    const [],
    reply
        ? [api.RxOffer(7, 'صيدلية النور', 'available', 90, '', 0, null)]
        : const []);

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

Future<FakePharmacyApi> setup(WidgetTester t, List<api.Prescription> list) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakePharmacyApi()..list = list;
  live.client = f;
  live.active = true;
  live.prescriptions = list;
  t.view.physicalSize = const Size(430, 3600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('الافتراضي = الجارية، 10 روشتات مايزحموش الصفحة، والخلصانة في تاب', (t) async {
    final active = [for (var i = 0; i < 6; i++) rx(100 + i, stage: 'at_pharmacies')];
    final done = [for (var i = 0; i < 4; i++) rx(90 + i, stage: 'completed', reply: true)];
    await setup(t, [...active, ...done]);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);

    // التاب الافتراضي جاري: أول روشتة شغالة ظاهرة بكارت مفتوح.
    expect(find.byKey(const Key('rx_open_100')), findsOneWidget);
    // الروشتات الخلصة مش في التاب الافتراضي.
    expect(find.byKey(const Key('rx_open_90')), findsNothing);
    expect(find.byKey(const Key('rx_row_90')), findsNothing);
    // مش أكتر من 4 روشتات في القسم + زرار «شوف كل الروشتات».
    expect(find.byKey(const Key('rx_show_all')), findsOneWidget);
    expect(find.byKey(const Key('rx_row_104')), findsNothing,
        reason: 'الروشتة الخامسة مش معروضة قبل الضغط على «شوف كل الروشتات»');
    // نص الانتظار بس للروشتة اللي فعلاً مستنية رد.
    expect(find.text('بنستنى الرد'), findsWidgets);

    // تاب «خلصت»: الروشتات المنتهية بتبان.
    await t.tap(find.byKey(const Key('rx_filter_1')));
    await settle(t);
    expect(find.byKey(const Key('rx_open_90')), findsOneWidget);
    expect(find.text('خلصت'), findsWidgets);
    expect(find.byKey(const Key('rx_open_100')), findsNothing);

    // «شوف كل الروشتات» بيفتح الباقي.
    await t.tap(find.byKey(const Key('rx_filter_2')));
    await settle(t);
    expect(find.byKey(const Key('rx_show_all')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_show_all')));
    await settle(t);
    expect(find.byKey(const Key('rx_row_104')), findsOneWidget);
    await end(t);
  });

  testWidgets('كل الروشتات خلصت: التاب الافتراضي فاضي', (t) async {
    await setup(t, [for (var i = 0; i < 3; i++) rx(90 + i, stage: 'completed', reply: true)]);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);
    expect(find.text('مفيش روشتات شغالة دلوقتي — اللي خلصت في تاب «خلصت»'), findsOneWidget);
    expect(find.byKey(const Key('rx_open_90')), findsNothing);
    await end(t);
  });

  // العميل اللي شايف «مفيش روشتات شغالة» وفيه ردود مستنية في تاب «خلصت»:
  // النص القديم بيفضل زي ما هو، وبيزيد تحته سطر بالعدد وزر بينقله للتاب.
  testWidgets('فيه ردود في «خلصت»: سطر العدد وزر «شوف الردود» بينقل للتاب', (t) async {
    await setup(t, [
      rx(90, stage: 'completed', reply: true),
      rx(91, stage: 'completed', reply: true),
      rx(92, stage: 'completed'),
    ]);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);
    expect(find.text('مفيش روشتات شغالة دلوقتي — اللي خلصت في تاب «خلصت»'), findsOneWidget);
    expect(find.text('عندك 2 روشتة فيها ردود في تاب «خلصت»'), findsOneWidget);
    expect(find.byKey(const Key('rx_goto_finished')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_goto_finished')));
    await settle(t);
    expect(find.byKey(const Key('rx_open_90')), findsOneWidget,
        reason: 'الزر بينقل لتاب «خلصت» اللي فيه الردود');
    await end(t);
  });

  // مفيش ردود خلصة: مفيش سطر ولا زر زيادة (النص القديم لوحده).
  testWidgets('مفيش ردود خلصة: مفيش زر «شوف الردود»', (t) async {
    await setup(t, [rx(90, stage: 'completed')]);
    await t.pumpWidget(host(PharmacyTab(cart: CartModel())));
    await settle(t);
    expect(find.byKey(const Key('rx_goto_finished')), findsNothing);
    await end(t);
  });
}
