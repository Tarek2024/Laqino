// الفلتر بالقسم لازم يمشي بالـid مش بالاسم: الشريحة بتعرض الاسم العربي
// والمنتج جاي من السيرفر باسم إنجليزي (COALESCE(name_en,name_ar)) — المقارنة بالاسم
// كانت بتطلع صفر نتايج. وكمان الضغط على قسم لازم يعيد الجلب بـcategory_id.
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class _Cat extends api.LaqinoApi {
  _Cat() : super(base: 'https://laqino.test');
  final List<int?> calls = [];
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async {
    calls.add(categoryId);
    final all = <Map>[
      {'id': 1, 'category_id': 9, 'category': 'Cosmetics', 'title': 'كريم', 'price': 10},
      {'id': 2, 'category_id': 12, 'category': 'Medical supplies', 'title': 'شاش', 'price': 5},
    ];
    final items = categoryId == null
        ? all
        : all.where((x) => x['category_id'] == categoryId).toList();
    return {
      'id': id,
      'name_ar': 'صيدلية',
      'region_name': 'الجيزة',
      'address': 'شارع',
      'items': items,
      'total': items.length
    };
  }

  @override
  Future<List> pharmacyCategoryCounts(int id) async => <dynamic>[
        {'category_id': 12, 'name_ar': 'مستلزمات طبية', 'name_en': 'Medical supplies', 'count': 3},
        {'category_id': 9, 'name_ar': 'مستحضرات تجميل', 'name_en': 'Cosmetics', 'count': 1},
      ];
}

void main() {
  late _Cat client;
  setUp(() {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    client = _Cat();
    live.client = client;
  });
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('الضغط على قسم بيجلب بـcategory_id والفلتر بالـid مش بالاسم', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: LivePharmacyPage(pharmacyId: 5, name: 'صيدلية')));
    await t.pumpAndSettle();
    expect(client.calls.last, isNull); // أول نداء بلا قسم
    expect(find.text('شاش'), findsOneWidget);
    expect(find.text('كريم'), findsOneWidget);

    await t.tap(find.byKey(const Key('ph_cat_مستلزمات طبية')));
    await t.pumpAndSettle();

    expect(client.calls.last, 12); // النداء الجاي فيه القسم
    expect(find.text('شاش'), findsOneWidget); // منتجات القسم ظاهرة
    expect(find.text('كريم'), findsNothing); // ومنتجات قسم تاني مش ظاهرة
    expect(find.text('مفيش منتجات في القسم ده'), findsNothing);
  });

  testWidgets('قسم فاضي: رسالة مختلفة عن الصيدلية الفاضية', (t) async {
    final c2 = _Cat();
    live.client = _EmptySection(c2);
    await t.pumpWidget(const MaterialApp(
        home: LivePharmacyPage(pharmacyId: 6, name: 'صيدلية')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ph_cat_مستلزمات طبية')));
    await t.pumpAndSettle();
    expect(find.text('مفيش منتجات في القسم ده'), findsOneWidget);
    expect(find.text('مفيش منتجات منشورة للصيدلية دي دلوقتي'), findsNothing);
  });
}

class _EmptySection extends _Cat {
  _EmptySection(this._inner);
  final _Cat _inner;
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async {
    final m = await _inner.pharmacyPage(id, limit: limit, offset: offset, categoryId: categoryId);
    if (categoryId != null) return {...m, 'items': <dynamic>[], 'total': 0};
    return m;
  }
}
