// كروت المعامل والدكاترة: الضغط على صورة الكارت بيفتح نفس العارض ملء الشاشة
// اللي في المطاعم والسوق وصفحة منتج الصيدلية. الكارت من غير صورة بيفضل
// بيروح لصفحة التفاصيل، والكارت اللي فيه أكتر من صورة العارض بيقلّب بينهم.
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
  testWidgets('معمل بصورة: ضغطة الصورة بتفتح العارض ملء الشاشة', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    final photos = find.byKey(const Key('chip_photo'));
    expect(photos, findsNWidgets(2), reason: 'كارت لكل معمل');
    await t.tap(photos.first);
    await settle(t);

    expect(find.byKey(const Key('viewer_pages')), findsOneWidget);
    expect(find.byKey(const Key('viewer_close')), findsOneWidget);
  });

  testWidgets('دكتور بصورة: نفس العارض', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t
        .pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    await t.tap(find.byKey(const Key('chip_photo')).first);
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsOneWidget);
  });

  testWidgets('كارت من غير صورة: الضغطة بتروح لصفحة التفاصيل', (t) async {
    await fonts(t);
    connected(FakeDirectoryApi());
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    // الكارت التاني (معمل بلا صورة): مفيش عارض، الضغطة تفتح التفاصيل.
    await t.tap(find.byKey(const Key('chip_photo')).at(1));
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsNothing,
        reason: 'ممنوع عارض فاضي');
    expect(find.byType(DirectoryDetailPage), findsOneWidget);
  });

  testWidgets('أكتر من صورة: العارض بيقلّب بينهم بالسحب', (t) async {
    await fonts(t);
    await t.pumpWidget(host(Scaffold(
        body: Center(
            child: SizedBox(
                height: 168,
                child: PharmacyChip(
                  name: 'معمل النور',
                  addr: 'شارع الهرم',
                  open: true,
                  showStatus: false,
                  photoViewer: true,
                  photos: const [
                    'http://127.0.0.1:9/a.jpg',
                    'http://127.0.0.1:9/b.jpg',
                  ],
                  onTap: () {},
                ))))));
    await settle(t);

    await t.tap(find.byKey(const Key('chip_photo')));
    await settle(t);
    expect(find.byKey(const Key('viewer_pages')), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget, reason: 'عدّاد صورتين');

    await t.drag(find.byKey(const Key('viewer_pages')), const Offset(-400, 0));
    await t.pumpAndSettle();
    expect(find.text('2/2'), findsOneWidget, reason: 'السحب بيوصل للتانية');
  });
}
