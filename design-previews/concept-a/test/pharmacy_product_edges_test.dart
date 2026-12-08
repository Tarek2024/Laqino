// حالتين اتكشفوا في المراجعة المستقلة:
//   1) الكمية اللي المستخدم زوّدها في صفحة التفاصيل كانت بتضيع لو رجع بإيماءة
//      النظام أو بزر الرجوع (الرجوع كان بيرجّع null).
//   2) منتج سعره null كان بيتحول لـ0 ويتعرض «0 ج» بدل «غير متاح».
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {
        'id': id,
        'name_ar': 'صيدلية النور',
        'address': 'شارع النصر 10',
        'items': [
          {'id': 101, 'title': 'بانادول 500', 'brand': 'GSK', 'price': 45, 'image_ids': <int>[]},
          {'id': 102, 'title': 'فيتامين سي', 'brand': 'MEPACO', 'price': 70, 'image_ids': <int>[]},
          // منتج من غير سعر خالص.
          {'id': 109, 'title': 'منتج مش متسعّر', 'brand': 'X', 'price': null, 'image_ids': <int>[]},
        ],
      };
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

Future<void> open(WidgetTester t, FakeApi fake) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2000);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.client = fake;
  live.active = false;
  await t.pumpWidget(wrap(const LivePharmacyPage(pharmacyId: 5, name: 'صيدلية النور')));
  await settle(t);
}

void main() {
  setUp(() {
    CartModel.shared.clear();
    CartModel.shared.resetPharmacyRequestKeys();
  });

  testWidgets('الكمية بترجع لصفحة الصيدلية مع الرجوع بإيماءة النظام', (t) async {
    await open(t, FakeApi());
    // الإضافة للسلة فعل تنفيذي: بوابة الزائر (guest_gate) بترفضها، وopen() بتظبط
    // live.active=false، فبنخلي المستخدم مسجّل دخول بعد الفتح. موضوع التست إن
    // الكمية تفضل بعد الرجوع، مش سلوك الزائر.
    live.active = true;
    addTearDown(() => live.active = false);

    await t.tap(find.byKey(const Key('ph_card_102')));
    await settle(t);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const Key('pd_qty_add')));
      await t.pump();
    }
    expect(find.byKey(const Key('pd_qty')), findsOneWidget);

    // رجوع النظام (إيماءة/زر الرجوع) — مش زر «أضف للطلب».
    await t.binding.handlePopRoute();
    await settle(t);

    expect(find.byKey(const Key('pd_add_btn')), findsNothing,
        reason: 'صفحة التفاصيل اتقفلت');
    expect(CartModel.shared.pharmacyQtyOf(5, 102), 3,
        reason: 'الكمية اللي اتزوّدت لازم تفضل بعد الرجوع');
    expect(find.text('3'), findsWidgets);
  });

  testWidgets('منتج سعره null: «غير متاح» ومفيش زرار كمية ولا تفاصيل', (t) async {
    await open(t, FakeApi());

    expect(find.text('غير متاح'), findsOneWidget);
    expect(find.byKey(const Key('ph_qty_add_109')), findsNothing);
    expect(find.byKey(const Key('ph_qty_rm_109')), findsNothing);
    expect(find.text('0 ج'), findsNothing, reason: 'مفيش سعر صفر');

    await t.tap(find.byKey(const Key('ph_card_109')));
    await settle(t);
    expect(find.byKey(const Key('pd_add_btn')), findsNothing,
        reason: 'المنتج غير المتاح مش بيفتح تفاصيل');
    expect(CartModel.shared.pharmacyLines, isEmpty);
  });
}
