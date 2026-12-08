// عقد أقسام الصيدلية بين السيرفر والتطبيق (8 ديسمبر 2026):
// الرد فيه categories: [{id, name, icon, image_file_id}] مرتبة بالـsort،
// والتطبيق يرسم صورة القسم لو موجودة، وأيقونته لو مفيش، ومحلي كآخر fallback.
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Map _item(int id, int catId, String cat) =>
    {'id': id, 'category_id': catId, 'category': cat, 'title': 'x$id', 'price': 10};

void main() {
  setUp(() {
    live.client = api.LaqinoApi(base: 'https://laqino.test');
  });

  test('الترتيب من السيرفر (sort) مش من ترتيب المنتجات', () {
    final page = {
      'categories': [
        {'id': 12, 'name': 'مستلزمات طبية', 'icon': 'equipment', 'image_file_id': null},
        {'id': 9, 'name': 'مستحضرات تجميل', 'icon': 'cosmetics', 'image_file_id': 77},
      ]
    };
    final items = [
      _item(1, 9, 'مستحضرات تجميل'),
      _item(2, 12, 'مستلزمات طبية'),
      _item(3, 12, 'مستلزمات طبية'),
    ];
    final secs = buildPharmacySections(page, items);
    expect(secs.map((s) => s.name).toList(), ['مستلزمات طبية', 'مستحضرات تجميل']);
    expect(secs.first.count, 2);
    expect(secs.last.count, 1);
  });

  test('أيقونة السيرفر بتتفسر من الـslug، والمجهول بيرجع للمحلي', () {
    final page = {
      'categories': [
        {'id': 1, 'name': 'أدوية', 'icon': 'medication'},
        {'id': 2, 'name': 'شيء غريب', 'icon': 'nonsense-slug'},
        {'id': 3, 'name': 'عناية بالبشرة', 'icon': ''},
      ]
    };
    final items = [_item(1, 1, 'أدوية'), _item(2, 2, 'شيء غريب'), _item(3, 3, 'عناية بالبشرة')];
    final secs = buildPharmacySections(page, items);
    expect(secs[0].icon, Icons.medication_outlined);
    expect(secs[1].icon, Icons.category_outlined, reason: 'slug مجهول → الافتراضية');
    expect(secs[2].icon, Icons.spa_outlined, reason: 'اسم فيه «بشرة» → mapping محلي');
  });

  test('صورة القسم بتتبني على مسار السيرفر، ومن غير صورة بتبقى null', () {
    final page = {
      'categories': [
        {'id': 9, 'name': 'مستحضرات تجميل', 'icon': 'cosmetics', 'image_file_id': 77},
        {'id': 12, 'name': 'مستلزمات طبية', 'icon': 'equipment'},
      ]
    };
    final items = [_item(1, 9, 'مستحضرات تجميل'), _item(2, 12, 'مستلزمات طبية')];
    final secs = buildPharmacySections(page, items);
    expect(secs[0].imageUrl,
        'https://laqino.test/api/medical/categories/9/image/77');
    expect(secs[1].imageUrl, isNull);
  });

  test('القسم الفاضي مش بيظهر', () {
    final page = {
      'categories': [
        {'id': 1, 'name': 'أدوية', 'icon': 'medication'},
        {'id': 2, 'name': 'فيتامينات', 'icon': 'vitamins'},
      ]
    };
    final secs = buildPharmacySections(page, [_item(1, 1, 'أدوية')]);
    expect(secs.length, 1);
    expect(secs.single.name, 'أدوية');
  });

  test('سيرفر قديم من غير categories: بيجمّع من تصنيف المنتجات (fallback)', () {
    final items = [
      _item(1, 0, 'أدوية'),
      _item(2, 0, 'أدوية'),
      _item(3, 0, 'تجميل'),
    ];
    final secs = buildPharmacySections({'items': items}, items);
    expect(secs.length, 2);
    expect(secs.first.name, 'أدوية');
    expect(secs.first.count, 2);
    expect(secs.first.imageUrl, isNull);
  });

  test('العدّاد بياخد من endpoint الأقسام (كل المنشور) مش من الصفحة المحمّلة', () {
    final page = {
      'categories': [
        {'id': 29, 'name': 'قسم الفطير', 'icon': 'medication'},
        {'id': 30, 'name': 'مشروبات', 'icon': 'vitamins'},
      ]
    };
    // الصفحة فيها صنف واحد بس من القسم 29 (باقي المنتجات في صفحات تانية)
    final items = [
      {'id': 1, 'category_id': 29, 'category': 'قسم الفطير'}
    ];
    final withCounts = buildPharmacySections(page, items, categoryCounts: {29: 340, 30: 5});
    expect(withCounts.firstWhere((s) => s.id == 29).count, 340,
        reason: 'العدّاد من الـendpoint مش من الصفحة');
    expect(withCounts.firstWhere((s) => s.id == 30).count, 5,
        reason: 'قسم مالوش أصناف في الصفحة لسه بيبان بعدده الحقيقي');
    // سيرفر قديم (مفيش عدّاد): بيرجع للعدّ من الصفحة زي الأول
    final without = buildPharmacySections(page, items);
    expect(without.single.count, 1);
    // قسم عدده صفر بيتشال
    final zero = buildPharmacySections(page, items, categoryCounts: {29: 340, 30: 0});
    expect(zero.any((s) => s.id == 30), isFalse, reason: 'القسم الفاضي مش بيظهر');
  });
}
