// شريط «صيدليات قريبة منك» لازم يبقى مربوط بمنطقة الطلب الحالية زي شريط
// المحلات بالظبط (pharmaciesForRegion في med_sections.dart، مراجعة 8 ديسمبر
// 2026): بعد تغيير المنطقة ممنوع تفضل شرائح صيدليات المنطقة القديمة معروضة،
// وأثناء تحميل المنطقة الجديدة لازم يظهر مؤشر تحميل، ولو التحميل فشل لازم
// رسالة خطأ وزرار إعادة محاولة مش بيانات قديمة.
//
// نفس نمط test/region_change_refreshes_home_lists_test.dart (اللي بيغطي
// المحلات)، بس على شريط الصيدليات.
//   flutter test test/pharmacy_strip_region_test.dart
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/home.dart';

/// سيرفر وهمي: منطقة 3 (الدقي) فيها صيدلية، منطقة 7 (الهرم) فيها صيدلية تانية.
class PharmacyRegionApi extends api.LaqinoApi {
  PharmacyRegionApi() : super(base: 'http://127.0.0.1:9');

  int? savedRegion;
  final List<int?> pharmacyRegionCalls = [];

  /// زمن شبكة واقعي لنداء الصيدليات.
  Duration pharmaciesDelay = const Duration(milliseconds: 120);

  /// لو مش null: نداء صيدليات منطقة 7 بيستنى لحد ما يتحل (شبكة بطيئة).
  Completer<void>? holdRegion7;

  /// لو true: تحميل منطقة 7 بيفشل (الشبكة وقعت بعد التحويل).
  bool failRegion7 = false;

  @override
  Future<dynamic> raw(String method, String path,
      [Map? body, Map<String, String>? headers]) async {
    if (method == 'POST' && path == '/me/region') {
      savedRegion = (body?['region_id'] as num?)?.toInt();
      return {'ok': true};
    }
    if (method == 'GET' && path.startsWith('/regions')) {
      return [
        {'id': 3, 'level': 'zone', 'slug': 'dokki', 'name_ar': 'الدقي', 'is_active': true},
        {'id': 7, 'level': 'zone', 'slug': 'haram', 'name_ar': 'الهرم', 'is_active': true},
      ];
    }
    return super.raw(method, path, body, headers);
  }

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    pharmacyRegionCalls.add(regionId);
    if (pharmaciesDelay > Duration.zero) {
      await Future<void>.delayed(pharmaciesDelay);
    }
    if (regionId == 7 && holdRegion7 != null) await holdRegion7!.future;
    if (regionId == 7 && failRegion7) throw Exception('network down');
    if (regionId == 3) {
      return [
        {
          'id': 501,
          'name_ar': 'صيدلية الدقي',
          'region_name': 'الدقي',
          'is_open': true,
        }
      ];
    }
    if (regionId == 7) {
      return [
        {
          'id': 502,
          'name_ar': 'صيدلية الهرم',
          'region_name': 'الهرم',
          'is_open': true,
        }
      ];
    }
    return const [];
  }

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async =>
      const [];

  @override
  Future<List> shopTypes() async => const [];

  @override
  Future<List<api.Category>> categories() async => const [];

  @override
  Future<List> homeCampaigns() async => const [];

  @override
  Future<List?> homeSections() async => const [];
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

