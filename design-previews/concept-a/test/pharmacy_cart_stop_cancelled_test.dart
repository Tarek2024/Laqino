// مراجعة 8 ديسمبر 2026: محطة استلمها المندوب (stop_status='picked') على طلب سلة
// اتلغى لازم تفضل ظاهرة في لوحة الصيدلية ولوحة المحل بعلامة «ملغي» وسطر يوضّح
// إن السجل محفوظ للمحاسبة — بدل ما تختفي ويمسح سجل بضاعة خرجت فعلًا (ثقب محاسبي).
//   flutter test test/pharmacy_cart_stop_cancelled_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/cart_panels.dart';

class CancelledStopApi extends api.LaqinoApi {
  CancelledStopApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<List> cartProviderStops() async => [
        {
          'stop_id': 7,
          'order_id': 42,
          'prescription_id': 9,
          'status': 'picked',
          'order_status': 'cancelled',
          'items': [
            {'name': 'بنادول', 'qty': 2, 'price': 15}
          ],
          'items_total': 30,
          'multi': false
        }
      ];
  @override
  Future<List> cartShopStops(int shopId) async => [
        {
          'stop_id': 8,
          'order_id': 43,
          'status': 'picked',
          'order_status': 'cancelled',
          'items': [
            {'name': 'بيتزا', 'qty': 1, 'price': 120}
          ],
          'items_total': 120,
          'multi': true
        }
      ];
}

Widget host(Widget w) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: SingleChildScrollView(child: w))),
    );

Future<void> boot(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  live.client = CancelledStopApi();
  live.active = true;
  addTearDown(() => live.active = false);
}

void main() {
  testWidgets('لوحة الصيدلية: محطة استلمها المندوب على طلب ملغي تفضل ظاهرة بعلامة «ملغي»',
      (t) async {
    await boot(t);
    await t.pumpWidget(host(const PharmacyCartStopsSection()));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));

    expect(find.text('ملغي'), findsOneWidget,
        reason: 'علامة «ملغي» على المحطة المستلمة في طلب ملغي');
    expect(find.textContaining('السجل محفوظ عندك للمحاسبة', findRichText: true),
        findsOneWidget);
    expect(find.text('المندوب استلمه'), findsOneWidget, reason: 'حالة المحطة نفسها');
    expect(find.textContaining('طلب 42'), findsOneWidget);
    // مفيش أزرار قبول/تجهيز على طلب ملغي
    expect(find.text('قبول المحطة'), findsNothing);
    expect(find.text('تم التجهيز للاستلام'), findsNothing);
  });

  testWidgets('لوحة المحل: نفس القاعدة للمحطة المستلمة على طلب ملغي', (t) async {
    await boot(t);
    await t.pumpWidget(host(const ShopCartStopsSection(shopId: 5)));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));

    expect(find.text('ملغي'), findsOneWidget);
    expect(find.textContaining('السجل محفوظ عندك للمحاسبة', findRichText: true),
        findsOneWidget);
    expect(find.text('المندوب استلمه'), findsOneWidget);
    expect(find.text('قبول المحطة'), findsNothing);
  });
}
