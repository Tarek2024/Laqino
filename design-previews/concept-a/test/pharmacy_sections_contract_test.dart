// أقسام الصيدلية في الشاشة (8 ديسمبر 2026): صفحة الصيدلية مش بترجّع categories،
// فالأقسام بتيجي من رد العدّاد الإحصائي (category_id/name_ar/name_en/count).
// قبل الإصلاح كانت بتتبني من أول 50 منتج، فأقسام منتجاتها مش في الصفحة ما كانتش تظهر.
import 'package:concept_a/i18n.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:flutter_test/flutter_test.dart';

Map _item(int id, int catId, String cat) =>
    {'id': id, 'category_id': catId, 'category': cat, 'title': 'x$id', 'price': 10};

void main() {
  setUp(() => AppSettings.instance.resetForTest(lang: AppLang.ar));
  tearDown(() => AppSettings.instance.resetForTest());

  test('الأقسام من رد العدّاد، وكل قسم بعدده الكامل مش عدد الصفحة', () {
    final page = {'items': [_item(1, 9, 'مستحضرات تجميل')], 'total': 1};
    final counts = [
      {'category_id': 12, 'name_ar': 'مستلزمات طبية', 'name_en': 'Medical supplies', 'count': 40},
      {'category_id': 9, 'name_ar': 'مستحضرات تجميل', 'name_en': 'Cosmetics', 'count': 3},
    ];
    final secs = buildPharmacySections(page, (page['items'] as List), categoryRows: counts);
    expect(secs.map((s) => s.id).toList(), [12, 9]); // ترتيب السيرفر (الأكتر منتجات)
    expect(secs.map((s) => s.count).toList(), [40, 3]);
    expect(secs.first.name, 'مستلزمات طبية');
    // قسم منتجاته مش في الصفحة المحمّلة موجود (ده العيب الأصلي)
    expect(secs.any((s) => s.name == 'مستلزمات طبية'), isTrue);
  });

  test('الاسم بيتختار حسب لغة التطبيق', () {
    final counts = [
      {'category_id': 12, 'name_ar': 'مستلزمات طبية', 'name_en': 'Medical supplies', 'count': 5},
    ];
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    expect(buildPharmacySections({}, const [], categoryRows: counts).first.name, 'مستلزمات طبية');
    AppSettings.instance.resetForTest(lang: AppLang.en);
    expect(buildPharmacySections({}, const [], categoryRows: counts).first.name, 'Medical supplies');
  });

  test('قسم عدده صفر مش بيظهر', () {
    final counts = [
      {'category_id': 12, 'name_ar': 'مستلزمات طبية', 'name_en': 'Medical supplies', 'count': 0},
    ];
    expect(buildPharmacySections({}, const [], categoryRows: counts), isEmpty);
  });

  test('سيرفر قديم (بلا عدّاد وبلا categories): مفيش أقسام بـid صفر', () {
    // أقسام من أسماء المنتجات = مفيش id، والضغط عليها كان بيبعت category_id=0
    // (وده عند السيرفر «من غير فلتر») والفلتر المحلي يسيب صفر منتجات →
    // «مفيش منتجات في القسم ده» والصيدلية مليانة. فبنرجّع فاضي: مفيش فلتر.
    final items = [_item(1, 9, 'مستحضرات تجميل'), _item(2, 9, 'مستحضرات تجميل')];
    final secs = buildPharmacySections({'items': items}, items);
    expect(secs, isEmpty);
  });
}
