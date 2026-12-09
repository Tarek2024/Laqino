// عنوان قسم الروشتات في لوحة الصيدلية بيتبع الحالة.
//   flutter test test/rx_section_title_test.dart
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('روشتة من غير رد → بانتظار عرض سعر', () {
    expect(rxSectionTitle([{'id': 1, 'my_status': null}]), 'روشتات بانتظار عرض سعر');
    expect(rxSectionTitle([{'id': 1, 'my_status': 'partial'}]), 'روشتات اتقدم لها عرض سعر');
  });

  test('قايمة فيها روشتة واحدة لسه بانتظار → العنوان يفضل بانتظار', () {
    expect(
        rxSectionTitle([
          {'id': 1, 'my_status': 'full'},
          {'id': 2, 'my_status': null},
        ]),
        'روشتات بانتظار عرض سعر');
  });

  test('كل المعروض اترد عليه → اتقدم لها عرض سعر', () {
    expect(
        rxSectionTitle([
          {'id': 1, 'my_status': 'full'},
          {'id': 2, 'my_status': 'partial'},
        ]),
        'روشتات اتقدم لها عرض سعر');
  });
}
