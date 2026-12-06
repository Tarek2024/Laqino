// صور شرائط الرئيسية: كارت الشريط بيعرض الصورة قبل الضغط (مطاعم/سوق/صيدليات)،
// مع fallback للأيقونة لما مفيش صورة، والضغطة تفتح صفحة العنصر نفسه.
//   API_URL=http://127.0.0.1:8099 flutter test test/strip_images_ui_test.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/screens/restaurants.dart';

// PNG حقيقي 8×8 (كحلي) — السيرفر بيرفض الملفات التالفة.
const _pngB64 =
    'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEUlEQVR4nGPgkTLAihiGlgQAXkAVgbDlmnEAAAAASUVORK5CYII=';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('شرائط الرئيسية: الصورة بتظهر على الكارت + الضغطة تفتح الصفحة', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final sellerPhone = '0118${(stamp % 10000000).toString().padLeft(7, '0')}';
    final adm = api.LaqinoApi(base: url);
    final seller = api.LaqinoApi(base: url);
    final cust = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await adm.login('01000000001', 'adminpass1');
      // أقسام الرئيسية ظاهرة (السوق بالذات).
      try {
        await adm.raw('POST', '/home-sections', {
          'sections': [
            {'key': 'dlv', 'name': 'x', 'description': 'x', 'visible': true, 'order': 1},
            {'key': 'med', 'name': 'x', 'description': 'x', 'visible': true, 'order': 2},
            {'key': 'souq', 'name': 'x', 'description': 'x', 'visible': true, 'order': 3},
          ],
        });
      } catch (_) {}
      // 1) صيدلية معتمدة ليها لوجو (task/pharmacy-image).
      final fidPh = await adm.uploadFileBase64(_pngB64);
      final pharms = (await adm.raw('GET', '/medical/pharmacies')) as List;
      final pid = (pharms.first['id'] as num).toInt();
      await adm.raw('POST', '/admin/providers/$pid/identity', {'logo_file_id': fidPh});
      // 2) مطعم (محل) ليه غلاف — ربط مباشر في قاعدة الاختبار.
      final fidShop = await adm.uploadFileBase64(_pngB64);
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'update shops set cover_file_id=$fidShop where id=1']);
      // 3) إعلان سوق معتمد ليه صورة.
      await seller.register(sellerPhone, 'بائع الشريط', 'password1');
      await seller.login(sellerPhone, 'password1');
      final fidAd = await seller.uploadMarketImageBase64(_pngB64);
      final cats = (await seller.categories()).where((x) => x.section == 'souq' && x.parentId != null).toList();
      final r = await seller.createListing(
          categoryId: cats.first.id,
          regionId: 3,
          title: 'إعلان شريط $stamp',
          price: 500,
          description: 'وصف',
          imageFileIds: [fidAd]);
      await adm.raw('POST', '/admin/listings/${(r['id'] as num).toInt()}/review', {'status': 'approved'});
      // وضع متصل ببيانات الرئيسية.
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      await live.loadShops();
      await live.loadMarket();
      await live.loadNearbyPharmacies();
    });
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1.0;
    Future<void> settle([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {})))));
    await settle();

    Finder strip(String key) => find.byKey(Key(key));
    Finder imgs(String key) =>
        find.descendant(of: strip(key), matching: find.byKey(const Key('chip_image')));
    Finder chips(String key) =>
        find.descendant(of: strip(key), matching: find.byType(PharmacyChip));

    Future<void> pop() async {
      t.state<NavigatorState>(find.byType(Navigator).first).pop();
      await settle(6);
    }

    // --- شريط المطاعم: صورة الغلاف على الكارت + الضغطة تفتح صفحة المطعم.
    await t.scrollUntilVisible(strip('home_strip_restaurants'), 300,
        scrollable: find.byType(Scrollable).first);
    await settle(4);
    expect(imgs('home_strip_restaurants'), findsWidgets,
        reason: 'كارت المطعم في الشريط بيعرض صورة الغلاف');
    await t.tap(chips('home_strip_restaurants').first);
    await settle(6);
    expect(find.byType(RestaurantPage), findsOneWidget,
        reason: 'الضغطة على كارت المطعم تفتح صفحة المطعم');
    await pop();

    // --- شريط السوق: صورة الإعلان على الكارت + الضغطة تفتح صفحة الإعلان.
    await t.scrollUntilVisible(strip('home_strip_market'), 300,
        scrollable: find.byType(Scrollable).first);
    await settle(4);
    expect(imgs('home_strip_market'), findsWidgets,
        reason: 'كارت الإعلان في الشريط بيعرض صورة الإعلان');
    await t.tap(chips('home_strip_market').first);
    await settle(6);
    expect(find.byType(ProductPage), findsOneWidget,
        reason: 'الضغطة على كارت الإعلان تفتح صفحة الإعلان نفسها');
    await pop();

    // --- شريط الصيدليات: اللوجو على الكارت + الضغطة تفتح صفحة الصيدلية.
    await t.scrollUntilVisible(strip('home_strip_pharmacies'), 300,
        scrollable: find.byType(Scrollable).first);
    await settle(4);
    expect(imgs('home_strip_pharmacies'), findsWidgets,
        reason: 'كارت الصيدلية في الشريط بيعرض اللوجو');
    await t.tap(chips('home_strip_pharmacies').first);
    await settle(8);
    expect(find.byType(LivePharmacyPage), findsOneWidget,
        reason: 'الضغطة على كارت الصيدلية تفتح صفحة الصيدلية');
    expect(find.byKey(const Key('pharmacy_page_logo')), findsOneWidget,
        reason: 'صفحة الصيدلية بتعرض اللوجو في الهيدر');
  });
}
