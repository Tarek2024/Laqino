// زرار «شوف المزيد» في دليل الأطباء (DirectoryLivePage):
//   - بيظهر بس لما السيرفر يقول X-Has-More (أو فيه صفحة زيادة فعلاً).
//   - لو القايمة أقل من الصفحة: مفيش زرار خالص.
//   - الضغط عليه بيجيب الصفحة اللي بعدها بـoffset ويضيفها تحت القايمة الحالية
//     من غير ما يعيد تحميل اللي فوق.
//   - وقت التحميل: مؤشر صغير تحت القايمة (مش شاشة فاضية).
//   flutter test test/directory_load_more_ui_test.dart
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';

Map _doc(int id) => {
      'id': id,
      'name_ar': 'د. تجريبي $id',
      'specialty': 'باطنة',
      'region_name': 'الرياض',
    };

/// فيك الدليل: أول صفحة من [first] بهيدر has-more، وصفحة «شوف المزيد» من [next].
class FakePageApi extends api.LaqinoApi {
  FakePageApi({
    required this.first,
    required this.hasMore,
    this.next = const [],
    this.nextHasMore = false,
  }) : super(base: 'http://127.0.0.1:9');

  final List<Map> first;
  final bool hasMore;
  final List<Map> next;
  final bool nextHasMore;
  final calls = <String>[];

  /// لو اتحط، طلب «شوف المزيد» بيفضل معلّق لحد ما التست يكمّله (اختبار المؤشر).
  Completer<List>? pending;

  @override
  Future<List> doctors({String q = '', int? regionId}) async {
    calls.add('doctors:$q:$regionId');
    lastDirectoryTotal = first.length + next.length;
    lastDirectoryHasMore = hasMore;
    return first;
  }

  @override
  Future<List> directoryPage(String kind,
      {String q = '', int? regionId, int offset = 0, int limit = 100}) async {
    calls.add('more:$kind:$offset:$limit');
    if (pending != null) return pending!.future;
    lastDirectoryHasMore = nextHasMore;
    return next;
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

void _boot(FakePageApi f) {
  live.client = f;
  live.active = true;
  live.gpsRegionId = null;
  live.gpsRegionTried = true;
  live.currentRegion = const Region(12, 'الرياض', level: 1);
}

Finder _card(int id) => find.byKey(Key('directory_card_$id'));

void main() {
  testWidgets('قايمة أقل من الصفحة: مفيش زرار «شوف المزيد»', (t) async {
    await fonts(t);
    final f = FakePageApi(first: [_doc(1), _doc(2), _doc(3)], hasMore: false);
    _boot(f);

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    expect(_card(1), findsOneWidget);
    expect(_card(3), findsOneWidget);
    expect(find.byKey(const Key('directory_more')), findsNothing,
        reason: 'العدد أقل من الصفحة → مفيش زرار خالص');
    expect(f.calls.length, 1, reason: 'مفيش طلب صفحة زيادة من غير ضغط');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('فيه صفحة زيادة: الزرار بيظهر وبيضيف تحت القايمة', (t) async {
    await fonts(t);
    final f = FakePageApi(
      first: [_doc(1), _doc(2), _doc(3), _doc(4), _doc(5), _doc(6)],
      hasMore: true,
      next: [_doc(7), _doc(8), _doc(9), _doc(10)],
      nextHasMore: false,
    );
    _boot(f);

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    expect(find.byKey(const Key('directory_more')), findsOneWidget,
        reason: 'X-Has-More = true → الزرار ظاهر');
    expect(_card(6), findsOneWidget);
    expect(_card(7), findsNothing);

    await t.tap(find.byKey(const Key('directory_more')));
    await settle(t);

    expect(_card(7), findsOneWidget, reason: 'الصفحة التانية اتضافت تحت');
    expect(_card(10), findsOneWidget);
    expect(_card(1), findsOneWidget, reason: 'اللي فوق ما اتعملهوش إعادة تحميل');
    expect(f.calls.where((c) => c.startsWith('doctors:')).length, 1,
        reason: 'نداء الصفحة الأولى مرة واحدة بس');
    expect(f.calls, contains('more:doctors:6:100'),
        reason: 'الصفحة التانية بـoffset = عدد اللي معروض');
    expect(find.byKey(const Key('directory_more')), findsNothing,
        reason: 'مفيش صفحة زيادة بعد كده → الزرار بيختفي');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('وقت التحميل: مؤشر تحت القايمة مش شاشة فاضية', (t) async {
    await fonts(t);
    final f = FakePageApi(
      first: [_doc(1), _doc(2), _doc(3)],
      hasMore: true,
      next: [_doc(4), _doc(5)],
    );
    f.pending = Completer<List>();
    _boot(f);

    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);

    await t.tap(find.byKey(const Key('directory_more')));
    await settle(t);

    expect(find.byKey(const Key('directory_more_loading')), findsOneWidget,
        reason: 'مؤشر تحميل تحت القايمة');
    expect(_card(1), findsOneWidget, reason: 'القايمة القديمة لسه معروضة');
    expect(_card(3), findsOneWidget);

    f.pending!.complete(f.next);
    await settle(t);

    expect(find.byKey(const Key('directory_more_loading')), findsNothing);
    expect(_card(5), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
