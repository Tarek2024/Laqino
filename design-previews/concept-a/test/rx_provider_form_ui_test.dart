// شكل تسعير الروشتة للصيدلية (RxProviderBody): كارت لكل بند بليبلات وإجمالي
// سطر وحذف، شريط ملخص (عدد الأصناف + الإجمالي)، زرار أساسي وثانوي بستايل
// التطبيق، والشرح خلف أيقونة info بدل ExpansionTile.
// مفاتيح rx_q_* القديمة زي ما هي عشان تستات الدورة ما تتكسرش.
//   flutter test test/rx_provider_form_ui_test.dart
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/rx_pharmacy.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class Fake extends api.LaqinoApi {
  Fake() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> providerRxQuote(int id) async => {
        'items': [
          {'name': 'باراسيتامول 500', 'qty': 2, 'unit_price': 20},
          {'name': 'فولتارين جل', 'qty': 1, 'unit_price': 0},
        ]
      };
}

/// مقارنة جولدن بسماحية بسيطة: البكسلات بتختلف شوية بين ماكينات (خطوط
/// وأنتي-ألياسينج)، والفرق المسموح 3% مش بيخفي أي تغيير في الشكل.
class TolerantGolden extends LocalFileComparator {
  TolerantGolden(Uri testFile) : super(testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result =
        await GoldenFileComparator.compareLists(imageBytes, await getGoldenBytes(golden));
    if (result.passed || (result.diffPercent ?? 1) <= 0.03) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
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

Future<void> boot(WidgetTester t, {List<int> images = const []}) async {
  live.client = Fake();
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
    expect(find.text('40 ج'), findsWidgets);

    await t.enterText(find.byKey(const Key('rx_q_qty_5_0')), '3');
    await t.pump();
    // 3 × 20 = 60
    expect(find.byKey(const Key('rx_q_line_5_0')), findsOneWidget);
    expect(txt(t, 'rx_q_line_5_0'), '60 ج');
  });

  testWidgets('شريط الملخص: عدد الأصناف + الإجمالي', (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_summary_5')), findsOneWidget);
    expect(txt(t, 'rx_q_count_5'), '2');
    expect(txt(t, 'rx_q_total_5'), '40 ج');

    await t.enterText(find.byKey(const Key('rx_q_price_5_1')), '15');
    await t.pump();
    expect(txt(t, 'rx_q_total_5'), '55 ج');
  });

  testWidgets('حذف بند: الكارت بيتشال والملخص بيتحدّث', (t) async {
    await boot(t);
    expect(find.byKey(const Key('rx_q_name_5_1')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_q_del_5_1')));
    await t.pump();
    expect(find.byKey(const Key('rx_q_name_5_1')), findsNothing);
    expect(txt(t, 'rx_q_count_5'), '1');
    expect(txt(t, 'rx_q_total_5'), '40 ج');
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

  testWidgets('golden: شكل بنود التسعير', (t) async {
    goldenFileComparator = TolerantGolden(
        Uri.parse('test/rx_provider_form_ui_test.dart'));
    await boot(t);
    await expectLater(
        find.byType(RxProviderBody), matchesGoldenFile('goldens/rx_provider_form.png'));
  });
}
