// فشل تحميل المناطق: إعادة محاولة تلقائية، وبعدها رسالة واضحة + زرار إعادة
// محاولة — ممنوع شاشة فاضية أو تحميل للأبد.
// اللوج الحقيقي (كريم، 7 ديسمبر 2026): 12 محاولة من 13 على /api/regions فشلت
// على الشبكة، والتطبيق فضل واقف على شاشة التحميل.
//   flutter test test/region_load_retry_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FlakyRegionApi extends api.LaqinoApi {
  FlakyRegionApi({this.failures = 0, this.alwaysFail = false})
      : super(base: 'http://127.0.0.1:9');
  final int failures;
  final bool alwaysFail;
  int calls = 0;

  @override
  Future<dynamic> raw(String method, String path,
      [Map? body, Map<String, String>? headers]) async {
    calls++;
    if (alwaysFail || calls <= failures) {
      // نفس شكل فشل الشبكة في الإنتاج: status = 0.
      throw api.ApiError(0, 'urlopen error: Remote end closed connection');
    }
    return [
      {
        'id': 1,
        'level': 'country',
        'name_ar': 'مصر',
        'slug': 'r-eg',
        'is_active': 1,
      },
    ];
  }
}

Widget host(Widget w) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 25; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  test('نداء فاشل مرتين بينجح في التالتة (إعادة محاولة تلقائية)', () async {
    SharedPreferences.setMockInitialValues({});
    final fake = FlakyRegionApi(failures: 2);
    live.client = fake;
    final rows = await live.loadRegions();
    expect(fake.calls, 3, reason: 'محاولتين فشلوا، والتالتة نجحت');
    expect(rows.length, 1);
    expect(rows.first.id, 1);
  });

  test('فشل دائم: بيرمي بعد 3 محاولات (مش بيرجع قايمة فاضية)', () async {
    SharedPreferences.setMockInitialValues({});
    final fake = FlakyRegionApi(alwaysFail: true);
    live.client = fake;
    await expectLater(live.loadRegions(), throwsA(isA<api.ApiError>()));
    expect(fake.calls, 3, reason: '3 محاولات بالظبط قبل إعلان الفشل');
  });

  testWidgets('الشيت: فشل دائم يعرض رسالة + إعادة محاولة، مش تحميل للأبد',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final fake = FlakyRegionApi(alwaysFail: true);
    live.client = fake;
    await t.pumpWidget(host(Scaffold(
        body: RegionPickerField(value: null, onPicked: (_) {}))));
    await settle(t);
    await t.tap(find.text('اختار منطقتك'));
    await settle(t);

    expect(find.text('تعذّر تحميل المناطق'), findsOneWidget,
        reason: 'رسالة فشل واضحة للمستخدم');
    expect(find.text('إعادة المحاولة'), findsOneWidget,
        reason: 'زرار إعادة محاولة موجود');
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: 'مفيش شاشة تحميل معلقة');

    // الزرار بينادي السيرفر تاني فعليًا.
    final before = fake.calls;
    await t.tap(find.text('إعادة المحاولة'));
    await settle(t);
    expect(fake.calls, greaterThan(before),
        reason: 'إعادة المحاولة بتبعت النداء من جديد');
  });
}
