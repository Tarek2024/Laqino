// أول فتح: اختيار المنطقة إجباري قبل أي شاشة، والاختيار هو الفلتر على كل القوايم.
import 'package:flutter/widgets.dart';
//   flutter test test/region_first_run_test.dart
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/i18n.dart';

void main() {
  testWidgets('من غير منطقة: شاشة الاختيار بدل التابات، وبعد الاختيار تفتح التابات',
      (t) async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
    await AppSettings.instance.load();
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    live.active = false;
    live.currentRegion = null;
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(const LaqinoConceptA());
    await t.pump();
    await t.tap(find.text('تصفح كضيف'));
    await t.pump();
    await t.pump();

    expect(find.byType(RegionScreen), findsOneWidget,
        reason: 'مفيش منطقة = شاشة الاختيار قبل أي شاشة تانية');
    expect(find.byType(HomeTab), findsNothing, reason: 'مفيش دخول للتابات');

    await t.runAsync(() => live.saveRegion(const Region(5, 'الدقي', level: 3)));
    await t.pump();
    await t.pump();

    expect(find.byType(RegionScreen), findsNothing);
    expect(find.byType(HomeTab), findsOneWidget,
        reason: 'بعد الاختيار الرئيسية تفتح من غير إعادة تشغيل');
    live.currentRegion = null;
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  test('اختيار المنطقة بيعيد تحميل المحلات بـregion_id', () async {
    SharedPreferences.setMockInitialValues({});
    final seen = <Uri>[];
    final client = MockClient((req) async {
      seen.add(req.url);
      if (req.url.path.endsWith('/shops')) {
        return http.Response('{"items":[]}', 200);
      }
      return http.Response('{}', 200);
    });
    live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: client);
    live.active = true;
    live.gpsRegionTried = true;
    live.currentRegion = null;

    await live.loadShops(); // وقت الدخول: لسه مفيش منطقة
    expect(live.shopsNeedRegion, isTrue);
    expect(seen.where((u) => u.path.endsWith('/shops')), isEmpty);

    await live.saveRegion(const Region(7, 'المعادي', level: 3));
    await Future<void>.delayed(const Duration(milliseconds: 300)); // إعادة التحميل بتتشغّل لوحدها بعد الحفظ

    final shopCalls = seen.where((u) => u.path.endsWith('/shops')).toList();
    expect(shopCalls, isNotEmpty, reason: 'القايمة اتحمّلت تاني بعد الاختيار');
    expect(shopCalls.last.queryParameters['region_id'], '7');
    expect(live.shopsNeedRegion, isFalse);
    live.active = false;
    live.currentRegion = null;
  });
}
