// شبكة منتجات الصيدلية: مربعات كبيرة اتنين جنب بعض، والضغط على المنتج بيفتح
// صفحة تفاصيل المنتج (معرض صور + عارض ملء الشاشة + عدّاد كمية بيرجع للصفحة).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/photo_viewer.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/screens/product_details_page.dart';
import 'package:concept_a/theme.dart';

class _FakeApi extends api.LaqinoApi {
  _FakeApi() : super(base: 'http://127.0.0.1:1');
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0}) async => {
        'id': id,
        'name': 'صيدلية النور',
        'address': 'شارع الهرم',
        'region_name': 'الجيزة',
        'items': [
          {
            'id': 11,
            'title': 'كريم مرطب للبشرة الجافة',
            'brand': 'نيفيا',
            'price': 85,
            'old_price': 100,
            'description': 'كريم مرطب 200 مل.',
            'images': [1, 2],
          },
          {'id': 12, 'title': 'فيتامين د', 'brand': '', 'price': 60, 'images': <int>[]},
        ],
      };
}

Future<void> _open(WidgetTester t) async {
  live.client = _FakeApi();
  live.active = true;
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.light,
    home: const Directionality(
        textDirection: TextDirection.rtl,
        child: LivePharmacyPage(pharmacyId: 5, name: 'صيدلية النور')),
  ));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('الشبكة: كروت كبيرة اتنين في السطر + الصورة البديلة', (t) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    await _open(t);

    final c11 = t.getRect(find.byKey(const Key('ph_card_11')));
    final c12 = t.getRect(find.byKey(const Key('ph_card_12')));
    // اتنين جنب بعض: نفس الصف، وعرض الكارت أكبر من نص الشاشة تقريبًا.
    expect(c11.top, c12.top);
    expect(c11.width, greaterThan(180));
    expect(c11.left == c12.left, isFalse);
    // المنتج اللي مفيش له صور بيعرض المربع البديل.
    expect(find.byKey(const Key('ph_item_thumb_empty_12')), findsOneWidget);
  });

  testWidgets('الضغط على المنتج يفتح صفحة التفاصيل + العارض + الكمية', (t) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    await _open(t);

    await t.tap(find.byKey(const Key('ph_card_11')));
    await t.pumpAndSettle();

    // صفحة تفاصيل المنتج: الاسم والماركة والسعر والوصف.
    expect(find.byType(ProductDetailsPage), findsOneWidget);
    expect(find.text('كريم مرطب للبشرة الجافة'), findsOneWidget);
    expect(find.text('نيفيا'), findsOneWidget);
    expect(find.text('كريم مرطب 200 مل.'), findsOneWidget);
    expect(find.text('صيدلية النور'), findsOneWidget);

    // معرض صورتين + مؤشر 1/2، والضغط يفتح العارض ملء الشاشة.
    expect(find.byKey(const Key('pd_gallery')), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    await t.tap(find.byKey(const Key('pd_photo_0')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoViewerPage), findsOneWidget);
    await t.tap(find.byKey(const Key('viewer_close')));
    await t.pumpAndSettle();

    // الكمية: + مرتين ثم «أضف للطلب» ترجّع 2 للصفحة.
    await t.tap(find.byKey(const Key('pd_qty_add')));
    await t.pump();
    await t.tap(find.byKey(const Key('pd_qty_add')));
    await t.pump();
    expect(find.text('2'), findsOneWidget);
    await t.tap(find.byKey(const Key('pd_add_btn')));
    await t.pumpAndSettle();

    expect(find.byType(ProductDetailsPage), findsNothing);
    expect(find.byKey(const Key('ph_qty_11')), findsOneWidget);
    // الإجمالي في زر الطلب = 85 × 2 (مش في شريط السلة العايم كمان).
    expect(
        find.descendant(
            of: find.byKey(const Key('pharmacy_order_btn')),
            matching: find.textContaining('170')),
        findsOneWidget);
  });
}
