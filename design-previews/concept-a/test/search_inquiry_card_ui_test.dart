// كارت «مش لاقي دواك؟» في شاشة البحث (بيبعت استفسار حقيقي للصيدليات):
//   - يظهر بس لما البحث ما لقيش حاجة في أي قسم والاستعلام مش لقب/نوع لوحده.
//   - مطابقة أطباء أو معامل أو محلات معناها البحث نجح → الكارت يختفي خالص.
//   - استعلام من كلمة نوع بس («دكتور»، «مطعم»، «صيدلية») ما يعرضش الكارت أبدًا.
//   flutter test test/search_inquiry_card_ui_test.dart
import 'dart:async';
import 'package:concept_a/data.dart';
import 'package:concept_a/screens/directory_detail_live.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/screens/search_live.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Map _empty(String q) => {
      'q': q,
      'scope': 'region',
      'needs_region': false,
      'medicines': const [],
      'pharmacies': const [],
      'shop_items': const [],
      'listings': const [],
      'specialties': const [],
      'products': const [],
      'doctors': const [],
      'labs': const [],
    };

class _Api extends api.LaqinoApi {
  _Api(this.answer) : super(base: 'http://127.0.0.1:9');
  final Map Function(String q) answer;
  @override
  Future<Map> globalSearch(String q, {int? regionId}) async => answer(q);
  // صفحة التفاصيل بتطلب من السيرفر؛ في التست بنسيب الطلب معلّق بدل HTTP حقيقي.
  @override
  Future<Map> directoryDetail(String kind, int id) => Completer<Map>().future;
}

Widget _host(Widget w) => MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: w));

