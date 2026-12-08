// شكل تسعير الروشتة للصيدلية (RxProviderBody): كارت لكل بند بليبلات وإجمالي
// سطر وحذف، شريط ملخص (عدد الأصناف + الإجمالي)، زرار أساسي وثانوي بستايل
// التطبيق، والشرح خلف أيقونة info بدل ExpansionTile.
// مفاتيح rx_q_* القديمة زي ما هي عشان تستات الدورة ما تتكسرش.
//   flutter test test/rx_provider_form_ui_test.dart
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/rx_pharmacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class Fake extends api.LaqinoApi {
  Fake() : super(base: 'http://127.0.0.1:9');
  final sends = <String>[];
  final sentItems = <List<Map>>[];
  @override
  Future<Map> providerRxQuoteSend(int id,
      {required List<Map> items, required String sendMode, String note = ''}) async {
    sends.add('$sendMode:${items.length}');
    sentItems.add(items);
    num total = 0;
    for (final m in items) {
      final q = num.tryParse('${m['qty']}') ?? 0;
      final p = num.tryParse('${m['unit_price']}') ?? 0;
      total += q * p;
    }
    return {'total': total};
  }

  @override
  Future<Map> providerRxQuote(int id) async => {
        'items': [
          {'name': 'باراسيتامول 500', 'qty': 2, 'unit_price': 20},
          {'name': 'فولتارين جل', 'qty': 1, 'unit_price': 0},
        ]
      };
}

Map<String, dynamic> rxMap({List<int> images = const []}) => {
      'id': 5,
      'claim_expires_at': (DateTime.now().millisecondsSinceEpoch ~/ 1000) + 600,
      'requested_items': const [],
      'images': images,
      'offer_state': 'open',
      'my_status': null,
    };

Widget host(Widget w, {Key? key}) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFFF5F6FA),
          body: SingleChildScrollView(
              key: key, padding: const EdgeInsets.all(16), child: w),
        ),
      ),
    );

/// نص أي Text بالكارت (مش بنستخدم t.widget<Text> لأن concept_a/ui.dart
/// بيصدّر Text خاص بيه، والكاست بيفشل).
String? txt(WidgetTester t, String key) =>
    (t.widget(find.byKey(Key(key))) as dynamic).data as String?;

late Fake fake;

