import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/flavor.dart';

void main() {
  test('عناوين الإنتاج بتتمسك مهما اتكتبت', () {
    expect(AppFlavor.isProductionUrl('laqino.tech'), isTrue);
    expect(AppFlavor.isProductionUrl('https://laqino.tech'), isTrue);
    expect(AppFlavor.isProductionUrl('https://www.laqino.tech/'), isTrue);
    expect(AppFlavor.isProductionUrl('LAQINO.TECH'), isTrue);
    expect(AppFlavor.isProductionUrl('https://laqino.tech:443/api'), isTrue);
  });

  test('سيرفر الاختبار والمحلي مش إنتاج', () {
    expect(
        AppFlavor.isProductionUrl(
            'https://laqino-test-production.up.railway.app'),
        isFalse);
    expect(AppFlavor.isProductionUrl('http://10.0.2.2:8000'), isFalse);
    expect(AppFlavor.isProductionUrl(''), isFalse);
  });

  test('preview معروفة، وapp مش preview', () {
    AppFlavor.debugSet('com.tarekmarket.preview');
    expect(AppFlavor.isPreviewKnown, isTrue);
    expect(AppFlavor.isPreviewOrUnknown, isTrue);

    AppFlavor.debugSet('com.tarekmarket.app');
    expect(AppFlavor.isPreviewKnown, isFalse);
    expect(AppFlavor.isPreviewOrUnknown, isFalse);
  });
}
