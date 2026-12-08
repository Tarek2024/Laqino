// قسم الصيدلية من غير id (سيرفر قديم: مفيش categories ولا عدّاد) ما يعملش
// شريحة تضغط عليها فتطلع «مفيش منتجات في القسم ده» والصيدلية مليانة منتجات.
// وكمان عدّاد الأقسام بيتجاب مرة واحدة مش مع كل دوسة قسم.
//   flutter test test/pharmacy_section_fallback_test.dart
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class _OldServer extends api.LaqinoApi {
  _OldServer() : super(base: 'https://laqino.test');
  final List<int?> pageCalls = [];
  int countsCalls = 0;

  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async {
    pageCalls.add(categoryId);
    // بلا مفتاح categories — زي سيرفر قديم
    final all = <Map>[
      {'id': 1, 'category_id': 9, 'category': 'Cosmetics', 'title': 'كريم', 'price': 10},
      {'id': 2, 'category_id': 12, 'category': 'Medical supplies', 'title': 'شاش', 'price': 5},
    ];
    final items = categoryId == null
        ? all
        : all.where((x) => x['category_id'] == categoryId).toList();
    return {'id': id, 'name_ar': 'صيدلية', 'region_name': 'الجيزة', 'address': 'شارع', 'items': items, 'total': items.length};
  }

  @override
  Future<List> pharmacyCategoryCounts(int id) async {
    countsCalls++;
    throw api.ApiError(404, 'غير موجود'); // سيرفر قديم: مفيش endpoint عدّاد
  }
}

class _WithCounts extends _OldServer {
  @override
  Future<List> pharmacyCategoryCounts(int id) async {
    countsCalls++;
    return <dynamic>[
      {'category_id': 12, 'name_ar': 'مستلزمات طبية', 'name_en': 'Medical supplies', 'count': 1},
      {'category_id': 9, 'name_ar': 'مستحضرات تجميل', 'name_en': 'Cosmetics', 'count': 1},
    ];
  }
}

void main() {
  setUp(() => AppSettings.instance.resetForTest(lang: AppLang.ar));
  tearDown(() => AppSettings.instance.resetForTest());

  testWidgets('سيرفر قديم بلا ids: مفيش شرائح أقسام، وكل المنتجات ظاهرة', (t) async {
    final c = _OldServer();
    live.client = c;
    await t.pumpWidget(const MaterialApp(
        home: LivePharmacyPage(pharmacyId: 5, name: 'صيدلية')));
    await t.pumpAndSettle();

    // مفيش شريحة قسم بـid صفر تتضغط
    expect(find.byKey(const Key('ph_cat_all')), findsNothing);
    expect(find.text('تسوق حسب الفئة'), findsNothing);
    // والشاشة مش فاضية: كل منتجات الصيدلية ظاهرة
    expect(find.text('كريم'), findsOneWidget);
    expect(find.text('شاش'), findsOneWidget);
    expect(find.text('مفيش منتجات في القسم ده'), findsNothing);
    // والنداء الأول بلا قسم
    expect(c.pageCalls, [null]);
  });

  testWidgets('عدّاد الأقسام بيتجاب مرة واحدة مش مع كل دوسة قسم', (t) async {
    final c = _WithCounts();
    live.client = c;
    await t.pumpWidget(const MaterialApp(
        home: LivePharmacyPage(pharmacyId: 5, name: 'صيدلية')));
    await t.pumpAndSettle();
    expect(c.countsCalls, 1);

    await t.tap(find.byKey(const Key('ph_cat_مستلزمات طبية')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ph_chip_all')));
    await t.pumpAndSettle();

    // الصفحة اتجابت تاني (من غير قسم) والعدّاد مرة واحدة بس
    expect(c.pageCalls, [null, 12, null]);
    expect(c.countsCalls, 1);
  });
}
