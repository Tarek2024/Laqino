// السوق = الإعلانات فقط: مفيش مطاعم/متاجر/محلات جواه، البحث شغال، إعلاناتي بتفتح.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/my_listings_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('تاب السوق: إعلانات فقط + بحث + إعلاناتي', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      final adm = api.LaqinoApi(base: url);
      await adm.login('01000000001', 'adminpass1');
      try { await adm.raw('POST', '/admin/listings/2/review', {'status': 'approved'}); } catch (_) {}
      await c.login('01199200001', 'password1');
      live.client = c;
      live.active = true;
      await live.loadMarket();
    });
    t.view.physicalSize = const Size(430, 2400);
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: MarketTab(cart: CartModel())))));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(find.text('السوق'), findsOneWidget);
    expect(find.text('المحلات'), findsNothing);
    expect(find.text('مطاعم'), findsNothing);
    expect(find.text('متاجر'), findsNothing);
    expect(find.textContaining('ماركت'), findsNothing);
    expect(find.byKey(const Key('market_search')), findsOneWidget);
    expect(find.text('أضف إعلان جديد'), findsOneWidget);
    // بحث: كلمة مفيش لها نتيجة بتفضّي القائمة
    final before = marketAds.length;
    if (before > 0) {
      await t.enterText(find.byKey(const Key('market_search')), 'zzzxxqq');
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(marketAds.first.title), findsNothing);
      await t.enterText(find.byKey(const Key('market_search')), marketAds.first.title);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text(marketAds.first.title), findsWidgets);
    }
    await t.tap(find.byKey(const Key('market_my_listings')));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(MyListingsPage), findsOneWidget);
    expect(before, greaterThan(0), reason: 'لازم يبقى فيه إعلان معتمد عشان البحث يتجرب');
    for (var i = 0; i < 6; i++) { await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300))); await t.pump(const Duration(seconds: 1)); }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
