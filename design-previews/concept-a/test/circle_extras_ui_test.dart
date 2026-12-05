// الدائرة: إعدادات الإشعارات، طلباتي (mine=1)، إبلاغاتي، بوابة المنطقة للقبول،
// ومستندات الهوية المربوطة بالطلب، وتاب الأخبار في الوضع المتصل.
//   flutter test test/circle_extras_ui_test.dart
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/circle/my_requests.dart';
import 'package:concept_a/screens/circle/notif_prefs.dart';
import 'package:concept_a/screens/circle/penalties.dart';
import 'package:concept_a/screens/circle/request_detail_live.dart';

class FakeCircleApi extends api.LaqinoApi {
  FakeCircleApi({this.areaStatus = 'active', this.idStatus = 'approved'})
      : super(base: 'http://127.0.0.1:9');
  final String areaStatus;
  final String idStatus;
  final mineFlags = <bool>[];
  Map<String, int>? savedPrefs;
  Map<String, int> prefs = {
    'replies': 1, 'accepts': 0, 'code': 1, 'id_result': 1, 'area_new': 1,
    'appeals': 1, 'admin_news': 0, 'joins': 1, 'req_status': 1, 'moderation': 1,
  };

  @override
  Future<Map> circleMe() async => {
        'nickname': 'جدع 215', 'title': 'جدع', 'trust': 40, 'stage': 'basic',
        'id_status': idStatus, 'gender': 'm', 'area_id': 7,
        'area_status': areaStatus, 'invites_left': 2, 'badges': const [],
        'stats': const {'ops': 1, 'vouches': 0, 'reports': 0},
      };

  @override
  Future<List> circleAreas() async => [
        {'id': 7, 'name': 'مركز الرياض', 'status': areaStatus},
      ];

  @override
  Future<List> circleRequests({bool mine = false, String? category, int? limit, int? beforeId}) async {
    mineFlags.add(mine);
    return [
      {'id': 41, 'title': 'محتاج شنيور', 'nickname': 'جدع 215', 'category': 'tools',
       'budget': 20, 'status': 'open', 'created_at': 1, 'is_mine': mine},
    ];
  }

  @override
  Future<Map> circleRequest(int id) async => {
        'id': id, 'title': 'محتاج شنيور', 'nickname': 'جدع 215', 'category': 'tools',
        'budget': 20, 'status': 'open', 'created_at': 1, 'is_mine': false,
        'accepted_by_me': false, 'data': const {}, 'messages': const [],
      };

  @override
  Future<List> circleTemplates() async => const [];

  @override
  Future<List> circlePenalties() async => const [];

  @override
  Future<List> circleAppeals() async => const [];

  @override
  Future<List> circleReports() async => [
        {'id': 3, 'request_id': 41, 'reason': 'fraud', 'body': 'طلب وهمي',
         'status': 'open', 'created_at': 1},
      ];

  @override
  Future<Map> circleNotifPrefs() async => prefs;

  @override
  Future<Map> circleSetNotifPrefs(Map<String, int> p) async {
    savedPrefs = Map.of(p);
    prefs = {...prefs, ...p};
    return prefs;
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> teardown(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  test('إعدادات الإشعارات: المفاتيح العشرة بتتبعت زي ما هي', () async {
    final seen = <Uri>[];
    final methods = <String>[];
    Map? body;
    final client = MockClient((req) async {
      seen.add(req.url);
      methods.add(req.method);
      if (req.method == 'POST') body = jsonDecode(req.body) as Map;
      return http.Response(
          '{"replies":1,"accepts":0,"code":1,"id_result":1,"area_new":1,"appeals":1,"admin_news":0,"joins":1,"req_status":1,"moderation":1}',
          200);
    });
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
    final p = await a.circleNotifPrefs();
    expect(seen.first.path, endsWith('/community/notif-prefs'));
    expect(p['accepts'], 0);
    await a.circleSetNotifPrefs({'accepts': 1});
    expect(methods.last, 'POST');
    expect(body, {'accepts': 1});
  });

  testWidgets('شاشة إعدادات الإشعارات: تبديل وحفظ', (t) async {
    await fonts(t);
    final f = FakeCircleApi();
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleNotifPrefsScreen()));
    await settle(t);

    final sw = find.byKey(const Key('notif_pref_accepts'));
    expect(sw, findsOneWidget);
    expect(t.widget<Switch>(sw).value, isFalse, reason: 'accepts=0 من السيرفر');

    await t.tap(sw);
    await t.pump();
    await t.tap(find.text('احفظ الإعدادات'));
    await settle(t);

    expect(f.savedPrefs, isNotNull);
    expect(f.savedPrefs!['accepts'], 1, reason: 'التبديل بيتبعت للسيرفر');
    expect(f.savedPrefs!.length, circleNotifLabels.length,
        reason: 'كل المفاتيح بتتبعت (السيرفر بيرفض أي مفتاح غريب)');
    await teardown(t);
  });

