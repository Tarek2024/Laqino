// pickName: قاعدة واحدة لاختيار الاسم وقت الرسم (10 ديسمبر 2026).
// flutter test test/lang_pick_name_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/i18n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('عربي: بياخد name_ar', () {
    AppSettings.instance.resetForTest();
    expect(pickName({'name_ar': 'صيدلية', 'name_en': 'Pharmacy', 'name': 'Pharmacy'}, 'name'), 'صيدلية');
  });

  test('إنجليزي: بياخد name_en', () {
    AppSettings.instance.resetForTest();
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(pickName({'name_ar': 'صيدلية', 'name_en': 'Pharmacy', 'name': 'Pharmacy'}, 'name'), 'Pharmacy');
  });

  test('مفيش ترجمة إنجليزي: بيرجع العربي مش الحقل القديم الفاضي', () {
    AppSettings.instance.resetForTest();
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(pickName({'name_ar': 'صيدلية', 'name_en': '', 'name': ''}, 'name'), 'صيدلية');
  });

  test('رد قديم بحقل واحد: بيرجع name زي ما هو', () {
    AppSettings.instance.resetForTest();
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(pickName({'name': 'Pharmacy'}, 'name'), 'Pharmacy');
  });

  test('خريطة فاضية: نص فاضي مش استثناء', () {
    AppSettings.instance.resetForTest();
    expect(pickName({}, 'name'), '');
  });

  test('أساس مختلف (type_name) بيشتغل بنفس القاعدة', () {
    AppSettings.instance.resetForTest();
    expect(pickName({'type_name_ar': 'مطعم', 'type_name_en': 'Restaurant'}, 'type_name'), 'مطعم');
  });
}
