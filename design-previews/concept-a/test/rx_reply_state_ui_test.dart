// رد الصيدلية على الروشتة: الزراير والنص من حقول السيرفر مش من نص الرد.
// - رد كامل (complete=true): «أضف للسلة» + «اطلب دليفري» ظاهرين، ومفيش
//   «إرسال الأصناف الناقصة لصيدلية أخرى» ولا «ابحث عن الناقص».
// - رد جزئي (partial=true, complete=false): «إرسال الأصناف الناقصة» باقي.
// - «بنستنى الرد» بيظهر بس لما awaiting_reply=true؛ لو has_reply=true بنعرض
//   الرد/الحالة الحقيقية.
//   flutter test test/rx_reply_state_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/rx_customer.dart';

class FakeRxApi extends api.LaqinoApi {
  FakeRxApi() : super(base: 'http://127.0.0.1:9');
  api.Prescription? rx;
  Map<String, dynamic>? quotes;
  final cartAdds = <String>[];

  @override
  Future<List<api.Prescription>> prescriptions() async => rx == null ? const [] : [rx!];
  @override
  Future<Map> prescriptionQuotes(int id) async => quotes ?? <String, dynamic>{};
  @override
  Future<api.Cart> cart() async => api.Cart(true, 3, 0, null, const [], const [], true);
  @override
  Future<Map> cartRxReply(int rxId, int providerId) async {
    cartAdds.add('$rxId/$providerId');
    return {'ok': true};
  }
}

api.Prescription rxOf({required String stage, List<api.RxOffer> offers = const []}) =>
    api.Prescription(5, 'rx', stage == 'completed' ? 'closed' : 'forwarded', '', 0, stage, '', const [],
        offers);

api.RxOffer offerOf({int providerId = 7, String status = 'available', double? price = 120}) =>
    api.RxOffer(providerId, 'صيدلية النور', status, price, '', 0, null);

Map<String, dynamic> quoteMap({
  required bool complete,
  bool partial = false,
  int providerId = 7,
  bool fresh = true,
}) =>
    {
      'provider_id': providerId,
      'pharmacy': 'صيدلية النور',
      'price': complete ? 120 : 60,
      'status': complete ? 'available' : 'needs_confirmation',
      'complete': complete,
      'partial': partial,
      'fresh': fresh,
      'scope_label': 'رد على الروشتة',
      'updated_at': 1,
      'items': [
        {'name': 'بنادول', 'qty': 1, 'unit_price': 60, 'item_status': 'available', 'available': true},
        if (!complete)
          {'name': 'فولتارين', 'qty': 1, 'unit_price': null, 'item_status': 'unavailable', 'available': false},
      ],
    };

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<FakeRxApi> setup(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakeRxApi();
  live.client = f;
  live.active = true;
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('رد كامل: أضف للسلة + اطلب دليفري، ومفيش إرسال الناقص', (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'quoted');
    f.quotes = {
      'quotes': [quoteMap(complete: true)],
      'has_reply': true,
      'awaiting_reply': false,
      'remaining_enabled': true,
      'completed': true,
      'aggregate_status': 'complete',
      'search_state': 'complete',
      'routing_state': 'active',
    };
    await t.pumpWidget(host(const RxDetailScreen(id: 5)));
    await settle(t);

    expect(find.byKey(const Key('rx_add_cart_7')), findsOneWidget,
        reason: 'الرد الكامل لازم يعرض «أضف للسلة»');
    expect(find.byKey(const Key('rx_deliver_7')), findsOneWidget,
        reason: 'الرد الكامل لازم يعرض «اطلب دليفري»');
    expect(find.byKey(const Key('rx_remaining')), findsNothing,
        reason: 'رد كامل = مفيش أصناف ناقصة، فمفيش إرسال لصيدلية تانية');
    expect(find.byKey(const Key('rx_missing')), findsNothing);
    expect(find.text('بنستنى الرد'), findsNothing);
    await end(t);
  });

  testWidgets('«أضف للسلة» بيبعت رقم الروشتة ورقم الصيدلية الصح', (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'quoted');
    f.quotes = {
      'quotes': [quoteMap(complete: true, providerId: 12)],
      'has_reply': true,
      'awaiting_reply': false,
      'remaining_enabled': true,
      'completed': true,
      'aggregate_status': 'complete',
    };
    await t.pumpWidget(host(const RxDetailScreen(id: 5)));
    await settle(t);

    await t.tap(find.byKey(const Key('rx_add_cart_12')));
    await settle(t);

    expect(f.cartAdds, ['5/12'],
        reason: 'الإضافة لازم تروح للروشتة 5 ورد الصيدلية 12 بالتحديد');
    await end(t);
  });

  testWidgets('رد جزئي: إرسال الأصناف الناقصة لصيدلية أخرى ظاهر', (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'quoted');
    f.quotes = {
      'quotes': [quoteMap(complete: false, partial: true)],
      'has_reply': true,
      'awaiting_reply': false,
      'remaining_enabled': true,
      'search_state': 'ended_partial',
      'routing_state': 'active',
    };
    await t.pumpWidget(host(const RxDetailScreen(id: 5)));
    await settle(t);

    expect(find.byKey(const Key('rx_remaining')), findsOneWidget);
    expect(find.byKey(const Key('rx_add_cart_7')), findsNothing,
        reason: 'الزراير دي للرد الكامل بس');
    await end(t);
  });

  testWidgets('awaiting_reply=true: بنستنى الرد', (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'at_pharmacies');
    f.quotes = {
      'quotes': const [],
      'has_reply': false,
      'awaiting_reply': true,
      'remaining_enabled': false,
    };
    await t.pumpWidget(host(const RxDetailScreen(id: 5)));
    await settle(t);
    expect(find.text('بنستنى الرد'), findsOneWidget);
    await end(t);
  });

  testWidgets('has_reply=true: النص القديم مايفضلش، والرد يظهر من قايمة السيرفر', (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'completed', offers: [offerOf()]);
    // quotes فاضية زي حالة إغلاق الوصول بعد الرد الكامل.
    f.quotes = {
      'quotes': const [],
      'has_reply': true,
      'awaiting_reply': false,
      'remaining_enabled': false,
    };
    await t.pumpWidget(host(const RxDetailScreen(id: 5)));
    await settle(t);

    expect(find.text('بنستنى الرد'), findsNothing,
        reason: 'الرد وصل، فمفيش انتظار');
    expect(find.text('بنستنى الرد'), findsNothing);
    expect(find.byKey(const Key('rx_offer_cart_7')), findsOneWidget,
        reason: 'الرد المعتمد من السيرفر لازم يظهر بزرار الإضافة');
    expect(find.byKey(const Key('rx_offer_deliver_7')), findsOneWidget);
    await end(t);
  });

  testWidgets('شاشة الرد: رد كامل قديم (fresh=false) لسه فيه أضف للسلة واطلب دليفري',
      (t) async {
    final f = await setup(t);
    f.rx = rxOf(stage: 'quoted');
    f.quotes = {
      'quotes': [quoteMap(complete: true, fresh: false)],
      'has_reply': true,
      'awaiting_reply': false,
      'remaining_enabled': true,
      'completed': true,
    };
    await t.pumpWidget(host(RxQuoteDetailScreen(rxId: 5, quote: quoteMap(complete: true, fresh: false))));
    await settle(t);

    expect(find.byKey(const Key('rx_quote_add_cart')), findsOneWidget);
    expect(find.byKey(const Key('rx_quote_delivery')), findsOneWidget);
    expect(find.text('اطلب دليفري'), findsOneWidget);
    await end(t);
  });
}
