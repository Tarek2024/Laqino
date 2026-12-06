// دفعة السوق: مفضلتي (بالـid) + مشاركة واتساب + كارت الإعلان في الرسائل.
//   API_URL=http://127.0.0.1:8099 flutter test test/market_batch_ui_test.dart
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/chat_thread.dart';
import 'package:concept_a/screens/favorites.dart';
import 'package:concept_a/screens/market.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _FakeLauncher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  final List<(String, PreferredLaunchMode)> launched = [];
  int canLaunchCalls = 0;
  @override
  Widget Function(LinkInfo)? get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async { canLaunchCalls++; return false; }
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async { launched.add((url, options.mode)); return true; }
}

Widget wrap(Widget w) => MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: w));

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('مفضلتي + مشاركة + كارت الإعلان في الرسائل', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final fake = _FakeLauncher();
    UrlLauncherPlatform.instance = fake;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final sellerPhone = '0119${(stamp % 10000000).toString().padLeft(7, '0')}';
    final adm = api.LaqinoApi(base: url);
    final seller = api.LaqinoApi(base: url);
    final buyer = api.LaqinoApi(base: url);
    late int a, b;
    final title = 'ساعة دورة ${stamp % 100000}';
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await adm.login('01000000001', 'adminpass1');
      await seller.register(sellerPhone, 'بائع الدورة', 'password1');
      await seller.login(sellerPhone, 'password1');
      final cats = (await seller.categories()).where((x) => x.section == 'souq' && x.parentId != null).toList();
      try { await adm.raw('POST', '/admin/categories/${cats.first.id}/fields', {'key': 'price', 'label_ar': 'السعر', 'type': 'price', 'required': 1}); } catch (_) {}
      Future<int> mk() async {
        final r = await seller.createListing(categoryId: cats.first.id, regionId: 3, title: title, price: 25000, description: 'وصف');
        final id = (r['id'] as num).toInt();
        await adm.raw('POST', '/admin/listings/$id/review', {'status': 'approved'});
        return id;
      }
      a = await mk();
      b = await mk();
      await buyer.login('01199200001', 'password1');
      for (final x in (await buyer.myFavorites()).whereType<Map>()) { await buyer.listingFavorite((x['id'] as num).toInt(), false); }
    });
    live.client = buyer;
    live.active = true;
    favoriteIds.value = {};
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    Future<void> settle([int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    MarketAd ad(int id) => MarketAd(title, 'ساعات', 25000, '', Icons.sell_outlined, Colors.blue, Colors.blue, listingId: id, seller: 'بائع الدورة');

    // --- التفاصيل: القلب بيشتغل on/off والمقارنة بالـid مش بالعنوان
    await t.pumpWidget(wrap(ProductPage(ad: ad(a))));
    await settle();
    await t.scrollUntilVisible(find.byKey(const Key('detail_fav')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byIcon(Icons.favorite), findsNothing);
    await t.tap(find.byKey(const Key('detail_fav')));
    await settle();
    await t.runAsync(() async => expect((await buyer.myFavorites()).whereType<Map>().map((x) => x['id']).toList(), [a], reason: 'إضافة'));
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    await t.tap(find.byKey(const Key('detail_fav')));
    await settle();
    await t.runAsync(() async => expect((await buyer.myFavorites()), isEmpty, reason: 'التاني بيشيلها (toggle)'));
    expect(find.byIcon(Icons.favorite), findsNothing);
    // نفس العنوان لإعلان تاني: المفضلة بالـid
    await t.runAsync(() async => await buyer.listingFavorite(a, true));
    favoriteIds.value = {a};
    await t.pumpWidget(wrap(ProductPage(ad: ad(b))));
    await settle();
    await t.scrollUntilVisible(find.byKey(const Key('detail_fav')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byIcon(Icons.favorite), findsNothing, reason: 'إعلان b نفس عنوان a بس مش مفضل');

    // --- مشاركة واتساب
    await t.tap(find.byKey(const Key('detail_share')));
    await settle(2);
    expect(fake.launched.length, 1);
    final u = Uri.parse(fake.launched.single.$1);
    expect('${u.scheme}://${u.host}${u.path}', 'https://wa.me/');
    expect(u.queryParameters['text'], 'شوف الإعلان ده على سوق لاقينو:\n$title\n٢٥٬٠٠٠ ج\nhttps://laqino.tech/share/listing/$b');
    expect(fake.launched.single.$2, PreferredLaunchMode.externalApplication);
    expect(fake.canLaunchCalls, 0, reason: 'من غير canLaunchUrl');

    // --- مفضلتي
    await t.pumpWidget(wrap(const FavoritesScreen()));
    await settle();
    expect(find.byKey(Key('fav_row_$a')), findsOneWidget);
    expect(find.byKey(Key('fav_row_$b')), findsNothing);
    await t.tap(find.byKey(Key('fav_rm_$a')));
    await settle();
    await t.runAsync(() async => expect(await buyer.myFavorites(), isEmpty));
    expect(find.text('لا توجد إعلانات في المفضلة بعد'), findsOneWidget);

    // --- الرسائل: كارت الإعلان + بخصوص + فتح التفاصيل
    late int sid;
    await t.runAsync(() async {
      try { sid = await buyer.openListingChat(a); } catch (_) { sid = await buyer.openListingChat(a); }  // الاتصال بيتقفل أحيانًا مرة (سيرفر الاختبار)
      await buyer.sendChatMessage(sid, 'السلام عليكم، لسه متاحة؟');
    });
    final th = ChatThread(id: 's$sid', listingTitle: title, listingPrice: 0, sellerName: 'بائع الدورة')..serverId = sid;
    expect(th, isNotNull);
    await t.pumpWidget(wrap(ChatThreadScreen(thread: th!)));
    await settle(10);
    expect(find.text('بخصوص: $title'), findsOneWidget);
    expect(find.text('25,000 ج'), findsWidgets, reason: 'السعر الحقيقي مش 0');
    expect(find.byKey(const Key('thread_listing_status')), findsOneWidget);
    expect(find.text('متاح'), findsOneWidget);
    await t.tap(find.byKey(const Key('thread_header')));
    await settle(4);
    expect(find.byType(ProductPage), findsOneWidget, reason: 'الضغط على «بخصوص» بيفتح الإعلان');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 6));
  });
}
