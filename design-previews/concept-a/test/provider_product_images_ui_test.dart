// «منتجاتي» للصيدلية: صورة المنتج بتترسم في الكارت (كانت بتتحفظ على السيرفر
// ومش بتظهر خالص)، وشيت التعديل بيعرض الصور المحفوظة ويسمح بشيلها قبل الحفظ
// (السيرفر بيستبدل كل الصور في كل edit).
//   flutter test test/provider_product_images_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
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
    {
      'id': 3,
      'title': 'أوميبرازول ٢٠',
      'brand': '',
      'price': 70,
      'status': 'approved',
      'category': 'أدوية',
      'category_id': 1,
      'available': 1,
      'description': '',
      'images': [30, 31],
    },
  ];
  List<int>? lastEditImages;
  int uploads = 0;

  @override
  Future<int> uploadMarketImageBase64(String base64) async => 900 + (++uploads);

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

final _realPicker = pickProductImages;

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

  testWidgets('صورتين محفوظتين: المتاح صورة واحدة بس والباقي بيتمنع قبل الرفع', (t) async {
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
    addTearDown(() => pickProductImages = _realPicker);

    await t.pumpWidget(host(const PharmacyProductsTab()));
    await settle(t);
    await t.tap(find.byKey(const Key('pp_edit_3')));
    await settle(t);

    expect(find.text('فاضل لك صورة واحدة'), findsOneWidget,
        reason: 'المحفوظة بتاخد من سقف 3، ففاضل واحدة بس');

    // المنتقي رجّع 3 صور: لازم ناخد واحدة بس ونقول للمستخدم ليه.
    pickProductImages = () async => [
          XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'a.jpg'),
          XFile.fromData(Uint8List.fromList([4, 5, 6]), name: 'b.jpg'),
          XFile.fromData(Uint8List.fromList([7, 8, 9]), name: 'c.jpg'),
        ];
    await t.tap(find.byKey(const Key('pp_pick_images')));
    await settle(t);

    expect(find.text('1 صورة جاهزة'), findsOneWidget, reason: 'اتاخدت صورة واحدة بس');
    expect(find.byKey(const Key('pp_err')), findsOneWidget,
        reason: 'لازم يقول إن المتاح واحدة، مش يفشل بعد الرفع');
    expect(f.uploads, 0, reason: 'مفيش رفع حصل لسه');

    await t.tap(find.byKey(const Key('provider_add_product')));
    await settle(t);

    expect(f.lastEditImages?.length, 3,
        reason: 'المحفوظتين + الجديدة = 3، وهو سقف السيرفر (MAX_IMAGES)');
    expect(f.lastEditImages, containsAll(<int>[30, 31]));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('شيل آخر صورة: القسم بيفضل ظاهر والإزالة ليها تراجع', (t) async {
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

    await t.tap(find.byKey(const Key('pp_img_remove_20')));
    await settle(t);
    expect(find.text('صور المنتج الحالية'), findsOneWidget,
        reason: 'القسم مايختفيش لما المستخدم يشيل آخر صورة');
    expect(find.byKey(const Key('pp_img_20')), findsOneWidget);
    expect(find.text('مفيش صور هتتبعت'), findsOneWidget);

    // تراجع: نفس الزرار بيرجّع الصورة
    await t.tap(find.byKey(const Key('pp_img_remove_20')));
    await settle(t);
    expect(find.text('فاضل لك صورتين'), findsOneWidget,
        reason: 'رجعت للصور المحفوظة، ففاضل مكان لصورتين جداد');

    await t.tap(find.byKey(const Key('provider_add_product')));
    await settle(t);
    expect(f.lastEditImages, [20], reason: 'بعد التراجع الصورة بتتبعت تاني');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
