// «مفيش نتايج» مكانش لازم تظهر قبل ما الصفحة تحاول أصلًا:
// الصفحة بتحمّل أول ما تفتح، وبتعيد التحميل لما المنطقة تبقى متاحة بعد الفتح
// (حل GPS بياخد ثواني، ولو الصفحة اتفتحت قبله كانت بتقعد على الحالة الفاضية).
// أوفلاين بالكامل: عميل وهمي بيعدّ النداءات.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/med_sections.dart';

class _FakeApi extends api.LaqinoApi {
  _FakeApi() : super(base: 'http://127.0.0.1:9');
  int labCalls = 0;
  int pharmCalls = 0;
  @override
  Future<List> labs({String q = '', int? regionId}) async {
    labCalls++;
    return const [];
  }

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    pharmCalls++;
    lastPharmaciesNeedsRegion = false;
    return const [];
  }
}

Future<void> _boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 1600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.nearbyPharmacies = const [];
  live.nearbyFailed = false;
  live.nearbyLoading = false;
  live.nearbyLoaded = false;
  live.pharmaciesNeedRegion = false;
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Widget _wrap(Widget child) => MaterialApp(
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: child));

void main() {
  testWidgets('المعامل: المنطقة توصل بعد الفتح = الصفحة تحمّل تاني مش تقعد فاضية',
      (t) async {
    await _boot(t);
    final fake = _FakeApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = null; // المنطقة لسه ما اتحلّتش وقت الفتح

    await t.pumpWidget(_wrap(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await _settle(t);
    expect(fake.labCalls, 0, reason: 'من غير منطقة مفيش نداء');
    expect(find.byKey(const Key('directory_need_region'), skipOffstage: false),
        findsOneWidget,
        reason: 'من غير منطقة: نطلبها، مش نقول مفيش نتايج');

    // المنطقة اتحلّت بعد ما الصفحة اتفتحت (GPS) — لازم تحمّل من غير ما المستخدم يخرج ويرجع
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    live.notifyListeners();
    await _settle(t);
    expect(fake.labCalls, 1,
        reason: 'الصفحة بتعيد التحميل أول ما المنطقة تبقى متاحة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('كل الصيدليات: بتحمّل لما الحالة تبقى جاهزة بعد الفتح', (t) async {
    await _boot(t);
    final fake = _FakeApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = null; // المنطقة لسه ما اتحلّتش وقت الفتح

    await t.pumpWidget(_wrap(AllPharmaciesPage(items: const [])));
    await _settle(t);
    expect(fake.pharmCalls, 0, reason: 'من غير منطقة مفيش نداء');
    expect(find.byKey(const Key('pharmacies_need_region'), skipOffstage: false),
        findsOneWidget,
        reason: 'من غير منطقة: نطلبها، مش «مفيش صيدليات»');

    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    live.notifyListeners();
    await _settle(t);
    expect(fake.pharmCalls, 1,
        reason: 'الصفحة بتطلب الصيدليات أول ما live يبقى جاهز');
    expect(live.nearbyLoaded, isTrue,
        reason: 'الحالة بقت «جرّبنا» فالحالة الفاضية مسموحة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
