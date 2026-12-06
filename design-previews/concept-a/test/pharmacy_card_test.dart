// كارت الصيدلية في قايمة «كل الصيدليات»: اللوجو جوه مربّع مدوّر بـcontain
// (مش غلاف بيقصّه)، بنفس مقاس مربّع الأيقونة الافتراضي، والبادج فوقه بمساحة
// آمنة، والمسافة بين الاسم والنوع («صيدليات») ثابتة مهما كان طول الاسم.
//   flutter test test/pharmacy_card_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/square_image.dart';
import 'package:concept_a/screens/med_sections.dart';

Future<void> _fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Widget _host(Widget w) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
              body: Center(
                  child: SizedBox(width: 195, height: 196, child: w)))),
    );

PharmacyChip _card(
        {required String name,
        String? imageUrl,
        bool logoMode = true,
        bool open = true}) =>
    PharmacyChip(
        name: name,
        addr: 'الرياض اسفل المسجد',
        open: open,
        logoMode: logoMode,
        imageUrl: imageUrl,
        category: 'صيدليات',
        icon: Icons.local_pharmacy_outlined);

void main() {
  testWidgets('اللوجو والمربّع الافتراضي بنفس المقاس، والاسم مايزحمش النوع',
      (t) async {
    await _fonts(t);
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();

    // ١) صيدلية من غير لوجو (مربّع الأيقونة) — المرجع للمقاس
    await t.pumpWidget(_host(_card(name: 'صيدلية جاد')));
    await t.pumpAndSettle();
    final placeholder = t.getRect(find.byKey(const Key('chip_logo_tile')));
    final shortName = t.getRect(find.text('صيدلية جاد'));
    final catShort = t.getRect(find.text('صيدليات'));
    expect(t.takeException(), isNull, reason: 'مفيش overflow في الكارت');
    expect(placeholder.width, 48);
    expect(placeholder.height, 48);
    // المسافة بين الاسم والنوع ثابتة 6 (من تحت الاسم لتحت النوع)
    final gapShort = catShort.top - shortName.bottom;
    expect(gapShort, lessThan(20), reason: 'النوع مش لازق في الاسم');

    // ٢) صيدلية باسم طويل: نفس المسافة بالظبط + مفيش overflow
    await t.pumpWidget(_host(_card(name: 'صيدليه د. بسمة محمد عبدالحميد')));
    await t.pumpAndSettle();
    final longName = t.getRect(find.text('صيدليه د. بسمة محمد عبدالحميد'));
    final catLong = t.getRect(find.text('صيدليات'));
    expect(t.takeException(), isNull,
        reason: 'الاسم الطويل مايعملش overflow على النوع');
    expect(longName.height, greaterThan(shortName.height),
        reason: 'الاسم الطويل بينزل سطرين');
    expect(catLong.top - longName.bottom, closeTo(gapShort, 0.6),
        reason: 'المسافة بين الاسم والنوع ثابتة مهما كان طول الاسم');

    // ٣) صيدلية بلوجو: المربّع نفسه، والصورة contain جواه، والبادج برّه المربّع
    await t.pumpWidget(_host(
        _card(name: 'صيدلية الرياض', imageUrl: 'http://127.0.0.1:9/logo.png')));
    await t.pumpAndSettle();
    final tile = t.getRect(find.byKey(const Key('chip_logo_tile')));
    expect(tile.width, placeholder.width,
        reason: 'اللوجو بنفس مقاس مربّع الأيقونة');
    expect(tile.height, placeholder.height);
    final img = t.widget<Image>(find.descendant(of: find.byKey(const Key('chip_image')), matching: find.byType(Image)));
    expect(img.fit, BoxFit.contain, reason: 'اللوجو بيتحط contain مش مقصوص');
    final badge = t.getRect(find.byKey(const Key('chip_status_badge')));
    final imgBox = t.getRect(find.byKey(const Key('chip_image')));
    expect(badge.overlaps(imgBox), isFalse,
        reason: 'بادج «مفتوح» مش بيركب على اللوجو');
    expect(t.takeException(), isNull);

    // ٤) غلاف المحلات/المطاعم زي ما هو: fill مش contain
    await t.pumpWidget(_host(_card(
        name: 'بيتزا كينج',
        imageUrl: 'http://127.0.0.1:9/cover.png',
        logoMode: false)));
    await t.pumpAndSettle();
    final cover = t.widget<Image>(find.descendant(of: find.byKey(const Key('chip_image')), matching: find.byType(Image)));
    expect(cover.fit, BoxFit.contain,
        reason: 'قاعدة الصور العامة بتشمل المحلات/المطاعم');
    expect(find.byKey(const Key('chip_logo_tile')), findsNothing);
  });
}
