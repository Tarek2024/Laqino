import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/out_of_region.dart';
import 'package:concept_a/region_badge.dart';
import 'package:concept_a/region_suggestion_bar.dart';
import 'package:concept_a/theme.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

/// رسايل المناطق: الشارة، شريط الاقتراح، شريط الرجوع، وحوار OUT_OF_REGION —
/// كل واحدة في الوضع الفاتح والداكن.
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
        home: Scaffold(body: Center(child: child)),
      );

  for (final dark in [false, true]) {
    final label = dark ? 'داكن' : 'فاتح';

    testWidgets('شارة «من <المنطقة>» — $label', (t) async {
      await t.pumpWidget(host(const RegionBadge(name: 'الإسكندرية'), dark: dark));
      expect(find.byKey(const Key('out_of_region_badge')), findsOneWidget);
      expect(find.textContaining('الإسكندرية'), findsOneWidget);
      // الشارة على خلفية الصفحة مش بتختفي: النص بلون البرتقالي الثابت.
      final txt = t.widget<Text>(find.textContaining('الإسكندرية'));
      expect(txt.style?.color, AppColors.orange);
    });

    testWidgets('شارة من صف السيرفر — $label', (t) async {
      expect(outOfRegionBadge({'out_of_region': true, 'region_name': 'الغربية'}),
          isNotNull);
      expect(outOfRegionBadge({'out_of_region': false, 'region_name': 'الغربية'}),
          isNull);
      expect(outOfRegionBadge({'out_of_region': true}), isNull);
      await t.pumpWidget(host(
          outOfRegionBadge({'out_of_region': 1, 'region_name': 'الغربية'}) ??
              const SizedBox(),
          dark: dark));
      expect(find.byKey(const Key('out_of_region_badge')), findsOneWidget);
    });

    testWidgets('شريط اقتراح المنطقة — $label', (t) async {
      live.regionSuggestion = const Region(77, 'الكوم', level: 1);
      await t.pumpWidget(
          host(const RegionSuggestionBar(suggested: 'الكوم'), dark: dark));
      expect(find.byKey(const Key('region_suggestion_banner')), findsOneWidget);
      expect(find.byKey(const Key('region_suggestion_apply')), findsOneWidget);
      expect(find.byKey(const Key('region_suggestion_dismiss')), findsOneWidget);
      expect(find.textContaining('الكوم'), findsWidgets);
    });

    testWidgets('شريط «رجّعني» — $label', (t) async {
      await t.pumpWidget(
          host(const RegionRevertBar(previous: 'الجيزة'), dark: dark));
      expect(find.byKey(const Key('region_revert_banner')), findsOneWidget);
      expect(find.byKey(const Key('region_revert_apply')), findsOneWidget);
      expect(find.textContaining('الجيزة'), findsWidgets);
    });

    testWidgets('حوار OUT_OF_REGION — $label', (t) async {
      final err = api.ApiError(
          403, 'المحل ده في الإسكندرية، حوّل منطقتك عشان تطلب.',
          'OUT_OF_REGION',
          {'shop_region_id': 31, 'shop_region_name': 'الإسكندرية'});
      await t.pumpWidget(host(
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showOutOfRegionDialog(ctx, err),
            child: const Text('افتح'),
          ),
        ),
        dark: dark,
      ));
      await t.tap(find.text('افتح'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('out_of_region_dialog')), findsOneWidget);
      expect(find.textContaining('الإسكندرية'), findsWidgets);
      expect(find.byKey(const Key('out_of_region_switch')), findsOneWidget);
      await t.tap(find.text('إلغاء'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('out_of_region_dialog')), findsNothing);
      expect(live.activeRegion?.id, 12, reason: 'الإلغاء ما بيغيّرش المنطقة');
    });
  }

  // نفس الرسايل بالإنجليزي: مفيش نص عربي ثابت في واجهة إنجليزية، واسم
  // المنطقة بييجي من السيرفر (region_name / shop_region_name).
  group('English', () {
    setUp(() async {
      await AppSettings.instance.setLang(AppLang.en);
    });
    tearDown(() async {
      await AppSettings.instance.setLang(AppLang.ar);
    });

    testWidgets('badge says From {0}', (t) async {
      await t.pumpWidget(host(const RegionBadge(name: 'Alexandria')));
      expect(find.text('From Alexandria'), findsOneWidget);
    });

    testWidgets('suggestion bar is English', (t) async {
      live.regionSuggestion = const Region(77, 'الكوم', level: 1);
      await t.pumpWidget(host(const RegionSuggestionBar(suggested: 'El-Koum')));
      expect(find.textContaining('Switch me to El-Koum'), findsOneWidget);
      expect(find.textContaining('Stay on'), findsOneWidget);
    });

    testWidgets('revert bar is English', (t) async {
      await t.pumpWidget(host(const RegionRevertBar(previous: 'Giza')));
      expect(find.textContaining('Take me back to Giza'), findsOneWidget);
    });

    testWidgets('OUT_OF_REGION dialog is English and uses the shop region name',
        (t) async {
      final err = api.ApiError(
          403, 'المحل ده في الإسكندرية، حوّل منطقتك عشان تطلب.',
          'OUT_OF_REGION',
          {'shop_region_id': 31, 'shop_region_name': 'Alexandria'});
      await t.pumpWidget(host(
        Builder(
          builder: (ctx) => TextButton(
            onPressed: () => showOutOfRegionDialog(ctx, err),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.text('This shop is in another area'), findsOneWidget);
      expect(
          find.text('This shop is in Alexandria. Switch your area to order from it.'),
          findsOneWidget);
      expect(find.text('Move my area to Alexandria'), findsOneWidget);
      // مفيش نص عربي من السيرفر في الواجهة الإنجليزية
      expect(find.textContaining('المحل ده في'), findsNothing);
    });
  });
}
