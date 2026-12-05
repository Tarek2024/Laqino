// الأطباء والمعامل ولوحة تبادل الصيدليات: نفس قاعدة باقي القوايم — بتتفلتر
// بالمنطقة الحالية (activeRegion)، ومن غير منطقة مفيش نداء ومفيش قايمة كل
// الدولة. قراءة الـGPS لوحدها بتقترح بس — مش بتحوّل ومش بتفلتر.
//   flutter test test/region_filter_directory_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';

class FakeDirApi extends api.LaqinoApi {
  FakeDirApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];

  @override
  Future<List> doctors({String q = '', int? regionId}) async {
    calls.add('doctors:$regionId');
    return [
      {'id': 5, 'name_ar': 'د. سارة', 'specialty': 'باطنة', 'region_name': 'الجيزة'}
    ];
  }

  @override
  Future<List> labs({String q = '', int? regionId}) async {
    calls.add('labs:$regionId');
    return const [];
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
  t.view.physicalSize = const Size(430, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  test('النداءات التلاتة بتبعت region_id', () async {
    final seen = <Uri>[];
    final client = MockClient((req) async {
      seen.add(req.url);
      final body = req.url.path.contains('/provider/exchange')
          ? '{"items":[]}'
          : '[]';
      return http.Response(body, 200);
    });
    final a = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);

    await a.doctors(regionId: 12);
    await a.labs(regionId: 12);
    await a.exchangeBoard(regionId: 12);

    expect(seen[0].path, endsWith('/doctors'));
    expect(seen[0].queryParameters['region_id'], '12',
        reason: 'الأطباء بيتفلتروا بمنطقة العميل');
    expect(seen[1].path, endsWith('/labs'));
    expect(seen[1].queryParameters['region_id'], '12', reason: 'المعامل كذلك');
    expect(seen[2].path, endsWith('/provider/exchange'));
    expect(seen[2].queryParameters['region_id'], '12',
        reason: 'لوحة تبادل الصيدليات كذلك');
  });

  testWidgets('من غير منطقة: مفيش نداء وحالة اختيار منطقة', (t) async {
    await fonts(t);
    final f = FakeDirApi();
    live.client = f;
    live.active = true;
    live.gpsRegionId = null;
    live.gpsRegionTried = true; // من غير GPS في التست
    live.currentRegion = null;
    live.userRegionId = 99; // منطقة الحساب: مش المفروض تتستخدم

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    expect(f.calls, isEmpty, reason: 'مفيش نداء أصلاً بدل قايمة كل الدولة');
    expect(find.byKey(const Key('directory_need_region')), findsOneWidget);
    expect(find.byKey(const Key('directory_need_region_btn')), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('بمنطقة: النداء بيبعت region_id والقايمة بتظهر', (t) async {
    await fonts(t);
    final f = FakeDirApi();
    live.client = f;
    live.active = true;
    live.gpsRegionId = 99; // قراءة GPS لوحدها مش بتغيّر المنطقة الحالية
    live.currentRegion = const Region(12, 'الرياض', level: 1);

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    expect(f.calls, ['labs:12'],
        reason: 'الفلترة بالمنطقة الحالية، مش بقراءة الـGPS');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
