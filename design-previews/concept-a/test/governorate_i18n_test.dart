import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/i18n_en.dart';

void main() {
  test('كل المحافظات المصرية الـ27 لها ترجمة إنجليزية', () {
    const governorates = <String, String>{
      'الإسكندرية': 'Alexandria',
      'أسوان': 'Aswan',
      'أسيوط': 'Assiut',
      'البحر الأحمر': 'Red Sea',
      'البحيرة': 'Beheira',
      'بني سويف': 'Beni Suef',
      'القاهرة': 'Cairo',
      'الدقهلية': 'Dakahlia',
      'دمياط': 'Damietta',
      'الفيوم': 'Fayoum',
      'الغربية': 'Gharbia',
      'الجيزة': 'Giza',
      'الإسماعيلية': 'Ismailia',
      'القليوبية': 'Qalyubia',
      'كفر الشيخ': 'Kafr El Sheikh',
      'الأقصر': 'Luxor',
      'مطروح': 'Matrouh',
      'المنيا': 'Minya',
      'المنوفية': 'Monufia',
      'قنا': 'Qena',
      'شمال سيناء': 'North Sinai',
      'بورسعيد': 'Port Said',
      'قنا': 'Qena',
      'الشرقية': 'Sharqia',
      'سوهاج': 'Sohag',
      'جنوب سيناء': 'South Sinai',
      'السويس': 'Suez',
      'الوادي الجديد': 'New Valley',
    };

    expect(governorates, hasLength(27));
    for (final entry in governorates.entries) {
      expect(enStrings[entry.key], entry.value,
          reason: '${entry.key} لازم يبقى له نفس الاسم الإنجليزي في القاموس');
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(enStrings[entry.key]!), isFalse,
          reason: 'اسم المحافظة بالإنجليزي فقط: ${entry.key}');
    }
  });
}