  testWidgets('طلباتي: بتقرا mine=1', (t) async {
    await fonts(t);
    final f = FakeCircleApi();
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const MyCircleRequestsPage()));
    await settle(t);

    expect(f.mineFlags, contains(true), reason: 'mine=1 مش كل طلبات الدايرة');
    expect(find.byKey(const Key('my_circle_request_41')), findsOneWidget);
    await teardown(t);
  });

  testWidgets('إبلاغاتي في شاشة الجزاءات', (t) async {
    await fonts(t);
    final f = FakeCircleApi();
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const PenaltiesScreen()));
    await settle(t);

    expect(find.byKey(const Key('circle_my_reports_title')), findsOneWidget);
    expect(find.byKey(const Key('circle_my_report_3')), findsOneWidget);
    await teardown(t);
  });

  testWidgets('منطقة بتتجمع: زرار القبول بيتقفل', (t) async {
    await fonts(t);
    final f = FakeCircleApi(areaStatus: 'collecting');
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleRequestLivePage(requestId: 41)));
    await settle(t);

    expect(find.byKey(const Key('circle_accept_blocked')), findsOneWidget);
    expect(find.text('اقبل الطلب'), findsNothing,
        reason: 'المنطقة لسه بتتجمع: مفيش قبول');
    await teardown(t);
  });

  testWidgets('منطقة مفتوحة: زرار القبول ظاهر', (t) async {
    await fonts(t);
    final f = FakeCircleApi(areaStatus: 'active');
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleRequestLivePage(requestId: 41)));
    await settle(t);

    expect(find.text('اقبل الطلب'), findsOneWidget);
    expect(find.byKey(const Key('circle_accept_blocked')), findsNothing);
    await teardown(t);
  });

  testWidgets('التوثيق محتاج إعادة: مستندات الهوية للطلب بتظهر', (t) async {
    await fonts(t);
    final f = FakeCircleApi(idStatus: 'retry');
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleRequestLivePage(requestId: 41)));
    await settle(t);

    expect(find.byKey(const Key('circle_id_docs_for_request')), findsOneWidget);
    await teardown(t);
  });

  testWidgets('التوثيق مقبول: مفيش بلوك مستندات', (t) async {
    await fonts(t);
    final f = FakeCircleApi(idStatus: 'approved');
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleRequestLivePage(requestId: 41)));
    await settle(t);

    expect(find.byKey(const Key('circle_id_docs_for_request')), findsNothing,
        reason: 'السيرفر بيرد 409 لو التوثيق مقبول');
    await teardown(t);
  });

  testWidgets('الدايرة لايف: تاب الأخبار مخفي وحالة المنطقة ظاهرة', (t) async {
    await fonts(t);
    final f = FakeCircleApi(areaStatus: 'collecting');
    live.client = f;
    live.active = true;

    await t.pumpWidget(host(const CircleHomePage()));
    await settle(t);

    expect(find.text('أخبار المنطقة'), findsNothing,
        reason: 'التاب مالوش مصدر لايف: مايظهرش وهو فاضي');
    expect(find.byKey(const Key('circle_area_status')), findsOneWidget);
    expect(find.textContaining('مركز الرياض'), findsWidgets);
    await teardown(t);
  });
}
