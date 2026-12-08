// فتح/قفل الصيدلية من لوحتها: POST /api/provider/open بنفس سلوك لوحة المحل
// وmain. القلّاب بيبعت الحالة، والواجهة بتعرض اللي رجع من السيرفر.
//   flutter test test/pharmacy_open_close_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakeOpenApi extends api.LaqinoApi {
  FakeOpenApi() : super(base: 'http://127.0.0.1:9');
  final calls = <bool>[];
  bool open = true;
  /// false = السيرفر مايرجّعش حالة (الحالة مش معروفة).
  bool stateKnown = true;

  @override
  Future<List> providerInquiries() async => const [];
  @override
  Future<List> providerPrescriptions() async => const [];
  @override
  Future<List> providerDeliveries() async => const [];
  @override
  Future<List> providerStockList() async => const [];
  @override
  Future<Map> providerDeliveryRequests() async =>
      {'enabled': false, 'items': const []};
  @override
  Future<Map> providerIdentityInfo() async => {'id': 9};
  @override
  Future<bool?> providerOpenState({required int providerId, int? regionId}) async =>
      stateKnown ? open : null;
  @override
  Future<bool> providerSetOpen(bool v) async {
    calls.add(v);
    open = v;
    return v;
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('القلّاب بيفتح ويقفل الصيدلية وبيعرض الحالة الحقيقية', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeOpenApi();
    live.client = f;
    live.active = true;
    live.userName = 'صيدلية النور';
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);

    expect(find.byKey(const Key('pharmacy_open_switch')), findsOneWidget,
        reason: 'القلّاب ظاهر في لوحة الصيدلية');
    expect(find.text('الصيدلية مفتوحة — بتستقبل طلبات السلة.'), findsOneWidget,
        reason: 'الحالة الابتدائية مقروءة من السيرفر، مش مفترضة');

    // قفل
    await t.tap(find.byKey(const Key('pharmacy_open_switch')));
    await settle(t);
    expect(f.calls, [false], reason: 'POST /provider/open بـis_open=false');
    expect(find.text('الصيدلية مقفولة — مش بتستقبل طلبات سلة.'), findsOneWidget);

    // فتح تاني
    await t.tap(find.byKey(const Key('pharmacy_open_switch')));
    await settle(t);
    expect(f.calls, [false, true]);
    expect(find.text('الصيدلية مفتوحة — بتستقبل طلبات السلة.'), findsOneWidget);
  });

  testWidgets('الحالة مش معروفة: القلّاب معطّل بدل ما يبان مقفول', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeOpenApi()..stateKnown = false;
    live.client = f;
    live.active = true;
    live.userName = 'صيدلية النور';
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);

    final sw = t.widget<Switch>(find.byKey(const Key('pharmacy_open_switch')));
    expect(sw.onChanged, isNull, reason: 'مفيش تفاعل والحالة مش معروفة');
    expect(f.calls, isEmpty);
    expect(find.text('اختار حالتك: الصيدلية بتستقبل طلبات السلة وهي مفتوحة.'),
        findsOneWidget);
  });
}
