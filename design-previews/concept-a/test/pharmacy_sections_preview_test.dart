// معاينة/تحقق شاشة صيدلية حقيقية (LivePharmacyPage) بشبكة الأقسام.
// البيانات حقيقية من الإنتاج: GET /api/medical/pharmacies/117 (zzqa pharmacy).
// التشغيل: flutter test --update-goldens test/pharmacy_sections_preview_test.dart
import 'dart:io';

import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Future<void> _fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/home/sandbox/fl/flutter';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final bytes = f.readAsBytesSync();
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(bytes.buffer)));
    await icons.load();
  }
}

void main() {
  // تست متصل بالسيرفر: بيشتغل بس لما API_URL يتبعت (زي باقي تستات اللايف)،
  // ومابيضربش الإنتاج من غير ما حد يطلب.
  final apiUrl = Platform.environment['API_URL'];
  testWidgets('صيدلية حقيقية: شبكة أقسام والضغط على قسم بيفلتر منتجاته', (t) async {
    if (apiUrl == null || apiUrl.isEmpty) {
      markTestSkipped('API_URL مش متظبط — تست متصل بالسيرفر');
      return;
    }
    HttpOverrides.global = null;
    await _fonts();
    await t.binding.setSurfaceSize(const Size(430, 932));
    t.view.devicePixelRatio = 2.0;
    t.view.physicalSize = const Size(860, 1864);

    live.client = api.LaqinoApi(base: apiUrl);
    live.active = true;

    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true),
      home: const LivePharmacyPage(pharmacyId: 117, name: 'zzqa pharmacy'),
    ));

    // تحميل حقيقي من السيرفر (خارج الساعة الوهمية).
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await t.pump(const Duration(milliseconds: 100));
      if (find.byKey(const Key('ph_cat_all')).evaluate().isNotEmpty) break;
    }

    expect(find.text('تسوق حسب الفئة'), findsOneWidget, reason: 'شبكة الأقسام ظاهرة');
    expect(find.byKey(const Key('ph_cat_all')), findsOneWidget);

    final cards = find.byWidgetPredicate(
        (w) => w is InkWell && w.key is ValueKey<String> && '${(w.key as ValueKey<String>).value}'.startsWith('ph_cat_'));
    final n = cards.evaluate().length;
    expect(n, greaterThan(1), reason: 'أكثر من قسم واحد جاي من السيرفر');

    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/pharmacy_sections.png'));

    // الضغط على قسم حقيقي (مش «كل الأقسام») بيفلتر منتجاته
    final realCat = find.byKey(const Key('ph_cat_مستلزمات طبية'));
    expect(realCat, findsOneWidget, reason: 'قسم مستلزمات طبية جاي من السيرفر');
    await t.tap(realCat);
    await t.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/pharmacy_sections_filtered.png'));

    // جوه القسم: شبكة الأقسام مخفية، وشريط أفقي فيه كل الأقسام والقسم الحالي متعلم.
    expect(find.byKey(const Key('ph_cat_all')), findsNothing,
        reason: 'شبكة الأقسام بتختفي جوه القسم');
    expect(find.text('تسوق حسب الفئة'), findsNothing);
    expect(find.byKey(const Key('ph_chip_all')), findsOneWidget);
    expect(find.byKey(const Key('ph_chip_مستلزمات طبية')), findsOneWidget);

    // التنقل بين الأقسام من الشريط من غير رجوع للشبكة
    await t.tap(find.byKey(const Key('ph_chip_عناية شخصية')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ph_chip_عناية شخصية')), findsOneWidget);
    expect(find.byKey(const Key('ph_cat_all')), findsNothing);

    // «كل الأقسام» بيرجّع الشبكة
    await t.tap(find.byKey(const Key('ph_chip_all')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ph_cat_all')), findsOneWidget);
    expect(find.text('تسوق حسب الفئة'), findsOneWidget);

    // تنظيف: الصفحة بتسيب مؤقتات صور/سلة، بنقفل الشجرة ونسيبها تخلص.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
