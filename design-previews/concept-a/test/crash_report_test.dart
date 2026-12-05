import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/crash.dart';
import 'package:concept_a/screens/crash_report.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('الأخطاء بتتسجل وتتقري وبتتحفظ آخر 20 بس', () async {
    SharedPreferences.setMockInitialValues({});
    for (var i = 0; i < 25; i++) {
      await CrashLog.record(Exception('e$i'), StackTrace.current, where: 't');
    }
    final rows = await CrashLog.read();
    expect(rows.length, 20);
    expect(rows.first.contains('e24'), isTrue);
    expect(rows.first.contains('t'), isTrue);

    await CrashLog.clear();
    expect(await CrashLog.read(), isEmpty);
  });

  testWidgets('شاشة الخطأ بتظهر نص واضح بدل المربع الرمادي', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: AppErrorBox(detail: 'boom'))));
    expect(find.text('حصل خطأ في الشاشة دي'), findsOneWidget);
    expect(find.textContaining('boom'), findsOneWidget);
  });

  testWidgets('تقرير مشكلة: من غير أخطاء بيقول مفيش أخطاء مسجلة', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const MaterialApp(home: CrashReportScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('crash_report_empty')), findsOneWidget);
  });

  testWidgets('تقرير مشكلة: بيعرض الخطأ المسجل', (t) async {
    SharedPreferences.setMockInitialValues({});
    await CrashLog.record(Exception('boom-42'), StackTrace.current, where: 't');
    await t.pumpWidget(const MaterialApp(home: CrashReportScreen()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('crash_entry_0')), findsOneWidget);
    expect(find.textContaining('boom-42'), findsOneWidget);
  });
}
