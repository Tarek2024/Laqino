// لوحة الدليفري بقت تفتح على دليفري معيّن (إشعار delivery_order): بتستناه لو
// لسه مش في أول رد، بتعمل scroll ليه، وبتبرزه مؤقتًا.
//   flutter test test/delivery_dash_focus_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery_dashboard_live.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

class FakeDashApi extends api.LaqinoApi {
  FakeDashApi({this.appearsOnCall = 2}) : super(base: 'http://127.0.0.1:9');
  final int appearsOnCall;
  int calls = 0;

  @override
  Future<Map> deliveryDashGet(String base, String path,
      [Map<String, String>? qs]) async {
    calls++;
    final summary = {
      'total': 8,
      'delivered': 0,
      'cancelled': 0,
      'active': 8,
      'avg_minutes': 0,
    };
    if (calls < appearsOnCall) return {'items': const [], 'summary': summary};
    return {
      'summary': summary,
      'items': [
        for (var i = 1; i <= 8; i++)
          {
            'id': i == 8 ? 900 : i,
            'status': 'assigned',
            'phone': '0100000000$i',
            'late': false,
            'fast': false,
            'abandons': 0,
          }
      ]
    };
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 900);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('لوحة الدليفري: تفتح على الطلب المستهدف، scroll وإبراز',
      (t) async {
    await boot(t);
    final f = FakeDashApi(appearsOnCall: 2);
    live.client = f;
    live.active = true;

    await t.pumpWidget(
        host(const DeliveryDashboardPage(base: '/provider', focusOrderId: 900)));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    expect(f.calls, greaterThanOrEqualTo(2),
        reason: 'أعادت المحاولة بدل ما تسيب القايمة فاضية');

    final row = find.byKey(const Key('dd_row_900'));
    expect(row, findsOneWidget, reason: 'الدليفري المستهدف ظاهر');

    final rect = t.getRect(row);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(900),
        reason: 'اتعمله scroll لحد ما بقى على الشاشة');

    expect(t.widget<AppCard>(row).borderColor, AppColors.orange,
        reason: 'الصف مبروز');

    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.widget<AppCard>(row).borderColor, isNull,
        reason: 'الإبراز مؤقت');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
