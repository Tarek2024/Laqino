// الوسيط اللي اتجاهه مختلف عن اتجاه الجملة لازم يتعزل بـ FSI/PDI،
// وإلا bidi بيقلب ترتيبه: «first الحجم Choose» بدل «Choose الحجم first».
import 'package:concept_a/i18n.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('إنجليزي + وسيط عربي: الوسيط معزول وفي مكانه الصح', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final s = trArgs('اختار {0} الأول', ['الحجم']);
    expect(s, 'Choose \u2068الحجم\u2069 first');
    expect(s.startsWith('Choose '), isTrue);
    expect(s.endsWith(' first'), isTrue);
  });

  test('عربي + وسيط عربي: النص زي ما هو بالحرف، مفيش أي عزل', () {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    expect(trArgs('اختار {0} الأول', ['الحجم']), 'اختار الحجم الأول');
    expect(trArgs('أضف للسلة · {0}', ['120 ج']), 'أضف للسلة · 120 ج');
    expect(trArgs('اختار {0} الأول', ['الحجم']).contains('\u2068'), isFalse);
    // وسيط لاتيني جوه جملة عربي: العربي ما بيتغيّرش بالحرف
    expect(trArgs('اختار {0} الأول', ['Size']), 'اختار Size الأول');
  });

  test('إنجليزي + وسيط إنجليزي أو رقم: مفيش عزل (مفيش حاجة تتقلب)', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(trArgs('أضف للسلة · {0}', ['120']), 'Add to cart · 120');
    expect(trArgs('أضف للسلة · {0}', ['120']).contains('\u2068'), isFalse);
  });

  test('اتجاه الجملة بيتحدد من القالب، مش من وسيط عربي اتحط قبله', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    // القالب إنجليزي: الوسيط العربي بيتعزل، والرقم اللي بعده ما بيتعزلش
    final s = trArgs('{0} ({1} تقييم)', ['محل الأمل', '12']);
    expect(s, '\u2068محل الأمل\u2069 (12 ratings)');
  });
}
