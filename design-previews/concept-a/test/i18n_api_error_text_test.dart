// نص الخطأ اللي بيوصل للعميل: ممنوع أي استثناء خام (SocketException /
// ClientException / TimeoutException) يتعرض في الواجهة. اللي يتعرض هو
// fallback المكلّم («تعذّر الاتصال بالسيرفر» في نداءات الشبكة)، ونص السيرفر
// العربي (String) يفضل زي ما هو، ورسالة ApiError المترجمة تفضل زي ما هي.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/i18n.dart';

/// نفس نص الاستثناء اللي ظهر للعميل في التجربة الحقيقية على السيرفر المحلي.
const _rawSocket =
    'ClientException with SocketException: Connection refused (OS Error: '
    'Connection refused, errno = 111), address = 127.0.0.1, port = 8899, '
    'uri=http://127.0.0.1:8899/api/cart/orders/1';
const _offline = 'تعذّر الاتصال بالسيرفر';

void main() {
  setUp(() => AppSettings.instance.resetForTest(lang: AppLang.ar));
  tearDown(() => AppSettings.instance.resetForTest());

  test('عربي: استثناء شبكة خام يرجّع fallback مش نص الاستثناء', () {
    final e = Exception(_rawSocket);
    final text = apiErrorText(e, fallback: _offline);
    expect(text, _offline);
    expect(text.contains('SocketException'), isFalse);
    expect(text.contains('ClientException'), isFalse);
    expect(text.contains('uri='), isFalse);
  });

  test('عربي: استثناء الشبكة بدون fallback صريح يرجّع الرسالة العامة', () {
    final text = apiErrorText(Exception(_rawSocket));
    expect(text, 'حصل خطأ، جرّب تاني');
    expect(text.contains('SocketException'), isFalse);
  });

  test('عربي: TimeoutException و StateError ما بيتسرّبوش كمان', () {
    for (final e in <Object>[
      TimeoutException('timed out', const Duration(seconds: 30)),
      StateError('Bad state: null check operator used on a null value'),
      const FormatException('Unexpected character'),
    ]) {
      final text = apiErrorText(e, fallback: _offline);
      expect(text, _offline, reason: 'استثناء ${e.runtimeType} لازم ياخد الـfallback');
      expect(text.contains(e.runtimeType.toString()), isFalse);
    }
  });

  test('عربي: نص السيرفر (String) يفضل زي ما هو', () {
    expect(apiErrorText('مفيش محلات في منطقتك', fallback: _offline), 'مفيش محلات في منطقتك');
  });

  test('عربي: رسالة ApiError المترجمة تفضل زي ما هي', () {
    final e = api.ApiError(409, 'الطلب اتلغى');
    expect(apiErrorText(e, fallback: _offline), 'الطلب اتلغى');
  });

  test('إنجليزي: الرسالة العامة مترجمة ومفيش نص عربي أو استثناء خام', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final text = apiErrorText(Exception(_rawSocket), fallback: _offline);
    expect(text, "Couldn't reach the server");
    expect(text.contains('SocketException'), isFalse);
  });
}
