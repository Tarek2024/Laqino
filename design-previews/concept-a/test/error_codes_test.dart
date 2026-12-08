import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/i18n.dart';

/// عقد السيرفر: كل خطأ جاي بكود ثابت. الإنجليزي بيتترجم بالكود، والعربي
/// بيفضل شايف نص السيرفر، والكود المجهول بيرجع الرسالة العامة.
void main() {
  setUp(() {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    installApiErrorLocalizer();
  });

  test('English maps every stable error code to a real sentence', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    for (final code in enErrorCodes.keys) {
      final e = api.ApiError(400, 'نص السيرفر', code);
      expect(e.message, enErrorCodes[code], reason: code);
      expect(e.message, isNot('نص السيرفر'));
      expect(e.message, isNot(contains('400')));
      // الجملة نفسها لازم تكون إنجليزي حقيقي، مش مجرد وجود مفتاح:
      // فيها حروف لاتيني، مفيهاش أي حرف عربي، وطولها معقول.
      expect(e.message, matches(RegExp(r'[A-Za-z]')), reason: code);
      expect(e.message, isNot(matches(RegExp(r'[\u0600-\u06FF]'))), reason: code);
      expect(e.message.length, greaterThan(10), reason: code);
    }
    // 13 كود ثابت من السيرفر + REGION_INACTIVE وREGION_FEE_MISSING وREGION_UNRESOLVED (عقد المناطق، 2026-12-05)
    // + OUT_OF_REGION (صفحات برّه نطاق الطالب، 8 ديسمبر 2026).
    // + 4 أكواد حماية منطقة السلة CART_* (فرع fix/location-end-to-end).
    expect(enErrorCodes.length, 21);
    expect(enErrorCodes['OUT_OF_REGION'], isNotNull);
    expect(enErrorCodes['REGION_FEE_MISSING'], isNotNull);
    expect(enErrorCodes['REGION_UNRESOLVED'], isNotNull);
    expect(enErrorCodes['REGION_INACTIVE'], isNotNull);
    expect(enErrorCodes['CART_SHOP_OUT_OF_REGION'], isNotNull);
    expect(enErrorCodes['CART_REGION_CLOSED'], isNotNull);
    expect(enErrorCodes['CART_NO_REGION'], isNotNull);
    expect(enErrorCodes['CART_OLD_REGION'], isNotNull);
  });

  test('cart checkout region errors show in English, Arabic keeps server text', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(api.ApiError(400, 'نص السيرفر', 'REGION_FEE_MISSING').message,
        'Delivery is not priced in your area yet.');
    expect(api.ApiError(400, 'نص السيرفر', 'REGION_UNRESOLVED').message,
        'We could not work out your area.');
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    expect(api.ApiError(400, 'نص السيرفر', 'REGION_FEE_MISSING').message, 'نص السيرفر');
    expect(api.ApiError(400, 'نص السيرفر', 'REGION_UNRESOLVED').message, 'نص السيرفر');
  });

  test('Arabic keeps the server text, unknown code falls back', () {
    final ar = api.ApiError(400, 'نص السيرفر', 'bad_request');
    expect(ar.message, 'نص السيرفر');
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final unknown = api.ApiError(500, 'نص السيرفر', 'something_new');
    expect(unknown.message, isNot('نص السيرفر'));
    expect(unknown.message, isNot(contains('something_new')));
    final noCode = api.ApiError(500, 'نص السيرفر');
    expect(noCode.message, isNot('نص السيرفر'));
  });

  test('notification kinds have English titles and Arabic keeps the server text', () {
    expect(enNotifKinds.length, 10);
    expect(notifKindText('order'), '');
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(notifKindText('order'), 'New delivery order');
    expect(notifKindText('nonsense'), '');
  });

  test('entity name reads name_en, then name, then name_ar in English', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    // الاسم الإنجليزي المسجَّل بيفوز على الاسم العربي اللي جاي في name
    expect(entityName({'name': 'A', 'name_en': 'B', 'name_ar': 'ج'}), 'B');
    expect(entityName({'name': 'A', 'name_ar': 'ج'}), 'A');
    expect(entityName({'name_en': 'B', 'name_ar': 'ج'}), 'B');
    expect(entityName({'name_ar': 'ج'}), 'ج');
    expect(entityName(null), '');
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    expect(entityName({'name': 'A', 'name_en': 'B', 'name_ar': 'ج'}), 'ج');
  });
}
