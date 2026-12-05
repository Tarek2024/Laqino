// «المعامل» من الدخول السريع: الشاشة لازم تحل منطقتها بنفسها.
// الحالة اللي المالك وصفها: المنطقة مش محلولة → الصفحة لازم تعرض اختيار المنطقة
// وتقدر تحمّل المعامل بعد ما المستخدم يختار — من غير ما يعدّي على «صحة» الأول.
//   flutter test test/labs_quick_access_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';

class FakeLabsApi extends api.LaqinoApi {
  FakeLabsApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];
  int? lastRegion;

  @override
  Future<List> labs({String q = '', int? regionId}) async {
    calls.add('labs:$regionId');
    lastRegion = regionId;
    if (regionId == null) return const [];
    return [
      {'id': 7, 'name_ar': 'معمل النور', 'region_name': 'الجيزة', 'address': 'شارع الهرم'}
    ];
  }

  @override
  Future<List> doctors({String q = '', int? regionId}) async {
    calls.add('doctors:$regionId');
    return const [];
  }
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

void main() {
  testWidgets('الدليل: مفيش منطقة محلولة → الصفحة بتعرض اختيار المنطقة وبتقدر تحمّل بعدها',
      (t) async {
    await fonts(t);
    final fake = FakeLabsApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = null; // الحالة اللي المالك بيشوفها

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);

    expect(find.byKey(const Key('directory_need_region'), skipOffstage: false), findsOneWidget,
        reason: 'من غير منطقة: كارت اختيار المنطقة لازم يبان (مش شاشة فاضية مسدودة)');
    expect(find.byKey(const Key('directory_need_region_btn'), skipOffstage: false), findsOneWidget,
        reason: 'لازم يكون فيه زرار يفتح اختيار المنطقة من جوه الصفحة نفسها');

    // اختيار المنطقة من جوه الصفحة
    await t.tap(find.byKey(const Key('directory_need_region_btn'), skipOffstage: false));
    await settle(t);
    expect(find.text('اختار منطقتك', skipOffstage: false), findsWidgets,
        reason: 'شاشة اختيار المنطقة بتفتح من الدليل نفسه');

    // بعد ما المنطقة بقت محلولة، الصفحة بتحمّل المعامل
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);
    expect(fake.lastRegion, 3, reason: 'النداء بيتبعت بمنطقة الصفحة');
    expect(find.text('معمل النور', skipOffstage: false), findsOneWidget);
  });
}
