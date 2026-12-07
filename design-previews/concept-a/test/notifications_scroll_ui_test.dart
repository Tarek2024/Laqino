// C1-10: قايمة الإشعارات بتتسكرول — إثبات إن الكود سليم (ListView جوّه Expanded
// وبـRefreshIndicator) والسحب بيمشي القايمة. مفيش تغيير كود لهذا البند.
//   flutter test test/notifications_scroll_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/notifications.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  List<Map<String, Object?>> notifs = [];
  @override
  Future<Map> notifications({int limit = 50, int? before}) async =>
      {'items': notifs, 'unread': 0, 'latest_id': 99};
}

Future<void> loadFonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

void main() {
  testWidgets('C1-10: قايمة الإشعارات بتتسكرول', (t) async {
    await loadFonts();
    final f = FakeApi()
      ..notifs = [
        for (var i = 1; i <= 40; i++)
          {
            'id': i,
            'kind': 'order.status',
            'title': 'إشعار $i',
            'body': 'تفاصيل $i',
            'ref_type': 'order',
            'ref_id': i,
            'created_at': 1,
            'read': true,
          }
      ];
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(host(const NotificationsScreen()));
    await settle(t);

    final list = find.byType(ListView);
    expect(list, findsOneWidget);
    final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.maxScrollExtent, greaterThan(0),
        reason: 'القايمة أطول من الشاشة — يعني قابلة للتمرير');
    final before = pos.pixels;
    await t.drag(list, const Offset(0, -600));
    await settle(t, 4);
    final after = t
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position
        .pixels;
    expect(after, greaterThan(before),
        reason: 'السحب لفوق لازم يحرّك القايمة (ListView جوّه Expanded)');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });
}
