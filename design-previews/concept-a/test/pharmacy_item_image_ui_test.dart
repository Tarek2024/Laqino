// صورة المنتج في قايمة منتجات الصيدلية (شاشة العميل): بتتقرا من حقل `images`
// وبتتبني بنفس سكيمة medical_products_live — productImageUrl(offerId, fileId).
//   flutter test test/pharmacy_item_image_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {
        'id': id,
        'name': 'صيدلية النور',
        'items': [
          // نفس اللي السيرفر بيرجّعه للعرض 2: images = [24]
          {'id': 2, 'name': 'بنادول ادفانس', 'price': 40, 'images': [24]},
          // عرض من غير صور: لازم أيقونة بديلة مش صورة مكسورة
          {'id': 3, 'name': 'فيتامين سي', 'price': 30, 'images': <int>[]},
        ],
      };
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('كارت المنتج بيعرض صورة images عبر productImageUrl', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    live.client = FakePharmacyApi();
    live.active = true;

    await t.pumpWidget(host(const LivePharmacyPage(pharmacyId: 13, name: 'صيدلية النور')));
    await settle(t);

    final img = find.byKey(const Key('ph_item_thumb_2'));
    expect(img, findsOneWidget, reason: 'المنتج اللي ليه صورة لازم يعرضها مش placeholder');
    final url = (t.widget<Image>(find.descendant(of: img, matching: find.byType(Image))).image as NetworkImage).url;
    expect(url, contains('/api/medical/products/2/images/24'),
        reason: 'نفس مسار السيرفر اللي بيرجع 200 image/jpeg');

    expect(find.byKey(const Key('ph_item_thumb_empty_3')), findsOneWidget,
        reason: 'منتج من غير صور: أيقونة بديلة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