Future<void> boot(WidgetTester t, {List<int> images = const []}) async {
  fake = Fake();
  live.client = fake;
  live.active = true;
  t.view.physicalSize = const Size(430, 1720);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(host(RxProviderBody(rx: rxMap(images: images), onChanged: () async {})));
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  setUpAll(() async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
  });

  testWidgets('كارت لكل بند: ليبلات + إجمالي السطر بيتحدّث مع الكتابة', (t) async {
    await boot(t);

    expect(find.byKey(const Key('rx_q_name_5_0')), findsOneWidget);
    expect(find.byKey(const Key('rx_q_qty_5_0')), findsOneWidget);
    expect(find.byKey(const Key('rx_q_price_5_0')), findsOneWidget);
    expect(find.text('اسم الدواء'), findsWidgets);
    expect(find.text('سعر الوحدة'), findsWidgets);
    expect(find.text('إجمالي البند'), findsWidgets);

    // 2 × 20 = 40 من بيانات السيرفر
    expect(find.text('40.00 ج'), findsWidgets);

    await t.enterText(find.byKey(const Key('rx_q_qty_5_0')), '3');
    await t.pump();
    // 3 × 20 = 60
    expect(find.byKey(const Key('rx_q_line_5_0')), findsOneWidget);
    expect(txt(t, 'rx_q_line_5_0'), '60.00 ج');
  });

  testWidgets('شريط الملخص: عدد الأصناف + الإجمالي', (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_summary_5')), findsOneWidget);
    expect(txt(t, 'rx_q_count_5'), '2');
    expect(txt(t, 'rx_q_total_5'), '40.00 ج');

    await t.enterText(find.byKey(const Key('rx_q_price_5_1')), '15');
    await t.pump();
    expect(txt(t, 'rx_q_total_5'), '55.00 ج');
  });

  testWidgets('حذف بند: الكارت بيتشال والملخص بيتحدّث', (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_name_5_1')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_q_del_5_1')));
    await t.pump();
    expect(find.byKey(const Key('rx_q_name_5_1')), findsNothing);
    expect(txt(t, 'rx_q_count_5'), '1');
    expect(txt(t, 'rx_q_total_5'), '40.00 ج');
  });

  testWidgets('الشرح خلف أيقونة info، ومفيش ExpansionTile للشرح', (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_info_5')), findsOneWidget);
    expect(find.text('ما الفرق بين «كاملة» و«المتاح فقط»؟'), findsNothing);

    await t.tap(find.byKey(const Key('rx_q_info_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('كاملة ولا المتاح فقط؟'), findsOneWidget);
    expect(find.textContaining('«الروشتة كاملة» تعني'), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_q_help_ok_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('كاملة ولا المتاح فقط؟'), findsNothing);
  });

  testWidgets('الزراير: أساسي + ثانوي بستايل التطبيق، ومفاتيحها زي ما هي',
      (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_full_5')), findsOneWidget);
    expect(find.byKey(const Key('rx_q_partial_5')), findsOneWidget);
    expect(find.text('إرسال كاملة'), findsOneWidget);
    expect(find.text('إرسال المتاح'), findsOneWidget);
    final full = t.widget<FilledButton>(find.byKey(const Key('rx_q_full_5')));
    final part = t.widget<OutlinedButton>(find.byKey(const Key('rx_q_partial_5')));
    expect(full, isNotNull);
    expect(part, isNotNull);
  });

  testWidgets('الصور: شريط مصغّرات مش صناديق خام', (t) async {
    await boot(t, images: const [101, 102]);
    expect(find.byKey(const Key('rx_img_101')), findsOneWidget);
    expect(find.byKey(const Key('rx_img_102')), findsOneWidget);
  });


  testWidgets('الإجمالي بيتقرّب لمنزلتين عشريتين', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_qty_5_0')), '1');
    await t.enterText(find.byKey(const Key('rx_q_price_5_0')), '20.005');
    await t.pump();
    expect(txt(t, 'rx_q_line_5_0'), '20.01 ج');
    await t.enterText(find.byKey(const Key('rx_q_price_5_0')), '40.0000001');
    await t.pump();
    expect(txt(t, 'rx_q_line_5_0'), '40.00 ج',
        reason: '40.0000001 تتقرّب لـ40.00 مش تطلع رقم عايم');
  });

  testWidgets('الملخص بيحسب الصفوف اللي هتتبعت بس (اللي ليها اسم)', (t) async {
    await boot(t);
    expect(txt(t, 'rx_q_count_5'), '2');
    expect(txt(t, 'rx_q_total_5'), '40.00 ج');

    await t.tap(find.byKey(const Key('rx_q_add_5')));
    await t.pump();
    await t.enterText(find.byKey(const Key('rx_q_price_5_2')), '999');
    await t.pump();

    expect(txt(t, 'rx_q_count_5'), '2',
        reason: 'صف من غير اسم مش هيتحسب ولا هيتبعت');
    expect(txt(t, 'rx_q_total_5'), '40.00 ج');
  });

  testWidgets('تحقق مبكر: كمية صفر بتوقف الإرسال قبل السيرفر', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_qty_5_0')), '0');
    await t.pump();
    expect(find.byKey(const Key('rx_q_err_5_0')), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    expect(fake.sends, isEmpty, reason: 'مفيش أي طلب اتبعت للسيرفر');
    expect(find.textContaining('الكمية لازم تكون أكبر من صفر'), findsWidgets);
  });

  testWidgets('تحقق مبكر: سعر سالب بيوقف الإرسال', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_price_5_0')), '-5');
    await t.pump();
    expect(find.byKey(const Key('rx_q_err_5_0')), findsOneWidget);

    await t.ensureVisible(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.sends, isEmpty);
    expect(find.textContaining('السعر لازم يكون صفر أو أكثر'), findsWidgets);
  });

  testWidgets('بيانات سليمة: الإرسال بيمشي ويبعت الصفوف اللي ليها اسم', (t) async {
    await boot(t);
    await t.ensureVisible(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.sends, ['full:2']);
  });

  testWidgets('سعر 33.333 × 3: المتبعت 33.33 والإجمالي 99.99 مش 100', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_qty_5_0')), '3');
    await t.enterText(find.byKey(const Key('rx_q_price_5_0')), '33.333');
    await t.tap(find.byKey(const Key('rx_q_del_5_1')));
    await t.pump();

    expect(txt(t, 'rx_q_line_5_0'), '99.99 ج',
        reason: 'الوحدة بتتقرّب لـ33.33 قبل الضرب: 3 × 33.33 = 99.99');
    expect(txt(t, 'rx_q_total_5'), '99.99 ج',
        reason: 'الملخص لازم يطابق اللي هيتبعت، مش 100');
    expect(find.byKey(const Key('rx_q_priceeff_5_0')), findsOneWidget,
        reason: 'الشاشة بتقول إن المحتسب 33.33 مش 33.333');
    expect(txt(t, 'rx_q_priceeff_5_0'), 'يُحتسب 33.33 ج للوحدة');

    await t.ensureVisible(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));

    final sent = fake.sentItems.single.single;
    expect(sent['unit_price'], '33.33', reason: 'السعر المتبعت مقرّب');
    expect(sent['qty'], '3');
  });

  testWidgets('سعر فاضي: الرسالة «اكتب سعر الوحدة» والإرسال متوقف', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_price_5_0')), '');
    await t.pump();
    expect(find.byKey(const Key('rx_q_err_5_0')), findsOneWidget);
    expect(find.textContaining('اكتب سعر الوحدة'), findsWidgets);
    expect(find.textContaining('السعر لازم يكون صفر أو أكثر'), findsNothing);

    await t.ensureVisible(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(fake.sends, isEmpty, reason: 'مفيش طلب اتبعت بسعر فاضي');
  });

  testWidgets('بند ناقص: رسالة واضحة والإرسال متوقف (اسم فاضي / سعر فاضي)', (t) async {
    await boot(t);
    await t.enterText(find.byKey(const Key('rx_q_name_5_0')), '');
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(fake.sends, isEmpty, reason: 'مفيش أي طلب اتبعت للسيرفر');
    expect(find.textContaining('كمّل بيانات البند 1'), findsWidgets,
        reason: 'رسالة واضحة مش سكوت والعداد صفر');

    await t.enterText(find.byKey(const Key('rx_q_price_5_1')), '');
    await t.pump();
    await t.tap(find.byKey(const Key('rx_q_full_5')));
    for (var i = 0; i < 6; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(fake.sends, isEmpty);
    expect(find.textContaining('اكتب سعر الوحدة'), findsWidgets);
  });
}
