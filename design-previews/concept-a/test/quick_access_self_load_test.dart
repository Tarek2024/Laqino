// الاختصارات والتابات بتحمّل بنفسها: «كل الصيدليات» مش بتفترض إن تاب صحة اتفتح قبلها.
//   flutter test test/quick_access_self_load_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/med_sections.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi(this.fail) : super(base: 'http://127.0.0.1:9');
  bool fail;
  int calls = 0;

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    calls++;
    if (fail) throw Exception('net');
    return [
      {'id': 3, 'name': 'صيدلية النور', 'region_name': 'الدقي', 'is_open': true}
    ];
  }
}

Future<void> _setup(WidgetTester t, FakeApi f) async {
  SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
  await AppSettings.instance.load();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  live.client = f;
  live.active = true;
  live.gpsRegionTried = true;
  live.currentRegion = const Region(5, 'الدقي', level: 3);
  live.nearbyPharmacies = [];
  live.nearbyFailed = false;
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('كل الصيدليات من الاختصار: بتحمّل لوحدها من غير تاب صحة',
      (t) async {
    final f = FakeApi(false);
    await _setup(t, f);
    await t.pumpWidget(const MaterialApp(home: AllPharmaciesPage(items: [])));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.pump();
    expect(f.calls, 1, reason: 'الصفحة نادت التحميل بنفسها');
    expect(find.text('صيدلية النور'), findsOneWidget);
    live.active = false;
  });

  testWidgets('لو التحميل فشل: خطأ بإعادة محاولة، وبعدها القايمة', (t) async {
    final f = FakeApi(true);
    await _setup(t, f);
    await t.pumpWidget(const MaterialApp(home: AllPharmaciesPage(items: [])));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.pump();
    expect(find.byKey(const Key('pharmacies_error')), findsOneWidget,
        reason: 'مش شاشة فاضية');
    f.fail = false;
    await t.tap(find.byKey(const Key('pharmacies_retry')));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await t.pump();
    await t.pump();
    expect(find.text('صيدلية النور'), findsOneWidget);
    expect(find.byKey(const Key('pharmacies_error')), findsNothing);
    live.active = false;
  });
}
