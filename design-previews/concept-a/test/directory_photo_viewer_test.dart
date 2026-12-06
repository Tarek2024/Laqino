// قايمة المعامل/الدكاترة: الضغط على الكارت (وصورته) بيفتح البروفايل الكامل،
// والعارض ملء الشاشة بقى من جوه البروفايل نفسه (كان الضغط على الصورة في
// القايمة بيفتح العارض بس، فالبروفايل مكانش بيتفتح من القايمة).
//   flutter test test/directory_photo_viewer_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_detail_live.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/med_sections.dart';

class FakeDirectoryApi extends api.LaqinoApi {
  FakeDirectoryApi() : super(base: 'http://127.0.0.1:9');

  @override
  Future<List> labs({String q = '', int? regionId}) async => [
        {
          'id': 7,
          'name_ar': 'معمل النور',
          'address': 'شارع الهرم',
          'hours': 'من ١٠ صباحا ل ١٠ مساء',
          'tests': 'تحاليل دم ومناعة',
          'photo_url': '/api/labs/7/photo?v=1',
        },
        {
          'id': 8,
          'name_ar': 'معمل بلا صورة',
          'address': 'فيصل',
          'photo_url': null,
        },
      ];

  @override
  Future<List> doctors({String q = '', int? regionId}) async => [
        {
          'id': 9,
          'name_ar': 'د. سارة فؤاد',
          'specialty': 'أطفال',
          'photo_url': '/api/doctors/9/photo?v=2',
        },
      ];

  @override
  Future<Map> directoryDetail(String kind, int id) async => {
        'id': id,
        'name_ar': kind == 'labs' ? 'معمل النور' : 'د. سارة فؤاد',
        'address': 'شارع الهرم',
        'region_name': 'مركز الرياض',
        'hours': 'من ١٠ صباحا ل ١٠ مساء',
        'tests': 'تحاليل دم ومناعة',
        'specialty': 'أطفال',
        'home_visit': 1,
        'photo_url': '/api/$kind/$id/photo?v=1',
      };

  @override
  Future<Map> directoryContact(String kind, int id) async =>
      {'phone': '01000000000'};
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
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

void connected(FakeDirectoryApi fake) {
  live.client = fake;
  live.active = true;
  live.activeRegion = const Region(3, 'الجيزة', level: 1);
  addTearDown(() {
    live.active = false;
    live.activeRegion = null;
  });
}

void main() {
  testWidgets('الضغط على صورة المعمل بيفتح البروفايل بمواعيده وتحاليله', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    final photos = find.byKey(const Key('chip_photo'));
    expect(photos, findsNWidgets(2), reason: 'كارت لكل معمل');
    await t.tap(photos.first);
    await settle(t);

    expect(find.byType(DirectoryDetailPage), findsOneWidget,
        reason: 'القايمة بتفتح البروفايل مش العارض');
    expect(find.byKey(const Key('viewer_pages')), findsNothing);
    expect(find.textContaining('المواعيد'), findsOneWidget,
        reason: 'مواعيد المعمل بتيجي في hours من السيرفر');
    expect(find.textContaining('من ١٠ صباحا'), findsOneWidget);
    expect(find.textContaining('التحاليل'), findsOneWidget);
    expect(find.byKey(const Key('dir_contact_btn')), findsOneWidget,
        reason: 'زر الاتصال موجود في البروفايل');
  });

  testWidgets('من البروفايل: ضغطة الصورة بتفتح العارض ملء الشاشة', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);
    await t.tap(find.byKey(const Key('chip_photo')).first);
    await settle(t);

    await t.tap(find.byKey(const Key('dir_photo')));
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsOneWidget);
  });

  testWidgets('الدكاترة: الضغط على الكارت بيفتح بروفايل الطبيب', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    await t.tap(find.byKey(const Key('chip_photo')).first);
    await settle(t);
    expect(find.byType(DirectoryDetailPage), findsOneWidget);
    expect(find.textContaining('أطفال'), findsWidgets);
  });

  testWidgets('كارت من غير صورة: الضغطة برضه بتروح للبروفايل', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    await t.tap(find.byKey(const Key('directory_card_8')));
    await settle(t);
    expect(find.byType(DirectoryDetailPage), findsOneWidget);
  });
}
