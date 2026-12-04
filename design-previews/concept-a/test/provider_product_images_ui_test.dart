// «منتجاتي» للصيدلية: صورة المنتج بتترسم في الكارت (كانت بتتحفظ على السيرفر
// ومش بتظهر خالص)، وشيت التعديل بيعرض الصور المحفوظة ويسمح بشيلها قبل الحفظ
// (السيرفر بيستبدل كل الصور في كل edit).
//   flutter test test/provider_product_images_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_products_live.dart';

class FakeProductsApi extends api.LaqinoApi {
  FakeProductsApi() : super(base: 'http://127.0.0.1:9');
  List<Map<String, dynamic>> products = [
    {
      'id': 1,
      'title': 'بانادول ٥٠٠',
      'brand': '',
      'price': 55,
      'status': 'approved',
      'category': 'أدوية',
      'category_id': 1,
      'available': 1,
      'description': '',
      'images': [20],
    },
    {
      'id': 2,
      'title': 'فولتارين جل',
      'brand': '',
      'price': 30,
      'status': 'approved',
      'category': 'أدوية',
      'category_id': 1,
      'available': 1,
      'description': '',
      'images': <int>[],
    },
  ];
  List<int>? lastEditImages;

  @override
  Future<List> providerProducts() async => products;
  @override
  Future<List> providerProductOrders() async => const [];
  @override
  Future<List> productCategories({int? regionId}) async => [
        {'id': 1, 'name': 'أدوية'}
      ];
  @override
  Future<Map> providerEditProduct(int id,
      {required String title,
      required double price,
      String brand = '',
      required int categoryId,
      double? oldPrice,
      String description = '',
      List<int>? imageFileIds}) async {
    lastEditImages = imageFileIds;
    return {'ok': true};
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('كارت المنتج بيعرض الصورة، وأيقونة بديلة لما مفيش صور', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeProductsApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const PharmacyProductsTab()));
    await settle(t);

    expect(find.byKey(const Key('pp_thumb_1')), findsOneWidget,
        reason: 'المنتج اللي له صورة (file id 20) لازم يرسمها في الكارت');
    expect(find.byKey(const Key('pp_thumb_empty_1')), findsNothing);
    expect(find.byKey(const Key('pp_thumb_empty_2')), findsOneWidget,
        reason: 'منتج من غير صور: أيقونة بديلة');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('شيت التعديل بيعرض الصور الحالية، وشيلها قبل الحفظ بيتبعت', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeProductsApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const PharmacyProductsTab()));
    await settle(t);

    await t.tap(find.byKey(const Key('pp_edit_1')));
    await settle(t);
    expect(find.text('صور المنتج الحالية'), findsOneWidget);
    expect(find.byKey(const Key('pp_img_20')), findsOneWidget,
        reason: 'الصورة المحفوظة ظاهرة في شيت التعديل');

    // شيلها من اللي هيتبعت
    await t.tap(find.byKey(const Key('pp_img_remove_20')));
    await settle(t);
    expect(find.text('مفيش صور هتتبعت'), findsOneWidget);

    await t.tap(find.byKey(const Key('provider_add_product')));
    await settle(t);
    expect(f.lastEditImages, isNotNull, reason: 'الحفظ بينده تعديل المنتج');
    expect(f.lastEditImages, isEmpty,
        reason: 'الصورة اللي المستخدم شالها مش بتتبعت — والسيرفر بيستبدل الكل');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
