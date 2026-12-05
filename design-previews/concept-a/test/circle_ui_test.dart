// UI tests for Concept A circle screens.
//  - demo mode: no server needed.
//  - connected mode: needs a LOCAL backend: API_URL=http://127.0.0.1:8099 CIRCLE_DB=/tmp/lb/t.db flutter test
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/circle/trust_points.dart';
import 'package:concept_a/screens/circle/penalties.dart';

Widget wrap(Widget w) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: w));

/// نداءات «الدايرة» الحقيقية على السيرفر المحلي بتحتاج أكتر من ثانيتين أول مرة،
/// فبنستنى 4 ثواني حقيقية بدل 2 (كانت بتخلي الصفحة في حالة التحميل).
Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 16; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

String _seed(List<String> a) {
  final r = Process.runSync('python3', ['../laqino_api/test/circle_seed.py', ...a]);
  if (r.exitCode != 0) throw StateError('seed failed: ${r.stderr}');
  return '${r.stdout}';
}

void main() {
  final url = Platform.environment['API_URL'];
  final db = Platform.environment['CIRCLE_DB'];

  testWidgets('circle home: requests and the new-request button, no demo badge', (t) async {
    live.active = false;
    await t.pumpWidget(wrap(const CircleHomePage()));
    await t.pump();
    expect(find.text('طلب جديد'), findsOneWidget);
    expect(find.text('محتاج شنيور ليوم واحد'), findsOneWidget);
    expect(find.text('تجريبي'), findsNothing); // شارة «تجريبي» اتشالت من التطبيق خالص
  });

  testWidgets('demo mode: trust points shows demo balance', (t) async {
    live.active = false;
    await t.pumpWidget(wrap(const TrustPointsScreen()));
    await t.pump();
    expect(find.text('245'), findsOneWidget);
  });

  group('connected mode (local backend)', () {
    final skip = (url == null || db == null) ? 'set API_URL and CIRCLE_DB' : null;
    late api.LaqinoApi a;
    var n = 0;
    var stamp = 0;

    setUpAll(() async {
      if (skip != null) return;
      HttpOverrides.global = null; // allow real localhost HTTP in the test binding
    });

    Future<void> prep(WidgetTester t) async {
      n++;
      stamp = (DateTime.now().millisecondsSinceEpoch % 100000) * 10 + n;
      await t.runAsync(() async {
        final codes = (jsonDecode(_seed(['setup', db!, url!])) as Map)['codes'] as List;
        a = api.LaqinoApi(base: url);
        final phone = '0113${stamp.toString().padLeft(7, '0')}';
        await a.register(phone, 'مستخدم واجهة', 'password1');
        await a.login(phone, 'password1');
        await a.circleJoin('${codes[0]}', 'جار واجهة$stamp', gender: 'm');
        _seed(['activate', db, 'جار واجهة$stamp']);
        final tpl = (await a.circleTemplates()).cast<Map>().firstWhere((x) => x['women_only'] != true);
        final data = {for (final f in (tpl['fields'] as List).cast<Map>()) f['key']: f['type'] == 'number' ? '5' : (f['type'] == 'select' ? (f['options'] as List).first : 'تفاصيل من اختبار الواجهة')};
        await a.circleCreateRequest({'template_id': tpl['id'], 'data': data, 'budget': 40, 'request_key': 'ui$stamp'});
      });
      live.client = a;
      live.active = true;
    }

    testWidgets('circle home loads the member, trust and the real request from the server', (t) async {
      await prep(t);
      await t.pumpWidget(wrap(const CircleHomePage()));
      await settle(t);
      expect(find.textContaining('مستواك'), findsOneWidget);
      expect(find.text('محتاج شنيور ليوم واحد'), findsNothing); // demo data must not show when signed in
      expect(find.textContaining('جار واجهة$stamp'), findsWidgets); // the request card shows the real nickname
      expect(find.text('مفيش طلبات دلوقتي'), findsNothing);
    }, skip: skip != null);

    testWidgets('tapping a request opens the live detail page with real status', (t) async {
      await prep(t);
      await t.pumpWidget(wrap(const CircleHomePage()));
      await settle(t);
      final card = find.textContaining('جار واجهة$stamp').first;
      await t.ensureVisible(card);
      await t.pump();
      await t.tap(card, warnIfMissed: false);
      await settle(t);
      expect(find.text('تفاصيل الطلب'), findsOneWidget);
      expect(find.byKey(const Key('circle_status')), findsOneWidget);
      expect(find.text('جديد'), findsOneWidget);
      expect(find.text('إلغاء الطلب'), findsOneWidget); // owner view, status open
    }, skip: skip != null);

    testWidgets('trust screen and penalties screen load real (empty) data', (t) async {
      await prep(t);
      await t.pumpWidget(wrap(const TrustPointsScreen()));
      await settle(t);
      expect(find.text('245'), findsNothing);
      await t.pumpWidget(wrap(const PenaltiesScreen()));
      await settle(t);
      expect(find.byKey(const Key('circle_no_pen')), findsOneWidget);
      await t.pumpWidget(Container());
      await t.pump(const Duration(seconds: 60)); // flush the HTTP client's timeout timers
    }, skip: skip != null);
  });
}
