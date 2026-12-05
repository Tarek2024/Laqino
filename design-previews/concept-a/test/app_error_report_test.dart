import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/app_error_report.dart';
import 'package:concept_a/app_version.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// سجل الأخطاء: العقد (POST /api/app/error) + الحماية من التكرار والمعدّل
/// + إن مفيش بيانات حساسة بتطلع.
void main() {
  final sent = <Map<String, dynamic>>[];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    debugResetErrorSession();
    sent.clear();
    errorSender = (body) async => sent.add(body);
  });

  tearDown(() {
    errorSender = postAppError;
  });

  test('جسم الطلب مطابق للعقد والحدود', () {
    final longMsg = 'x' * 900;
    final longStack = List.generate(40, (i) => '#$i frame').join('\n');
    final r = buildAppErrorReport(StateError(longMsg), StackTrace.fromString(longStack),
        screen: 's' * 300, regionId: 7);
    final body = r.toJson();

    expect(body['kind'], 'StateError');
    expect((body['message'] as String).length, lessThanOrEqualTo(kErrorMsgMax));
    expect((body['stack'] as String).length, lessThanOrEqualTo(kErrorStackMax));
    expect((body['screen'] as String).length, lessThanOrEqualTo(kErrorScreenMax));
    expect((body['kind'] as String).length, lessThanOrEqualTo(kErrorKindMax));
    expect(body['app_version'], kAppVersion);
    expect(body['region_id'], 7);
    expect(body.keys.toSet(), {
      'message',
      'stack',
      'screen',
      'kind',
      'app_version',
      'region_id',
    });
  });

  test('من غير منطقة: region_id مش بيتبعت', () {
    final body = buildAppErrorReport(StateError('boom'), null).toJson();
    expect(body.containsKey('region_id'), isFalse);
    expect(body['screen'], 'unknown');
  });

  test('مفيش توكنات ولا تليفونات ولا إيميلات في التقرير', () {
    final r = buildAppErrorReport(
        Exception(
            'auth failed: Bearer abc123XYZ token=deadbeef 01012345678 '
            'user@example.com password=hunter2'),
        null);
    final all = '${r.message} ${r.stack}';
    expect(all.contains('abc123XYZ'), isFalse);
    expect(all.contains('deadbeef'), isFalse);
    expect(all.contains('01012345678'), isFalse);
    expect(all.contains('user@example.com'), isFalse);
    expect(all.contains('hunter2'), isFalse);
    expect(all.contains('[redacted]') || all.contains('[number]'), isTrue);
  });

  test('نفس الخطأ مايتكررش في نفس الجلسة', () async {
    await captureAppError(StateError('same'), null, screen: 'home');
    await captureAppError(StateError('same'), null, screen: 'home');
    expect(sent.length, 1);
    // نفس النوع في شاشة تانية: تقرير تاني
    await captureAppError(StateError('same'), null, screen: 'cart');
    expect(sent.length, 2);
  });

  test('حاجز المعدّل: تقريرين في الدقيقة وبعدها بيقف', () async {
    expect(await allowErrorReport(
            buildAppErrorReport(StateError('a'), null, screen: 's1')),
        isTrue);
    expect(await allowErrorReport(
            buildAppErrorReport(StateError('b'), null, screen: 's2')),
        isTrue);
    expect(await allowErrorReport(
            buildAppErrorReport(StateError('c'), null, screen: 's3')),
        isFalse);
  });

  test('الإرسال بيفشل بصمت لو الطرف التاني وقع', () async {
    errorSender = (body) async => throw Exception('network down');
    await captureAppError(StateError('boom'), null, screen: 'home');
    // مفيش استثناء طلع، والتطبيق مكمل.
    expect(true, isTrue);
  });
}