/// بيفضل يبمب لحد ما العنصر يظهر (أو نخلص محاولات).
Future<void> waitFor(WidgetTester t, Finder f, {int tries = 40}) async {
  for (var i = 0; i < tries; i++) {
    if (f.evaluate().isNotEmpty) return;
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<void> fonts(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(1400, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

const dokki = Region(3, 'الدقي', level: 3);
const haram = Region(7, 'الهرم', level: 3);

Future<PharmacyRegionApi> start(WidgetTester t) async {
  await fonts(t);
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fake = PharmacyRegionApi();
  live.client = fake;
  live.active = true;
  live.gpsRegionTried = true;
  live.activeRegion = dokki;
  // تصفير قوايم وحالة الاختبار اللي قبله: الحالة في live مشتركة بين التستات.
  live.nearbyPharmacies = const <Map>[];
  live.pharmaciesLoadedFor = null;
  live.shopsLoadedFor = null;
  live.marketLoadedFor = null;
  live.nearbyLoading = false;
  live.nearbyFailed = false;
  restaurants = <Restaurant>[];
  addTearDown(() {
    live.active = false;
    live.activeRegion = null;
    live.nearbyPharmacies = const <Map>[];
    live.pharmaciesLoadedFor = null;
    live.nearbyLoading = false;
    live.nearbyFailed = false;
    restaurants = <Restaurant>[];
  });
  return fake;
}

Future<void> openHome(WidgetTester t) async {
  await t.pumpWidget(
      host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
  await t.pump(const Duration(milliseconds: 1000)); // مؤقّت هيكل التحميل
  await waitFor(t, find.text('صيدلية الدقي'));
}

void main() {
  testWidgets('تحويل المنطقة: صيدليات الدقي تختفي وصيدليات الهرم تظهر',
      (t) async {
    final fake = await start(t);
    await openHome(t);
    expect(fake.pharmacyRegionCalls.last, 3);
    expect(find.text('صيدلية الدقي'), findsOneWidget,
        reason: 'قبل التحويل: صيدلية الدقي ظاهرة في «صيدليات قريبة منك»');

    // تحويل المنطقة زي شاشة المنطقة بالظبط (live.saveRegion).
    await t.runAsync(() => live.saveRegion(haram));
    await settle(t);

    expect(fake.savedRegion, 7, reason: 'المنطقة اتحفظت على السيرفر');
    expect(fake.pharmacyRegionCalls.last, 7,
        reason: 'صيدليات المنطقة الجديدة اتحمّلت');
    expect(find.text('صيدلية الدقي'), findsNothing,
        reason: 'العيب: صيدلية المنطقة القديمة فضلت معروضة بعد التحويل');
    expect(find.text('صيدلية الهرم'), findsOneWidget,
        reason: 'شريط الصيدليات بيعرض صيدليات المنطقة الجديدة');
  });

  testWidgets('أثناء تحميل المنطقة الجديدة: شرائح الصيدليات القديمة بتختفي وفيه مؤشر تحميل',
      (t) async {
    final fake = await start(t);
    await openHome(t);
    expect(find.text('صيدلية الدقي'), findsOneWidget);

    // شبكة بطيئة: رد صيدليات الهرم بيتعلّق لحد ما إحنا نحلّه.
    fake.holdRegion7 = Completer<void>();
    unawaited(live.saveRegion(haram));
    // نستنى التحويل نفسه يكمل (POST + تصفير القوايم + بداية التحميل)
    // من غير ما نستنى رد الصيدليات.
    for (var i = 0; i < 10; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 40));
      if (fake.pharmacyRegionCalls.isNotEmpty &&
          fake.pharmacyRegionCalls.last == 7 &&
          live.nearbyLoading) {
        break;
      }
    }
    await t.pump(const Duration(milliseconds: 20));

    expect(find.text('صيدلية الدقي'), findsNothing,
        reason: 'العيب: شرائح الدقي فضلت معروضة أثناء تحميل صيدليات الهرم');
    expect(find.byKey(const Key('home_strip_pharmacies_loading')), findsOneWidget,
        reason: 'الشريط يعرض مؤشر تحميل لحد ما صيدليات المنطقة الجديدة توصل');

    // الرد البطيء يوصل: الصيدليات الجديدة تظهر.
    fake.holdRegion7!.complete();
    await waitFor(t, find.text('صيدلية الهرم'));
    await settle(t);
    expect(find.byKey(const Key('home_strip_pharmacies_loading')), findsNothing);
    expect(find.text('صيدلية الهرم'), findsOneWidget);
    expect(find.text('صيدلية الدقي'), findsNothing);
  });

  testWidgets('المنطقة بتتغيّر من مسار تاني (resolveRegion) من غير تفريغ القوايم: ممنوع تظهر صيدليات المنطقة القديمة',
      (t) async {
    final fake = await start(t);
    await openHome(t);
    expect(find.text('صيدلية الدقي'), findsOneWidget);
    expect(live.pharmaciesLoadedFor, 3);

    // resolveRegion بتحصل من مسارات تانية (بداية التطبيق، /me، لينك) وبتحط
    // المنطقة من غير ما تفرّغ القوايم — القوايم هنا لسه صيدليات منطقة 3.
    await t.runAsync(() => live.resolveRegion(7));
    await t.pump(const Duration(milliseconds: 50));

    expect(live.activeRegion?.id, 7, reason: 'المنطقة بقت الهرم');
    expect(find.text('صيدلية الدقي'), findsNothing,
        reason: 'العيب: صيدليات الدقي ظاهرة والشاشة بتقول إن المنطقة الهرم');
  });

  testWidgets('فشل تحميل صيدليات المنطقة الجديدة: رسالة خطأ وزرار إعادة المحاولة مش بيانات قديمة',
      (t) async {
    final fake = await start(t);
    await openHome(t);
    expect(find.text('صيدلية الدقي'), findsOneWidget);

    fake.failRegion7 = true;
    await t.runAsync(() => live.saveRegion(haram));
    await settle(t);

    expect(live.nearbyFailed, isTrue, reason: 'تحميل صيدليات الهرم فشل فعلاً');
    expect(find.text('صيدلية الدقي'), findsNothing,
        reason: 'العيب: بيانات الدقي فضلت معروضة بعد فشل تحميل الهرم');
    expect(find.byKey(const Key('home_strip_pharmacies_error')), findsOneWidget,
        reason: 'لازم تظهر رسالة «تعذّر التحميل» على شريط الصيدليات');
    expect(find.byKey(const Key('home_strip_pharmacies_retry')), findsOneWidget,
        reason: 'زرار إعادة المحاولة موجود');

    // إعادة المحاولة بعد رجوع الشبكة بتحمّل صيدليات الهرم.
    fake.failRegion7 = false;
    await t.tap(find.byKey(const Key('home_strip_pharmacies_retry')));
    await waitFor(t, find.text('صيدلية الهرم'));
    await settle(t);
    expect(find.byKey(const Key('home_strip_pharmacies_error')), findsNothing);
    expect(find.text('صيدلية الهرم'), findsOneWidget);
    expect(find.text('صيدلية الدقي'), findsNothing);
  });
}
