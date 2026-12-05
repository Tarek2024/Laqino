// Group 9b: my listings page: status, edit, contact mode, delete (real server).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/my_listings_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('إعلاناتي: حالة + تعديل + طريقة تواصل + حذف', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    final adm = api.LaqinoApi(base: url);
    late int lid, img1, img2;
    await t.runAsync(() async {
      await adm.login('01000000001', 'adminpass1');
      var cats = await c.categories();
      var sub = cats.where((x) => x.section == 'souq' && x.parentId != null).toList();
      if (sub.isEmpty) {
        final all = await adm.raw('GET', '/categories?section=souq') as List;
        int root;
        if (all.isEmpty) {
          root = 2; // الجذر المزروع (غير مفعّل في قاعدة الاختبار)
          await adm.raw('POST', '/admin/categories/$root', {'is_active': true});
        } else {
          root = ((all.firstWhere((x) => x['parent_id'] == null)) as Map)['id'] as int;
        }
        await adm.raw('POST', '/admin/categories', {'section': 'souq', 'name_ar': 'أغراض اختبار', 'slug': 'mlt${DateTime.now().millisecondsSinceEpoch}', 'parent_id': root, 'is_active': true});
        cats = await c.categories();
        sub = cats.where((x) => x.section == 'souq' && x.parentId != null).toList();
      }
      // حقل سعر + حقل اختيار على التصنيف (لو مش موجودين) عشان نختبر الحقول الديناميكية
      for (final f in [
        {'key': 'price', 'label_ar': 'السعر', 'type': 'price', 'required': 1},
        {'key': 'brand', 'label_ar': 'الماركة', 'type': 'text', 'required': 0},
      ]) {
        try { await adm.raw('POST', '/admin/categories/${sub.first.id}/fields', f); } catch (_) {}
      }
      await c.login('01199200001', 'password1');
      // صورتين PNG صغيرتين للاختبار (الترتيب: الأولى رئيسية)
      const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
      img1 = await c.uploadMarketImageBase64(png);
      img2 = await c.uploadMarketImageBase64(png + '');
      final r = await c.createListing(categoryId: sub.first.id, regionId: 3, title: 'إعلان للاختبار', price: 100, description: 'وصف قديم', imageFileIds: [img1, img2]);
      lid = (r['id'] as num).toInt();
      expect((await c.myListings()).whereType<Map>().any((x) => x['id'] == lid), isTrue);
    });
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: const MyListingsPage())));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    expect(find.byKey(Key('ml_row_$lid')), findsOneWidget);
    expect(find.text('إعلان للاختبار'), findsWidgets);
    // تعديل كامل (شاشة التعديل الجديدة)
    await t.tap(find.byKey(Key('ml_edit_$lid')));
    for (var i = 0; i < 6; i++) { await settle(); }
    await t.pump(const Duration(seconds: 1));
    debugPrint('TEXTS: ${t.widgetList<Text>(find.byType(Text)).map((x) => x.data).take(15).toList()}');
    expect(find.byKey(const Key('edl_notice')), findsOneWidget, reason: 'تنبيه إن التعديل بيرجع للمراجعة');
    expect(find.byKey(const Key('edl_main_badge')), findsOneWidget);
    await t.enterText(find.byKey(const Key('edl_title')), 'عنوان معدّل');
    await t.enterText(find.byKey(const Key('edl_desc')), 'وصف جديد بعد التعديل');
    await t.ensureVisible(find.byKey(const Key('edl_f_price')));
    await t.enterText(find.byKey(const Key('edl_f_price')), '250');
    await t.ensureVisible(find.byKey(const Key('edl_cond_used')));
    await t.tap(find.byKey(const Key('edl_cond_used')));
    await t.tap(find.byKey(const Key('edl_neg')));
    await t.pump();
    await t.ensureVisible(find.byKey(const Key('edl_img_main_1')));
    await t.tap(find.byKey(const Key('edl_img_main_1')));
    await t.pump();
    await t.ensureVisible(find.text('احفظ وابعت للمراجعة'));
    await t.tap(find.text('احفظ وابعت للمراجعة'));
    await settle();
    await settle();
    await t.runAsync(() async {
      final d = await c.listingDetail(lid);
      expect(d['title'], 'عنوان معدّل');
      expect(d['description'], 'وصف جديد بعد التعديل');
      expect((d['price'] as num).toInt(), 250, reason: 'السعر بيتحسب من حقول التصنيف');
      expect(d['condition'], 'used');
      expect(d['negotiable'] == 1 || d['negotiable'] == true, isTrue);
      expect(d['status'], 'pending', reason: 'أي تعديل بيرجّع الإعلان للمراجعة');
      expect((d['images'] as List).map((x) => (x as num).toInt()).toList(), [img2, img1], reason: '★ رئيسية: الصورة التانية بقت الأولى');
      expect(((d['region'] as List).last as Map)['id'], 3, reason: 'المنطقة ما اتغيرتش');
    });
    expect(find.text('قيد المراجعة'), findsWidgets);
    // طريقة التواصل
    await t.tap(find.byKey(Key('ml_modebtn_$lid')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('ml_mode_chat')));
    await settle();
    await t.runAsync(() async {
      expect((await c.listingDetail(lid))['contact_mode'], 'chat');
    });
    // حذف
    await t.tap(find.byKey(Key('ml_del_$lid')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('ml_confirm_delete')));
    await settle();
    expect(find.byKey(Key('ml_row_$lid')), findsNothing);
    await t.runAsync(() async {
      expect((await c.myListings()).whereType<Map>().any((x) => x['id'] == lid), isFalse);
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 20));
  });
}
