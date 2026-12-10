// الردود بترجّع اللغتين، والتطبيق بيختار وقت العرض (10 ديسمبر 2026):
//   - تغيير اللغة يعيد رسم الاسم من نفس البيانات، من غير أي طلب سيرفر.
//   - أي اسم ناقص ترجمته يفضل عربي (الأصل) مش إنجليزي.
//   - الردود القديمة اللي فيها name بس لسه شغالة (fallback).
// flutter test test/lang_bilingual_names_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Map<String, dynamic> shopJson({String? nameEn = 'Al Sham Restaurant'}) => {
      'id': 7,
      'name_ar': 'مطعم الشام',
      'name_en': nameEn,
      'name': nameEn ?? 'مطعم الشام', // اللي السيرفر بيبعته متحلّل حسب X-Lang
      'type_name': 'Restaurant',
      'type_name_ar': 'مطاعم',
      'type_name_en': 'Restaurant',
      'region_name': 'El Riyadh',
      'region_name_ar': 'الرياض',
      'region_name_en': 'El Riyadh',
      'address': 'شارع ١',
      'is_open': true,
      'item_count': 12,
    };

void main() {
  tearDown(() => api.LaqinoApi.lang = null);

  test('المحل: العربي في وضع العربي والإنجليزي في وضع الإنجليزي', () {
    final s = api.Shop.fromJson(shopJson());
    api.LaqinoApi.lang = 'ar';
    expect(s.name, 'مطعم الشام');
    expect(s.typeName, 'مطاعم');
    expect(s.regionName, 'الرياض');
    api.LaqinoApi.lang = 'en';
    expect(s.name, 'Al Sham Restaurant');
    expect(s.typeName, 'Restaurant');
    expect(s.regionName, 'El Riyadh');
  });

  test('نفس الأوبجكت بيتغير من غير أي طلب: مفيش داتا جديدة مطلوبة', () {
    final s = api.Shop.fromJson(shopJson());
    api.LaqinoApi.lang = 'ar';
    final ar = s.name;
    api.LaqinoApi.lang = 'en';
    final en = s.name;
    api.LaqinoApi.lang = 'ar';
    expect(ar, 'مطعم الشام');
    expect(en, 'Al Sham Restaurant');
    expect(s.name, ar, reason: 'الرجوع للعربي من نفس الأوبجكت');
  });

  test('اسم ناقص ترجمته يفضل عربي في وضع الإنجليزي', () {
    api.LaqinoApi.lang = 'en';
    final s = api.Shop.fromJson(shopJson(nameEn: null));
    expect(s.name, 'مطعم الشام');
  });

  test('رد قديم فيه name بس (بلا name_ar/name_en) لسه شغال', () {
    final old = api.Shop.fromJson({'id': 3, 'name': 'مطعم قديم', 'type_name': 'Restaurant', 'region_name': 'الرياض', 'address': 'ش', 'is_open': true, 'item_count': 1});
    api.LaqinoApi.lang = 'ar';
    expect(old.name, 'مطعم قديم');
    api.LaqinoApi.lang = 'en';
    expect(old.name, 'مطعم قديم', reason: 'مفيش ترجمة في الرد القديم، فالعربي هو اللي بيفضل');
  });

  test('الصنف: الإنجليزي في وضع الإنجليزي والعربي لو مفيش ترجمة', () {
    final it = api.MenuItem.fromJson({'id': 1, 'name_ar': 'سندوتش فول', 'name_en': 'Fava sandwich', 'name': 'Fava sandwich', 'price': 20, 'image_ids': []});
    api.LaqinoApi.lang = 'en';
    expect(it.name, 'Fava sandwich');
    api.LaqinoApi.lang = 'ar';
    expect(it.name, 'سندوتش فول');
    final noEn = api.MenuItem.fromJson({'id': 2, 'name_ar': 'سندوتش طعمية', 'name': 'سندوتش طعمية', 'price': 15, 'image_ids': []});
    api.LaqinoApi.lang = 'en';
    expect(noEn.name, 'سندوتش طعمية');
  });

  test('قسم المنيو: العربي هو الأصل لو مفيش إنجليزي', () {
    final c = api.MenuCategory.fromJson({'id': 5, 'name_ar': 'سندوتشات الفول', 'name_en': null, 'sort': 1});
    api.LaqinoApi.lang = 'en';
    expect(c.name, 'سندوتشات الفول');
    final c2 = api.MenuCategory.fromJson({'id': 6, 'name_ar': 'مشروبات', 'name_en': 'Drinks', 'sort': 2});
    api.LaqinoApi.lang = 'en';
    expect(c2.name, 'Drinks');
    api.LaqinoApi.lang = 'ar';
    expect(c2.name, 'مشروبات');
  });
}
