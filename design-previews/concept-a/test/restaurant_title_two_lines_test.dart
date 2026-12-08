import 'dart:io';

import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

Future<void> _fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/home/sandbox/fl/flutter';
  final f = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (f.existsSync()) {
    final icons = FontLoader('MaterialIcons')
      ..addFont(Future.value(ByteData.view(f.readAsBytesSync().buffer)));
    await icons.load();
  }
}

const _name = 'الإيمان للمخبوزات الفلاحي والاكل البيتي';

Widget _page() => MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo', useMaterial3: true),
    debugShowCheckedModeBanner: false,
    home: Directionality(
        textDirection: TextDirection.rtl,
        child: RestaurantPage(
            cart: CartModel(),
            restaurant: const Restaurant(_name, 'مخبوزات', 'مركز الرياض',
                'شارع الجمهورية', 5, Icons.bakery_dining, Color(0xFF1B2A4A),
                Color(0xFF2E4A7D), id: 7))));

// عنوان المحل في الشريط العلوي: سطرين كحد أقصى، والنقط على آخر سطر بس —
// «الإيمان للمخبوزات الفلاحي والاكل البيتي» كان بيطلع «…» على 430.
void main() {
  setUpAll(_fonts);
  tearDown(() => RestaurantPage.debugMenuLoader = null);

  testWidgets('اسم المحل الطويل بيدخل في سطرين من غير نقط', (t) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    live.active = true;
    live.activeRegion = const Region(3, 'مركز الرياض', level: 2);
    RestaurantPage.debugMenuLoader = (id, {categoryId, q = ''}) async {
      final cats = [
        api.MenuCategory(29, 'قسم الفطير', null, 1),
        api.MenuCategory(30, 'المشروبات', null, 2),
        api.MenuCategory(31, 'الحلويات', null, 3),
      ];
      final all = [
        MenuItem('فطيرة صغيرة سمنة بلدي', 'فطير بلدي بالسمنة الطبيعية', 25,
            Icons.lunch_dining, const Color(0xFFFFE0B2), const Color(0xFFFFB74D),
            id: 1, categoryId: 29),
        MenuItem('فطيرة وسط سمنة بلدي', 'حجم وسط', 40, Icons.lunch_dining,
            const Color(0xFFFFE0B2), const Color(0xFFFFB74D), id: 2, categoryId: 29),
        MenuItem('رقاق طويل', 'رقاق بلدي طويل', 30, Icons.bakery_dining,
            const Color(0xFFFFE0B2), const Color(0xFFFFB74D), id: 3, categoryId: 29),
        MenuItem('شاي بالنعناع', 'كوباية شاي', 10, Icons.local_cafe,
            const Color(0xFFD7CCC8), const Color(0xFFBCAAA4), id: 4, categoryId: 30),
      ];
      final items = categoryId == null
          ? all
          : all.where((m) => m.categoryId == categoryId).toList();
      return (categories: cats, items: items);
    };
    await t.pumpWidget(_page());
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    final title = t.widget<Text>(find.text(_name).first);
    expect(title.maxLines, 2);
    expect(title.overflow, TextOverflow.ellipsis);
    final box = t.getRect(find.text(_name).first);
    expect(box.height, lessThan(60), reason: 'الشريط العلوي ارتفاعه 56');
    final rp = t.renderObject<RenderParagraph>(find.text(_name).first);
    expect(rp.didExceedMaxLines, isFalse,
        reason: 'الاسم لازم يدخل في سطرين من غير نقط');
  });
}
