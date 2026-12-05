// الإيقاع المتكيّف: ثانيتين، وقف لما مفيش لايف، وبطء بعد الأخطاء المتتالية
// (2 ← 5 ← 15) ورجوع طبيعي أول نجاح.
//   flutter test test/polling_test.dart
import 'package:concept_a/polling.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('بيقف خالص لما مفيش حاجة لايف، وبيرجع بـkick', () async {
    var live = false;
    var calls = 0;
    final p = AdaptivePoller(
      tick: () async {
        calls++;
        return true;
      },
      hasLive: () => live,
      base: const Duration(milliseconds: 20),
    )..start();

    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(calls, 0, reason: 'مفيش لايف: ولا قراءة واحدة');
    expect(p.running, isFalse, reason: 'المؤقت واقف مش بس مش بيقرا');

    live = true;
    p.kick();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(calls, greaterThanOrEqualTo(2), reason: 'رجع يقرا');

    live = false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final stopped = calls;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(calls, stopped, reason: 'وقف تاني لما مفيش لايف');
    p.dispose();
  });

  test('بعد 3 أخطاء بيبطّأ 5 ثم 15، وأول نجاح بيرجّعه لطبيعي', () async {
    var fail = true;
    final p = AdaptivePoller(
      tick: () async => !fail,
      hasLive: () => true,
      base: const Duration(milliseconds: 40),
      slow: const Duration(milliseconds: 100),
      slower: const Duration(milliseconds: 200),
    )..start();

    expect(p.delay, const Duration(milliseconds: 40));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(p.consecutiveErrors, 3);
    expect(p.delay, const Duration(milliseconds: 100),
        reason: 'بعد 3 أخطاء: 5 ثواني');

    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(p.consecutiveErrors, greaterThanOrEqualTo(4));
    expect(p.delay, const Duration(milliseconds: 200),
        reason: 'بعد 4: 15 ثانية');

    fail = false;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(p.delay, const Duration(milliseconds: 40),
        reason: 'أول نجاح بيرجّع الإيقاع الطبيعي');
    expect(p.consecutiveErrors, 0);
    p.dispose();
  });
}
