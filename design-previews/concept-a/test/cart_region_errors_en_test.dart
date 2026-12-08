// رسايل حماية منطقة السلة (8 ديسمبر 2026): السيرفر بيبعت **كود** في جسم الرد
// (core/helpers.py:65-68 وcart.py:408-414)، والتطبيق بيترجم بالكود من
// enErrorCodes في i18n.dart — مش من النص العربي. قبل الإضافة دي الأكواد كانت
// بتقع على الرسالة العامة في الإنجليزي («Something went wrong on our side»).
// وملاحظة بحث الأدوية بلا منطقة (domains/gsearch.py:86) نص جاي من السيرفر
// بالعربي، ومترجم في enStrings في i18n_en.dart.
//   flutter test test/cart_region_errors_en_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/i18n.dart';
import 'package:concept_a/i18n_en.dart';

const _genericEn = 'Something went wrong on our side. Try again.';

void main() {
  setUp(() {
    installApiErrorLocalizer();
    AppSettings.instance.resetForTest(lang: AppLang.en);
  });
  tearDown(() {
    api.ApiError.localizer = null;
    AppSettings.instance.resetForTest();
  });

  test('أكواد حماية منطقة السلة ليها نص إنجليزي حقيقي مش الرسالة العامة', () {
    const want = {
      'CART_SHOP_OUT_OF_REGION':
          'This shop is in a different area. You can only add items from shops in your own area.',
      'CART_REGION_CLOSED':
          'Your area is closed or no longer available. Choose your area from your account first.',
      'CART_NO_REGION':
          'No area is set for your account. Choose your area first, then add to the cart.',
      'CART_OLD_REGION':
          "Your cart has items from a different area (your area changed). We won't empty it: clear the cart or switch back to your old area.",
    };
    for (final e in want.entries) {
      expect(enErrorCodes[e.key], e.value, reason: '${e.key} لازم يكون في enErrorCodes');
      final err = api.ApiError(400, 'نص السيرفر العربي', e.key);
      expect(err.message, e.value, reason: '${e.key} لازم يتترجم بالكود');
      expect(err.message, isNot(_genericEn),
          reason: '${e.key} كان بيقع على الرسالة العامة');
    }
  });

  test('عربي: نفس الأكواد بتعرض نص السيرفر زي ما هو', () {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    const ar = 'المحل ده في منطقة تانية غير منطقتك — تقدر تضيف من محلات منطقتك بس';
    expect(api.ApiError(403, ar, 'CART_SHOP_OUT_OF_REGION').message, ar);
  });

  test('ملاحظة البحث بلا منطقة ليها مقابل إنجليزي', () {
    const note = 'مفيش منطقة محددة للبحث — اختار منطقتك الأول';
    expect(enStrings[note], 'No area is set for the search - choose your area first.');
    expect(tr(note), 'No area is set for the search - choose your area first.');
  });
}
