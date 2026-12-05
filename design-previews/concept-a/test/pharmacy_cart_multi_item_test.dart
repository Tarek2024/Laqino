// سلة الصيدلية: من شبكة المنتجات تضيف منتج، ترجع للشبكة تضيف منتج تاني،
// وبعدين الإرسال — لازم يطلع **طلب واحد** فيه سطرين، مش طلبين.
//   flutter test test/pharmacy_cart_multi_item_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  final orders = <Map>[];

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0}) async => {
        'id': id,
        'name_ar': 'صيدلية النور',
        'address': 'شارع النصر 10',
        'items': [
          {
            'id': 101,
            'name_ar': 'بانادول 500',
            'brand': 'GSK',
            'price': 45,
            'image_ids': <int>[],
          },
          {
            'id': 102,
            'name_ar': 'فيتامين سي',
            'brand': 'MEPACO',
            'price': 70,
            'image_ids': <int>[],
          },
        ],
      };

  @override
  Future<Map> orderFromPharmacy(int providerId,
      {required List<Map<String, dynamic>> items,
      required String dropoffText,
      String? note,
      String? requestKey,
      int? regionId}) async {
    orders.add({
      'provider': providerId,
      'items': items,
      'dropoff': dropoffText,
    });
    return {'id': 999};
  }
}

Widget wrap(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('منتجين من الشبكة = طلب واحد بسطرين', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    final fake = FakePharmacyApi();
    live.client = fake;
    live.active = true;
    addTearDown(() => live.active = false);

    await t.pumpWidget(wrap(const LivePharmacyPage(pharmacyId: 5, name: 'صيدلية النور')));
    await settle(t);

    // 1) أول منتج: زرار + جوه كارت الشبكة.
    await t.tap(find.byKey(const Key('ph_qty_add_101')));
    await settle(t);
    expect(find.byKey(const Key('ph_qty_101')), findsOneWidget);

    // 2) تاني منتج: نفتح صفحة المنتج من الكارت، نزوّد الكمية، ونرجّع للشبكة.
    await t.tap(find.byKey(const Key('ph_card_102')));
    await settle(t);
    await t.tap(find.byKey(const Key('pd_qty_add')));
    await t.pump();
    await t.tap(find.byKey(const Key('pd_add_btn')));
    await settle(t);
    expect(find.byKey(const Key('ph_qty_102')), findsOneWidget);

    // 3) الإرسال: عنوان التسليم وبعدها الطلب.
    await t.tap(find.byKey(const Key('pharmacy_order_btn')));
    await settle(t);
    await t.enterText(find.byKey(const Key('pharmacy_dropoff')), 'شارع النصر 10');
    await t.pump();
    await t.tap(find.byKey(const Key('pharmacy_order_send')));
    await settle(t);

    // طلب واحد، سطرين.
    expect(fake.orders.length, 1, reason: 'لازم يكون طلب واحد مش طلب لكل منتج');
    final items = (fake.orders.single['items'] as List).cast<Map>();
    expect(items.length, 2);
    expect(items.map((e) => e['offer_id']).toSet(), {101, 102});
    expect(items.every((e) => (e['qty'] as num) >= 1), isTrue);
    expect(fake.orders.single['dropoff'], 'شارع النصر 10');
  });
}
