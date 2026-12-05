import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// المنطقة المحفوظة كأسلاف مش كنص: المسار بيتبني وقت العرض باللغة الحالية.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.ar);
    live.active = false;
    live.activeRegion = null;
  });
  tearDown(() async {
    await AppSettings.instance.setLang(AppLang.ar);
    live.activeRegion = null;
  });

  Region sample() => const Region(31, 'سموحة',
      level: 1,
      nameAr: 'سموحة',
      nameEn: 'Smouha',
      slug: 'smouha',
      ancestors: [
        {'id': 1, 'name_ar': 'مصر', 'name_en': 'Egypt', 'level': 'country'},
        {
          'id': 21,
          'name_ar': 'الإسكندرية',
          'name_en': 'Alexandria',
          'level': 'governorate',
          'slug': 'alex',
        },
      ]);

  test('المسار بيتبني باللغة وقت العرض', () async {
    final r = sample();
    expect(r.path, 'مصر — الإسكندرية — سموحة');
    await AppSettings.instance.setLang(AppLang.en);
    expect(r.path, 'Egypt — Alexandria — Smouha');
  });

  test('من غير اسم إنجليزي بنقع على العربي', () async {
    await AppSettings.instance.setLang(AppLang.en);
    const r = Region(5, 'سموحة', level: 1, ancestors: [
      {'id': 1, 'name_ar': 'الإسكندرية'},
    ]);
    expect(r.path, 'الإسكندرية — سموحة');
  });

  test('المحفوظ أسلاف مش نص: الهيدر بيتغير مع اللغة بعد إعادة التحميل',
      () async {
    await live.saveRegion(sample());
    final restored = await live.debugRegionFromPrefsForTest();
    expect(restored, isNotNull);
    expect(restored!.path, 'مصر — الإسكندرية — سموحة');
    await AppSettings.instance.setLang(AppLang.en);
    expect(restored.path, 'Egypt — Alexandria — Smouha',
        reason: 'اللغة اتغيرت والمسار اتبني من الأسلاف، مفيش نداء سيرفر');
    // مفتاح الخريطة عربي (مفاتيح regionCenters) + slug ثابت للبحث.
    live.activeRegion = restored;
    expect(live.regionCenterName, 'الإسكندرية');
    expect(live.regionCenterSlug, 'alex');
  });

  test('path كائنات من السيرفر بيتحوّل لأسلاف', () async {
    final r = Region.fromJson({
      'id': 31,
      'name_ar': 'سموحة',
      'name_en': 'Smouha',
      'level': 'village',
      'path': [
        {'id': 21, 'name_ar': 'الإسكندرية', 'name_en': 'Alexandria'},
        {'id': 31, 'name_ar': 'سموحة', 'name_en': 'Smouha'},
      ],
    });
    expect(r.ancestors.length, 1, reason: 'المنطقة نفسها مش سلف لنفسها');
    expect(r.path, 'الإسكندرية — سموحة');
    await AppSettings.instance.setLang(AppLang.en);
    expect(r.path, 'Alexandria — Smouha');
  });

  test('صيغة الـpath القديمة (نصوص) لسه شغالة', () async {
    final r = Region.fromJson({
      'id': 31,
      'name_ar': 'سموحة',
      'path': ['الإسكندرية', 'سموحة'],
    });
    expect(r.path, 'الإسكندرية — سموحة');
  });

  test('REGION_INACTIVE موجود في enErrorCodes', () {
    expect(enErrorCodes['REGION_INACTIVE'], isNotNull);
    expect(enErrorCodes['REGION_INACTIVE']!.contains('REGION'), isFalse);
  });
}
