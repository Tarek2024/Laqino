// دورة صنف محل جديد من غير أقسام (بلاغ: صاحب مطعم مش بيعرف يضيف).
//   API_URL=http://127.0.0.1:8099 flutter test test/shop_item_cycle_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/shop_dashboard.dart';

Future<dynamic> raw(String url, String m, String p, {String? token, Map? body}) async {
  final c = HttpClient();
  final req = await c.openUrl(m, Uri.parse('$url/api$p'));
  req.headers.set('Content-Type', 'application/json');
  if (token != null) req.headers.set('Authorization', 'Bearer $token');
  if (body != null) {
    final b = utf8.encode(jsonEncode(body));
    req.contentLength = b.length;
    req.add(b);
  }
  final res = await req.close();
  final txt = await res.transform(utf8.decoder).join();
  c.close();
  if (res.statusCode >= 400) throw StateError('$m $p -> ${res.statusCode}: $txt');
  return txt.trim().isEmpty ? null : jsonDecode(txt);
}

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('محل جديد من غير أقسام: إضافة صنف من الزر العلوي، ظهوره، تعديله، وإخفاؤه بزر التوفر', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final phone = '0112${(stamp % 10000000).toString().padLeft(7, '0')}';
    final itemName = 'صنف دورة ${stamp % 100000}';
    late api.LaqinoApi owner;
    late int shopId;
    late String ownerTok;
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      await raw(url, 'POST', '/register', body: {'phone': phone, 'name': 'صاحب مطعم جديد', 'password': 'password1'});
      final lg = await raw(url, 'POST', '/login', body: {'phone': phone, 'password': 'password1'}) as Map;
      ownerTok = lg['token'] as String;
      final app = await raw(url, 'POST', '/shops/apply', token: ownerTok, body: {
        'type_id': 1, 'region_id': 3, 'name_ar': 'مطعم الدورة $stamp', 'address': 'شارع الاختبار 1', 'phone': phone,
      }) as Map;
      shopId = (app['id'] as num).toInt();
      await raw(url, 'POST', '/admin/shops/$shopId/review', token: adm['token'] as String, body: {'status': 'approved'});
      owner = api.LaqinoApi(base: url);
      await owner.login(phone, 'password1');
      live.client = owner;
      live.active = true;
      final cats = await owner.ownerShopCategories(shopId);
      print('NEW SHOP id=$shopId categories=${cats.length}');
      expect(cats, isEmpty);
    });
    t.view.physicalSize = const Size(430, 2600);
    t.view.devicePixelRatio = 1.0;
    Future<void> settle([int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: ShopDashboardScreen())));
    await settle(14);
    await t.tap(find.text('المنيو', skipOffstage: false).first);
    await settle();
    expect(find.byKey(const Key('shop_add_item_top')), findsOneWidget, reason: 'الزر العلوي ظاهر ومفيش أقسام');
    expect(find.text('أضف قسم'), findsWidgets);
    await t.ensureVisible(find.byKey(const Key('shop_add_item_top')));
    await t.tap(find.byKey(const Key('shop_add_item_top')));
    await t.pumpAndSettle();
    // تحقق: اسم من غير سعر
    await t.enterText(find.byKey(const Key('item_name')), itemName);
    await t.tap(find.byKey(const Key('item_save')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('item_error')), findsOneWidget, reason: 'السعر مطلوب');
    await t.enterText(find.byKey(const Key('item_price')), '45.5');
    await t.enterText(find.byKey(const Key('item_desc')), 'وصف الصنف التجريبي');
    await t.tap(find.byKey(const Key('item_save')));
    await settle(14);
    Map? made;
    await t.runAsync(() async {
      final r = await owner.ownerShopItemsFull(shopId);
      print('ITEMS limits max_items=${r['max_items']} max_images=${r['max_images']} require_image=${r['require_image']}');
      made = (r['items'] as List).whereType<Map>().firstWhere((x) => '${x['name_ar']}' == itemName, orElse: () => {});
      print('ADDED $made');
    });
    expect(made, isNotEmpty, reason: 'الصنف اتحفظ على السيرفر');
    expect(made!['category_id'], isNull, reason: 'من غير قسم');
    expect((made!['price'] as num).toDouble(), 45.5);
    expect(made!['description'], 'وصف الصنف التجريبي');
    expect(made!['is_available'] == true || made!['is_available'] == 1, isTrue);
    expect(find.text(itemName), findsWidgets, reason: 'الصنف ظاهر في المنيو');
    // تعديل
    final itemId = (made!['id'] as num).toInt();
    await t.ensureVisible(find.byIcon(Icons.edit_outlined).first);
    await t.tap(find.byIcon(Icons.edit_outlined).first);
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('item_price')), '50');
    await t.tap(find.byKey(const Key('item_available')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('item_save')));
    await settle(14);
    await t.runAsync(() async {
      final r = await owner.ownerShopItemsFull(shopId);
      final x = (r['items'] as List).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == itemId);
      print('EDITED price=${x['price']} is_available=${x['is_available']} desc=${x['description']}');
      expect((x['price'] as num).toDouble(), 50.0);
      expect(x['is_available'] == false || x['is_available'] == 0, isTrue, reason: 'الزر قفل التوفر');
      expect(x['description'], 'وصف الصنف التجريبي');
    });
    // بلاغ A: صنف من غير قسم ← قسم جديد ← «تعديل» لازم يظهر فيه اختيار القسم ويتحفظ
    late int newCat;
    await t.runAsync(() async {
      final r = await owner.ownerShopAddCategory(shopId, 'قسم لاحق');
      newCat = (r['id'] as num).toInt();
    });
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: const Directionality(textDirection: TextDirection.rtl, child: ShopDashboardScreen())));
    await settle(14);
    await t.tap(find.text('المنيو', skipOffstage: false).first);
    await settle();
    await t.ensureVisible(find.byIcon(Icons.edit_outlined).first);
    await t.tap(find.byIcon(Icons.edit_outlined).first);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('item_cat')), findsOneWidget, reason: 'اختيار القسم لازم يظهر في التعديل');
    await t.tap(find.byKey(const Key('item_cat')));
    await t.pumpAndSettle();
    await t.tap(find.text('قسم لاحق').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('item_save')));
    await settle(14);
    await t.runAsync(() async {
      final r = await owner.ownerShopItemsFull(shopId);
      final x = (r['items'] as List).whereType<Map>().firstWhere((x) => (x['id'] as num).toInt() == itemId);
      print('CATEGORY after edit=${x['category_id']}');
      expect((x['category_id'] as num?)?.toInt(), newCat, reason: 'القسم اتحفظ من التعديل');
      expect(x['name_ar'], itemName);
      expect((x['price'] as num).toDouble(), 50.0, reason: 'باقي الحقول ماتغيرتش');
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 25));
  });
}