Future<void> _search(WidgetTester t, String q) async {
  await t.enterText(find.byKey(const Key('global_search')), q);
  await t.pump();
  await t.tap(find.byIcon(Icons.search));
  for (var i = 0; i < 12; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// صفحة التفاصيل بتبني وهي بتعمل طلب معلّق، فبنلف دورات لحد ما الحالة المطلوبة
/// تتحقق بدل عدد ثابت (6×80ms طلعت قصيرة على ماكينات بطيئة). ممنوع
/// pumpAndSettle هنا: صفحة التفاصيل فيها لودر شغال على الطول.
Future<void> _settle(WidgetTester t, bool Function() done) async {
  for (var i = 0; i < 25 && !done(); i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  setUp(() {
    live.active = true;
    live.currentRegion = const Region(3, 'مركز الرياض', level: 3);
  });

  testWidgets('نتايج أطباء ومعامل: مفيش كارت استفسار', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    live.client = _Api((q) => {
          ..._empty(q),
          'doctors': [
            {'name_ar': 'د. أحمد قطب', 'specialty': 'قلب', 'clinic_name': 'عيادة النور'}
          ],
          'labs': [
            {'name_ar': 'معمل النور للتحاليل', 'region_name': 'مركز الرياض', 'address': 'شارع الجمهورية 12'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'قطب');
    expect(find.text('أطباء'), findsOneWidget);
    expect(find.text('معامل تحاليل'), findsOneWidget);
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing,
        reason: 'البحث لقى نتايج — الكارت ما يظهرش');
    expect(find.text('مش لاقي دواك؟'), findsNothing);
  });

  testWidgets('منتجات بس: القسم بيتعرض والكارت مش بيظهر', (t) async {
    live.client = _Api((q) => {
          ..._empty(q),
          'products': [
            {'id': 1, 'title': 'كريم أحمد للبشرة', 'price': 50, 'pharmacy': 'صيدلية النور'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'احمد');
    expect(find.text('منتجات'), findsOneWidget);
    expect(find.textContaining('كريم أحمد للبشرة'), findsOneWidget);
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing);
  });

  testWidgets('الكارت مربوط بآخر بحث اتبعت: تغيير النص بعد البحث ما يغيّرش الكارت', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'زيرتك');
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
    // كتب «دكتور» من غير ما يدوس بحث: النتايج لسه نتايج «زيرتك» → الكارت يفضل، وبنص «زيرتك»
    await t.enterText(find.byKey(const Key('global_search')), 'دكتور');
    await t.pump();
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
    expect(find.textContaining('زيرتك'), findsWidgets);
    // والعكس: بحث «دكتور» فعلًا (نتايج فاضية) → بلا كارت
    await t.tap(find.byIcon(Icons.search));
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 60));
    }
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing);
  });

  testWidgets('الإنجليزي: عناوين الأطباء والمعامل والهينت مترجمة', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.runAsync(() => AppSettings.instance.setLang(AppLang.en));
    addTearDown(() => t.runAsync(() => AppSettings.instance.setLang(AppLang.ar)));
    live.client = _Api((q) => {
          ..._empty(q),
          'doctors': [
            {'name_ar': 'أحمد قطب', 'specialty': 'Cardiology', 'clinic_name': 'x'}
          ],
          'labs': [
            {'name_ar': 'معمل النور', 'region_name': 'x', 'address': 'y'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'qutb');
    expect(find.text('Doctors'), findsOneWidget);
    expect(find.text('Lab tests'), findsOneWidget);
    expect(find.text('أطباء'), findsNothing);
    expect(find.text('معامل تحاليل'), findsNothing);
    final hint = t.widget<TextField>(find.byKey(const Key('global_search'))).decoration!.hintText;
    expect(hint, 'Medicine, pharmacy, doctor, lab, listing, specialty...');
  });

  testWidgets('طبيب في نتايج البحث بيفتح صفحة تفاصيله بالمعرّف الصح', (t) async {
    live.client = _Api((q) => {
          ..._empty(q),
          'doctors': [
            {'id': 7, 'name_ar': 'أحمد قطب', 'specialty': 'باطنة', 'clinic_name': 'عيادة النور'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'احمد');
    expect(find.textContaining('أحمد قطب'), findsOneWidget);
    await t.tap(find.textContaining('أحمد قطب'));
    await _settle(t, () => find.byType(DirectoryDetailPage).evaluate().isNotEmpty);
    final page = t.widget<DirectoryDetailPage>(find.byType(DirectoryDetailPage));
    expect(page.kind, 'doctors');
    expect(page.id, 7);
    expect(page.name, 'أحمد قطب');
    // الرجوع يرجّع لنتايج البحث زي ما كانت
    t.state<NavigatorState>(find.byType(Navigator)).pop();
    await _settle(t, () => find.byType(DirectoryDetailPage).evaluate().isEmpty);
    expect(find.byType(DirectoryDetailPage), findsNothing);
    expect(find.textContaining('أحمد قطب'), findsOneWidget);
  });

  testWidgets('معمل في نتايج البحث بيفتح صفحة تفاصيله', (t) async {
    live.client = _Api((q) => {
          ..._empty(q),
          'labs': [
            {'id': 3, 'name_ar': 'معمل النور', 'region_name': 'مركز الرياض', 'address': 'شارع ٢'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'معمل النور');
    await t.tap(find.textContaining('معمل النور').last);
    await _settle(t, () => find.byType(DirectoryDetailPage).evaluate().isNotEmpty);
    final page = t.widget<DirectoryDetailPage>(find.byType(DirectoryDetailPage));
    expect(page.kind, 'labs');
    expect(page.id, 3);
  });

  testWidgets('بحث فاضي تمامًا: الكارت يظهر بالاستعلام نفسه', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'زيرتك ١٠ مجم');
    expect(find.text('مش لاقي دواك؟'), findsOneWidget);
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
    expect(find.textContaining('زيرتك ١٠ مجم'), findsWidgets);
  });

  testWidgets('استعلام لقب/نوع لوحده: مفيش كارت حتى لو مفيش نتايج', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'دكتور');
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing,
        reason: '«دكتور» كلمة نوع مش بحث فاشل');
    expect(find.text('مش لاقي دواك؟'), findsNothing);
  });

  testWidgets('كلمة نوع مع اسم: الكارت يظهر عادي لو مفيش نتايج', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'دكتور مجهول تماما');
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
  });

  testWidgets('بحث في قسم تاني (مطعم): مفيش كارت استفسار صيدلية', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'مطعم العمده');
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing,
        reason: '«مطعم» قسم تاني خالص — استفسار الصيدلية مالوش معنى هنا');
    expect(find.text('مش لاقي دواك؟'), findsNothing);
  });

  testWidgets('بحث بحرف واحد بعد بحث ناجح: نتايج البحث القديمة والكارت يختفوا', (t) async {
    live.client = _Api(_empty);
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'زيرتك');
    expect(find.byKey(const Key('search_send_inquiry')), findsOneWidget);
    // حرف واحد: مفيش بحث اتبعت، فمافيش نتايج قديمة ومافيش كارت باستعلام قديم
    await t.enterText(find.byKey(const Key('global_search')), 'ز');
    await t.pump();
    await t.tap(find.byIcon(Icons.search));
    await t.pump(const Duration(milliseconds: 60));
    expect(find.text('اكتب حرفين على الأقل'), findsOneWidget);
    expect(find.byKey(const Key('search_send_inquiry')), findsNothing,
        reason: 'مفيش استعلام اتبعت — الكارت ما يظهرش باستعلام قديم');
    expect(find.text('مش لاقي دواك؟'), findsNothing);
    expect(find.text('مفيش نتايج'), findsNothing,
        reason: '«مفيش نتايج» ما تظهرش مع رسالة خطأ');
  });

  testWidgets('صف قسم مالوش وجهة بيتعرض كنص مش كارت بشكل زرار', (t) async {
    live.client = _Api((q) => {
          ..._empty(q),
          'products': [
            {'id': 1, 'title': 'كريم أحمد للبشرة', 'price': 50, 'pharmacy': 'صيدلية النور'}
          ],
        });
    await t.pumpWidget(_host(const SearchLivePage()));
    await _search(t, 'احمد');
    expect(find.textContaining('كريم أحمد للبشرة'), findsOneWidget);
    expect(find.byType(AppCard), findsNothing,
        reason: 'صف من غير onTap ما يلبسش شكل كارت بلا فعل');
    expect(find.ancestor(of: find.textContaining('كريم أحمد'), matching: find.byType(InkWell)), findsNothing,
        reason: 'الصف نفسه مش جوّه زرار');
  });
}
