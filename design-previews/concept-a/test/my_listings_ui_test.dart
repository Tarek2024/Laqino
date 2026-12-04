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
    if (url == null) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    final adm = api.LaqinoApi(base: url);
    late int lid;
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
      await c.login('01199200001', 'password1');
      final r = await c.createListing(categoryId: sub.first.id, regionId: 3, title: 'إعلان للاختبار', price: 100, description: 'وصف قديم');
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
    expect(find.text('إعلان للاختبار'), findsOneWidget);
    // تعديل
    await t.tap(find.byKey(Key('ml_edit_$lid')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byKey(const Key('ml_title')), 'عنوان معدّل');
    await t.tap(find.byKey(const Key('ml_save')));
    await settle();
    await t.runAsync(() async {
      final d = await c.listingDetail(lid);
      expect(d['title'], 'عنوان معدّل');
      expect(d['status'], 'pending');
    });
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
