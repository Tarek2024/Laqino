// منطقة واحدة في التطبيق كله: العميل يختار الجيزة => المعامل والصيدليات
// والدكاترة والوصول السريع كلهم بيقروا من نفس المصدر (live.activeRegion)
// وبيبعتوا نفس region_id. وأي شاشة بتفتح من الوصول السريع بتفتح على طول
// من غير ما تحتاج زيارة سابقة.
//   flutter test test/region_single_source_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/home.dart';

class FakeRegionApi extends api.LaqinoApi {
  FakeRegionApi() : super(base: 'http://127.0.0.1:9');
  int? labsRegion, doctorsRegion, nearbyRegion, shopsRegion;
  int labsCalls = 0;

  @override
  Future<List> labs({String q = '', int? regionId}) async {
    labsCalls++;
    labsRegion = regionId;
    return [
      {
        'id': 7,
        'name_ar': 'معمل الجيزة',
        'address': 'الهرم',
        'region_name': 'الجيزة',
        'photo_url': null,
      }
    ];
  }

  @override
  Future<List> doctors({String q = '', int? regionId}) async {
    doctorsRegion = regionId;
    return [
      {
        'id': 9,
        'name_ar': 'دكتور الجيزة',
        'specialty': 'أطفال',
        'region_name': 'الجيزة',
        'photo_url': null,
      }
    ];
  }

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    nearbyRegion = regionId;
    return [
      {'id': 5, 'name': 'صيدلية الجيزة', 'address': 'فيصل', 'is_open': true}
    ];
  }

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async {
    shopsRegion = regionId;
    return const [];
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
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

const giza = Region(3, 'الجيزة', level: 1);

void main() {
  testWidgets('اختيار الجيزة: كل شاشة بتقرا نفس المصدر وتبعت 3', (t) async {
    await fonts(t);
    final fake = FakeRegionApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = giza; // زي ما شيت المنطقة بيعمل بالظبط
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });

    // المعامل
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.labs)));
    await settle(t);
    expect(fake.labsRegion, 3, reason: 'المعامل بتبعت منطقة العميل');
    expect(find.text('معمل الجيزة'), findsOneWidget);

    // الدكاترة
    await t.pumpWidget(host(const DirectoryLivePage(kind: DirectoryKind.doctors)));
    await settle(t);
    expect(fake.doctorsRegion, 3);
    expect(find.text('دكتور الجيزة'), findsOneWidget);

    // الصيدليات القريبة (نفس اللي شريط الصيدليات بيستخدمه)
    await t.runAsync(() => live.loadNearbyPharmacies());
    expect(fake.nearbyRegion, 3, reason: 'الصيدليات بتبعت نفس المنطقة');

    // المحلات
    await t.runAsync(() => live.loadShops());
    expect(fake.shopsRegion, 3, reason: 'المحلات بتبعت نفس المنطقة');

    // ومفيش مصدر تاني بيفرّق: userRegionId و listRegionId نفس القيمة.
    expect(live.userRegionId, 3);
    expect(live.listRegionId, 3);
  });

  testWidgets('الوصول السريع بيفتح المعامل على طول من غير زيارة سابقة',
      (t) async {
    await fonts(t);
    final fake = FakeRegionApi();
    live.client = fake;
    live.active = true;
    live.activeRegion = giza;
    addTearDown(() {
      live.active = false;
      live.activeRegion = null;
    });

    // فتح أول مرة: الرئيسية على طول، من غير أي تنقل سابق لتاب «صحة».
    // شاشة عريضة عشان كل تايلات الوصول السريع تتبني (القايمة أفقية وكسولة).
    t.view.physicalSize = const Size(1400, 2400);
    await t.pumpWidget(host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
    await t.pump(const Duration(milliseconds: 1000)); // مؤقّت التحميل في الرئيسية
    await settle(t);

    expect(find.byKey(const Key('quick_access_row'), skipOffstage: false),
        findsOneWidget, reason: 'صف الوصول السريع ظاهر');
    // القايمة أفقية وكسولة: بنمرّر لحد تايل المعامل.
    final row = find.descendant(
        of: find.byKey(const Key('quick_access_row'), skipOffstage: false),
        matching: find.byType(Scrollable, skipOffstage: false),
        skipOffstage: false);
    await t.scrollUntilVisible(
        find.byKey(const Key('qa_labs'), skipOffstage: false), 120,
        scrollable: row.first);
    await t.pump();
    final labsTile = find.byKey(const Key('qa_labs'), skipOffstage: false);
    expect(labsTile, findsOneWidget, reason: 'تايل المعامل ظاهر على الرئيسية');
    await t.tap(labsTile);
    await settle(t);

    expect(find.byType(DirectoryLivePage), findsOneWidget,
        reason: 'التايل بيفتح المعامل مباشرة');
    expect(fake.labsRegion, 3, reason: 'وبنفس منطقة العميل');
    expect(find.text('معمل الجيزة'), findsOneWidget);
  });
}
