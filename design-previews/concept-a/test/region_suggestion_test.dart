import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/region_suggestion_bar.dart';
import 'package:concept_a/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    live.activeRegion = const Region(12, 'الرياض', level: 1);
    live.regionSuggestion = null;
    live.regionRevertTo = null;
    live.gpsStableFor = Duration.zero;
  });

  Widget host(Widget child, {bool dark = false}) => MaterialApp(
        theme: dark ? AppTheme.dark : AppTheme.light,
        home: Scaffold(body: child),
      );

  testWidgets('الشريط بيقول انت فين وشغالين على فين', (t) async {
    await t.pumpWidget(host(const RegionSuggestionBar(suggested: 'الكوم')));
    expect(find.byKey(const Key('region_suggestion_banner')), findsOneWidget);
    expect(find.textContaining('الكوم'), findsWidgets);
    expect(find.textContaining('الرياض'), findsWidgets);
  });

  testWidgets('بيشتغل في الوضع الداكن كمان', (t) async {
    await t.pumpWidget(
        host(const RegionSuggestionBar(suggested: 'الكوم'), dark: true));
    expect(find.byKey(const Key('region_suggestion_banner')), findsOneWidget);
    expect(find.byKey(const Key('region_suggestion_apply')), findsOneWidget);
    expect(find.byKey(const Key('region_suggestion_dismiss')), findsOneWidget);
  });

  testWidgets('«حوّلني لـ»: بيحول المنطقة ويحفظها، ومفيش تحويل لوحده', (t) async {
    live.regionSuggestion = const Region(77, 'الكوم', level: 1);
    await t.pumpWidget(host(const RegionSuggestionBar(suggested: 'الكوم')));
    expect(live.activeRegion?.id, 12, reason: 'مفيش تحويل تلقائي بمجرد العرض');
    await t.tap(find.byKey(const Key('region_suggestion_apply')));
    await t.pumpAndSettle();
    expect(live.activeRegion?.id, 77);
    expect(live.regionSuggestion, isNull);
    expect(live.regionRevertTo?.id, 12);
  });

  testWidgets('«ابقَ على Y»: ما يرجعش لنفس المنطقة في الجلسة', (t) async {
    live.regionSuggestion = const Region(77, 'الكوم', level: 1);
    await t.pumpWidget(host(const RegionSuggestionBar(suggested: 'الكوم')));
    await t.tap(find.byKey(const Key('region_suggestion_dismiss')));
    await t.pumpAndSettle();
    expect(live.activeRegion?.id, 12);
    expect(live.regionSuggestion, isNull);
    // نفس المنطقة تاني بعد الاستقرار: ما تتعرضش تاني في الجلسة
    live.debugNoteGpsRegionForTest(const Region(77, 'الكوم', level: 1));
    expect(live.regionSuggestion, isNull);
    // ومنطقة تانية مش مرفوضة: الاقتراح بيظهر عادي
    live.debugNoteGpsRegionForTest(const Region(88, 'سيدي سالم', level: 1));
    live.debugNoteGpsRegionForTest(const Region(88, 'سيدي سالم', level: 1));
    expect(live.regionSuggestion?.id, 88);
  });

  testWidgets('بعد التحويل: «رجّعني لـ» بيرجع للمنطقة السابقة', (t) async {
    live.regionSuggestion = const Region(77, 'الكوم', level: 1);
    await t.pumpWidget(host(const RegionSuggestionBar(suggested: 'الكوم')));
    await t.tap(find.byKey(const Key('region_suggestion_apply')));
    await t.pumpAndSettle();
    expect(live.activeRegion?.id, 77);

    await t.pumpWidget(
        host(RegionRevertBar(previous: live.regionRevertTo!.name)));
    expect(find.byKey(const Key('region_revert_banner')), findsOneWidget);
    await t.tap(find.byKey(const Key('region_revert_apply')));
    await t.pumpAndSettle();
    expect(live.activeRegion?.id, 12, reason: 'رجوع للمنطقة السابقة بضغطة');
    expect(live.regionRevertTo, isNull);
  });
}
