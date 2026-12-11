// بند 11 ديسمبر 2026: بوش رد الصيدلية على استفسار دواء كان بيفتح شاشة الإشعارات.
// الوجهة بقت تتحدد من oid_kind='inquiry' زي ما الروشتة بتتحدد من oid_kind='prescription'.
//   flutter test test/push_inquiry_deeplink_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/push.dart';

void main() {
  test('رد الاستفسار: oid + oid_kind=inquiry بيطلعوا رقم الاستفسار', () {
    expect(Push.medicalInquiryId({'kind': 'medical', 'oid': '7', 'oid_kind': 'inquiry'}), 7);
    expect(Push.medicalInquiryId({'oid': '12', 'oid_kind': 'INQUIRY'}), 12);
  });

  test('الروشتة والأنواع التانية ما بتتحوّلش لاستفسار', () {
    expect(Push.medicalInquiryId({'oid': '7', 'oid_kind': 'prescription'}), isNull);
    expect(Push.medicalInquiryId({'oid': '7', 'oid_kind': 'delivery'}), isNull);
    expect(Push.medicalInquiryId({'oid': '7'}), isNull);
    expect(Push.medicalInquiryId({'oid': 'abc', 'oid_kind': 'inquiry'}), isNull);
    expect(Push.medicalInquiryId({'oid': '0', 'oid_kind': 'inquiry'}), isNull);
    expect(Push.medicalInquiryId(const {}), isNull);
  });
}
