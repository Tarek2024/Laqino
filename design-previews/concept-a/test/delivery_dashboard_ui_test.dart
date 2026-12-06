// Group 11: delivery dashboard (pharmacy + shop owner) vs the real server numbers.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery_dashboard_live.dart';

void main() {
  final url = Platform.environment['API_URL'];
  Future<void> run(WidgetTester t, api.LaqinoApi c, String base, bool shop) async {
    String? csvText, csvPath;
    deliveryExportSink = (p, csv) async { csvPath = p; csvText = csv; };
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => Directory.systemTemp.path);
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 3000);
    t.view.devicePixelRatio = 1.0;
    Map? all;
    await t.runAsync(() async => all = await c.deliveryDashGet(base, 'delivery-dashboard', {'range': 'all'}));
    final items = (all!['items'] as List).whereType<Map>().toList();
    expect(items, isNotEmpty);
    await t.pumpWidget(MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: DeliveryDashboardPage(base: base, shop: shop))));
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    await settle();
    expect(find.byKey(const Key('dd_error')), findsNothing);
    await t.tap(find.byKey(const Key('dd_range_all')));
    await settle();
    final total = (all!['summary'] as Map)['total'];
    expect(find.text('$total'), findsWidgets);
    final id = (items.first['id'] as num).toInt();
    await t.ensureVisible(find.byKey(Key('dd_row_$id')));
    await t.tap(find.byKey(Key('dd_row_$id')));
    await settle();
    expect(find.byKey(Key('dd_detail_$id')), findsOneWidget);
    // بحث برقم عميل (لو الأوردر عليه رقم)
    final ph = items.map((e) => e['pd_cust_phone']).firstWhere((e) => e != null, orElse: () => null);
    if (ph != null) {
      await t.enterText(find.byKey(const Key('dd_q')), '$ph');
      await t.tap(find.byKey(const Key('dd_search')));
      await settle();
      expect(find.byKey(const Key('dd_phone_res')), findsOneWidget);
      await t.tap(find.byKey(const Key('dd_back')));
      await settle();
    }
    // بحث بمندوب غير موجود
    await t.tap(find.byKey(const Key('dd_kind')));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('مندوب').last);
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byKey(const Key('dd_q')), 'zzzxqq');
    await t.tap(find.byKey(const Key('dd_search')));
    await settle();
    expect(find.byKey(const Key('dd_no_courier')), findsOneWidget);
    // تصدير CSV
    await t.tap(find.byKey(const Key('dd_export')));
    await settle();
    expect(csvText, contains('رقم الأوردر'));
    expect(csvPath, endsWith('.csv'));
    expect(File(csvPath!).readAsBytesSync(), utf8.encode(csvText!));
  }

  testWidgets('لوحة دليفري الصيدلية', (t) async {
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
      await c.login('01199200011', 'password1');
      try { await c.providerDeliveryRequest(dropoffText: 'عنوان اختبار اللوحة', customerPhone: '01155550001', price: 120, requestKey: 'dd-${DateTime.now().microsecondsSinceEpoch}'); } catch (_) {}
    });
    await run(t, c, '/provider', false);
  });

  testWidgets('لوحة دليفري المحل', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    final c = api.LaqinoApi(base: url);
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      await c.login('01131472235', 'password1');
      await c.ownerShopDeliveryRequest(1, dropoffText: 'عنوان اختبار لوحة المحل', customerPhone: '01155550002', price: 90, requestKey: 'ddshop-\${DateTime.now().microsecondsSinceEpoch}');
    });
    await run(t, c, '/owner/shops/1', true);
  });

  test('Cairo time is explicit (winter +2, summer +3)', () {
    int u(int y, int m, int d, int h, int mi) => DateTime.utc(y, m, d, h, mi).millisecondsSinceEpoch ~/ 1000;
    expect(cairoTime(u(2026, 1, 15, 10, 0)).hour, 12);
    expect(cairoTime(u(2026, 7, 15, 10, 0)).hour, 13);
    expect(cairoTime(u(2026, 4, 23, 21, 30)).hour, 23); // قبل آخر جمعة أبريل: +2
    expect(cairoTime(u(2026, 4, 24, 21, 30)).hour, 0); // بعده: +3
  });
}
