// English mode must show English entity names when the server sends one, and
// fall back to the Arabic name (never blank) when it does not. Arabic mode must
// never show an English name.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.ar);
  });

  test('English uses name_en, then name, then the Arabic name', () async {
    await AppSettings.instance.setLang(AppLang.en);
    expect(entityName({'name_ar': 'صيدلية النور', 'name_en': 'Al Noor Pharmacy'}),
        'Al Noor Pharmacy');
    expect(entityName({'name_ar': 'صيدلية النور', 'name': 'Al Noor'}),
        'Al Noor');
    expect(entityName({'name_ar': 'صيدلية النور'}), 'صيدلية النور');
    expect(entityName({'name_ar': 'صيدلية', 'name_en': '   '}), 'صيدلية');
    expect(entityName({}), '');
  });

  test('English uses title_en for products and listings', () async {
    await AppSettings.instance.setLang(AppLang.en);
    expect(entityTitle({'title': 'بنادول 500', 'title_en': 'Panadol 500'}),
        'Panadol 500');
    expect(entityTitle({'title': 'بنادول 500'}), 'بنادول 500');
    // عنوان إنجليزي لوحده (مفيش title عربي) بيتعرض، مش سطر فاضي
    expect(entityTitle({'title_en': 'Panadol 500'}), 'Panadol 500');
  });

  test('Arabic mode ignores the English names', () async {
    expect(entityName({'name_ar': 'صيدلية النور', 'name_en': 'Al Noor Pharmacy'}),
        'صيدلية النور');
    expect(entityTitle({'title': 'بنادول 500', 'title_en': 'Panadol 500'}),
        'بنادول 500');
  });
}
