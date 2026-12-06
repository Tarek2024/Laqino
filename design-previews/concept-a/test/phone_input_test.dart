import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/phone_input.dart';

void main() {
  final oldRule = RegExp(r'^01[0125]\d{8}$');
  final samples = <String>[
    '01012345678', '01112345678', '01212345678', '01512345678',
    '01312345678', '0101234567', '010123456789', '1012345678',
    '+201012345678', '', '0101234567a', '٠١٠١٢٣٤٥٦٧٨', '01 012345678',
    '02012345678', '0000000000', '0101234567\n',
  ];

  test('accepted numbers are identical to the old rule', () {
    for (final s in samples) {
      expect(phoneAccepted(s), oldRule.hasMatch(s), reason: s);
      expect(phoneFormatError(s) == null, oldRule.hasMatch(s), reason: s);
    }
  });

  test('every valid number passes the formatter unchanged', () {
    for (final p in ['01012345678', '01112345678', '01212345678', '01512345678', '+201012345678']) {
      final r = phoneInputFormatters.fold<TextEditingValue>(
          TextEditingValue.empty,
          (v, f) => f.formatEditUpdate(
              v, TextEditingValue(text: p)));
      expect(r.text, p);
    }
  });

  test('arabic letters are filtered out', () {
    final r = phoneInputFormatters.fold<TextEditingValue>(
        TextEditingValue.empty,
        (v, f) => f.formatEditUpdate(
            v, const TextEditingValue(text: 'ابج0101abc2345678')));
    expect(r.text, '01012345678');
  });

  test('10 digits gets the specific message, others the generic one', () {
    expect(phoneFormatError('1012345678'), contains('10 أرقام'));
    expect(phoneFormatError('0101234567'), contains('10 أرقام'));
    expect(phoneFormatError('010123456'), 'رقم الهاتف غير صحيح');
    expect(phoneFormatError('abc'), 'رقم الهاتف غير صحيح');
    expect(phoneFormatError('01012345678'), isNull);
  });
}
