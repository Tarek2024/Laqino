// الدايرة: صفحة الطلبات بتستخدم limit + before_id (زي community.py)، مش
// page — اللي كان السيرفر بيتجاهله فصفحة 2 تيجي نفس صفحة 1.
//   flutter test test/circle_paging_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/circle/circle_home.dart';

class FakeCircleApi extends api.LaqinoApi {
  FakeCircleApi() : super(base: 'http://127.0.0.1:9');
  final calls = <Map<String, int?>>[];
  @override
  Future<Map> circleMe() async => {'title': 'جار', 'trust': 10};
  @override
  Future<List> circleRequests({bool mine = false, String? category, int? limit, int? beforeId}) async {
    calls.add({'limit': limit, 'beforeId': beforeId});
    if (beforeId == null) {
      return [
        for (var i = 0; i < 20; i++)
          {'id': 100 - i, 'title': 'طلب رقم ${100 - i}', 'nickname': 'جار', 'category': 'أدوات', 'budget': 0, 'created_at': 1, 'status': 'open'}
      ];
    }
    return [
      for (var i = 0; i < 3; i++)
        {'id': beforeId - 1 - i, 'title': 'طلب قديم ${beforeId - 1 - i}', 'nickname': 'جار', 'category': 'أدوات', 'budget': 0, 'created_at': 1, 'status': 'open'}
    ];
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// سيرفر بيرجّع صفحات أقصر من limit (بيفلتر بعد الـLIMIT) وبعدين فاضية.
class ShortPageApi extends api.LaqinoApi {
  ShortPageApi() : super(base: 'http://127.0.0.1:9');
  final calls = <int?>[];
  int page = 0;
  @override
  Future<Map> circleMe() async => {'title': 'جار', 'trust': 10};
  @override
  Future<List> circleRequests({bool mine = false, String? category, int? limit, int? beforeId}) async {
    calls.add(beforeId);
    final sizes = [6, 2, 0];
    final n = page < sizes.length ? sizes[page] : 0;
    final start = 100 - (page == 0 ? 0 : (page == 1 ? 6 : 8));
    page++;
    return [
      for (var i = 0; i < n; i++)
        {'id': start - i, 'title': 'طلب رقم ${start - i}', 'nickname': 'جار', 'category': 'أدوات', 'budget': 0, 'created_at': 1, 'status': 'open'}
    ];
  }
}

void main() {
  test('طلب الصفحة بيبعت limit + before_id ومفيش page', () async {
    Uri? seen;
    final apiClient = api.LaqinoApi(
      base: 'http://127.0.0.1:9',
      client: MockClient((req) async {
        seen = req.url;
        return http.Response('[]', 200, headers: {'content-type': 'application/json'});
      }),
    );
    await apiClient.circleRequests(limit: 20, beforeId: 81);
    expect(seen, isNotNull);
    expect(seen!.queryParameters['limit'], '20');
    expect(seen!.queryParameters['before_id'], '81');
    expect(seen!.queryParameters.containsKey('page'), isFalse,
        reason: 'السيرفر مش بيعرف page خالص');
  });

  testWidgets('صفحة قصيرة مش نهاية: بيفضل يجيب لحد ما الصفحة تيجي فاضية', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = ShortPageApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 700);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const CircleHomePage()));
    await settle(t);
    expect(f.calls.length, 1);

    for (var i = 0; i < 10 && f.calls.length < 3; i++) {
      await t.fling(find.byType(ListView).first, const Offset(0, -1600), 2500);
      await settle(t);
    }

    expect(f.calls.length, greaterThanOrEqualTo(3),
        reason: 'صفحة 6 عناصر (أقل من limit 20) مش معناها إن مفيش أقدم');
    expect(f.calls[1], 95, reason: 'before_id = آخر id في الصفحة القصيرة');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('التمرير لتحت بيجيب الصفحة اللي بعدها بـbefore_id', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final f = FakeCircleApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 1000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(host(const CircleHomePage()));
    await settle(t);
    expect(f.calls.first['limit'], 20);
    expect(f.calls.first['beforeId'], isNull, reason: 'أول صفحة من غير before_id');

    // ننزل لآخر القايمة كذا مرة لحد ما الصفحة التانية تتحمّل.
    for (var i = 0; i < 6 && f.calls.length < 2; i++) {
      await t.fling(find.byType(ListView).first, const Offset(0, -1600), 2500);
      await settle(t);
    }

    expect(f.calls.length, greaterThanOrEqualTo(2), reason: 'التمرير طلب صفحة تانية');
    expect(f.calls[1]['beforeId'], 81,
        reason: 'before_id = آخر id في الصفحة اللي قبلها (أصغر id وصل)');
    expect(find.text('طلب قديم 80'), findsWidgets, reason: 'عناصر جديدة ظهرت فعلًا');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
