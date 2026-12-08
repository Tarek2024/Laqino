// عيب مؤكد بضغطات حقيقية على التطبيق (7 ديسمبر 2026، build linux، main 54fa885):
// العميل غيّر منطقته من «الدقي» لـ«الهرم» — الشريحة (pill) اتغيرت فعلًا، لكن
// «مطاعم قريبة منك» في الرئيسية فضلت تعرض محل من الدقي لدقائق، وما اتحدّثتش غير
// لما دخل تاب «صحة» ورجع (أي rebuild غير متعلق بالمنطقة).
// السبب الجذري: شرايط الرئيسية بتحسب قوايمها (rs/pharm) برة الـListenableBuilder
// اللي بيسمع لـlive، فإشعار live بعد إعادة تحميل القوايم مابيعيدش بناء الشريط.
// + مسابقة: رد قديم (منطقة قديمة) كان ممكن يوصل بعد الجديد ويكتب فوقه.
//   flutter test test/region_change_refreshes_home_lists_test.dart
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

/// سيرفر وهمي: منطقة 3 (الدقي) فيها مطعم، منطقة 7 (الهرم) فاضية.
class RegionSwitchApi extends api.LaqinoApi {
  RegionSwitchApi() : super(base: 'http://127.0.0.1:9');
  int? savedRegion;
  final List<int?> shopsRegionCalls = [];
  /// زمن شبكة واقعي لنداء المحلات: من غيره رد القايمة بيوصل قبل ما الرئيسية
  /// تترسم تاني، فالعيب (قايمة قديمة محفوظة) مايظهرش أصلاً.
  Duration shopsDelay = const Duration(milliseconds: 120);
  /// لو مش null: رد منطقة 3 بيستنى لحد ما يتحل (لمحاكاة رد بطيء/قديم).
  Completer<void>? holdRegion3;
  /// لو true: تحميل منطقة 7 بيفشل (شبكة وقعت بعد التحويل).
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
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async {
    shopsRegionCalls.add(regionId);
    if (shopsDelay > Duration.zero) await Future<void>.delayed(shopsDelay);
    if (regionId == 3 && holdRegion3 != null) await holdRegion3!.future;
    if (regionId == 7 && failRegion7) throw Exception('network down');
    if (regionId == 3) {
      return [
        api.Shop(11, 'محل الدقي', 'مطاعم', 'الدقي', 'شارع التحرير', true, 4,
            null, null,
            typeId: 1)
      ];
    }
    return const [];
  }

  @override
  Future<List> shopTypes() async => [
        {'id': 1, 'slug': 'restaurants', 'name_ar': 'مطاعم'}
      ];

  @override
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async =>
      const [];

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

Future<RegionSwitchApi> start(WidgetTester t) async {
  await fonts(t);
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fake = RegionSwitchApi();
  live.client = fake;
  live.active = true;
  live.gpsRegionTried = true;
  live.activeRegion = dokki;
  restaurants = <Restaurant>[];
  addTearDown(() {
    live.active = false;
    live.activeRegion = null;
    restaurants = <Restaurant>[];
  });
  return fake;
}

void main() {
  testWidgets('تغيير المنطقة بيعيد تحميل شرايط الرئيسية فورًا (من غير زيارة تاب)',
      (t) async {
    final fake = await start(t);
    await t.pumpWidget(
        host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
    await t.pump(const Duration(milliseconds: 1000)); // مؤقّت هيكل التحميل
    await settle(t);
    expect(fake.shopsRegionCalls.last, 3);
    expect(find.text('محل الدقي'), findsOneWidget,
        reason: 'قبل التحويل: محل الدقي ظاهر في «مطاعم قريبة منك»');

    // تحويل المنطقة زي شاشة المنطقة بالظبط (live.saveRegion).
    await t.runAsync(() => live.saveRegion(haram));
    await settle(t);

    expect(fake.savedRegion, 7, reason: 'المنطقة اتحفظت على السيرفر');
    expect(fake.shopsRegionCalls.last, 7, reason: 'القوايم اتعاد تحميلها بمنطقة الهرم');
    expect(find.text('محل الدقي'), findsNothing,
        reason: 'العيب: محل الدقي فضل ظاهر بعد التحويل');
    expect(find.text('مفيش مطاعم في منطقتك لسه'), findsOneWidget,
        reason: 'الهرم فاضي: الشريط يعرض حالة «مفيش» فورًا');
  });

  testWidgets('ضغطات حقيقية: شريحة المنطقة ← شاشة المنطقة ← اختيار ← تأكيد ← الشريط اتحدّث',
      (t) async {
    final fake = await start(t);
    await t.pumpWidget(
        host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
    await t.pump(const Duration(milliseconds: 1000));
    await settle(t);
    expect(find.text('محل الدقي'), findsOneWidget);

    // 1) ضغطة على شريحة المنطقة في الهيدر (نفس مسار العميل).
    await t.tap(find.byIcon(Icons.location_on_outlined).first);
    await settle(t);
    expect(find.text('فين توصلك؟'), findsOneWidget, reason: 'شاشة المنطقة فتحت');

    // 2) «أو اختار منطقتك بنفسك» ← قايمة المناطق من السيرفر.
    await t.tap(find.text('أو اختار منطقتك بنفسك'));
    await settle(t);
    expect(find.text('الهرم'), findsWidgets, reason: 'مناطق السيرفر ظهرت');

    // 3) اختيار «الهرم» ثم التأكيد.
    await t.tap(find.text('الهرم').last);
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('أيوه، دي منطقتي'));
    await settle(t);

    // 4) رجعنا للرئيسية والقوايم بقت منطقة الهرم.
    expect(fake.savedRegion, 7, reason: 'المنطقة اتحفظت على السيرفر من الشاشة');
    expect(find.text('محل الدقي'), findsNothing,
        reason: 'العيب: محل الدقي فضل ظاهر بعد ما العميل أكّد الهرم من الشاشة');
    expect(find.text('مفيش مطاعم في منطقتك لسه'), findsOneWidget);
  });

  testWidgets('رد قديم بطيء من المنطقة السابقة مايكتبش فوق قوايم المنطقة الجديدة',
      (t) async {
    final fake = await start(t);
    fake.holdRegion3 = Completer<void>();
    // أول تحميل للدقي بيتعلّق (شبكة بطيئة).
    unawaited(live.loadShops());
    await settle(t);

    // المستخدم حوّل للهرم قبل ما رد الدقي يرجع.
    await t.runAsync(() => live.saveRegion(haram));
    await settle(t);
    expect(restaurants, isEmpty, reason: 'قوايم الهرم الفاضية اتحمّلت');

    // دلوقتي رد الدقي القديم يرجع.
    fake.holdRegion3!.complete();
    await settle(t);
    expect(restaurants, isEmpty,
        reason: 'رد قديم من منطقة سابقة ممنوع يكتب فوق قوايم المنطقة الحالية');
  });

  // مراجعة 8 ديسمبر 2026: العيب كان إن الشيبس القديمة تفضل معروضة طول مدة
  // تحميل المنطقة الجديدة (وفي حالة الفشل تفضل للأبد من غير رسالة خطأ).
  testWidgets('أثناء تحميل المنطقة الجديدة: شيبس المنطقة القديمة بتختفي وفيه مؤشر تحميل',
      (t) async {
    final fake = await start(t);
    await t.pumpWidget(
        host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
    await t.pump(const Duration(milliseconds: 1000));
    await settle(t);
    expect(find.text('محل الدقي'), findsOneWidget);

    fake.shopsDelay = const Duration(milliseconds: 400); // شبكة بطيئة
    await t.runAsync(() => live.saveRegion(haram));
    await t.pump(const Duration(milliseconds: 20)); // إطار واحد: رد الهرم لسه ما وصلش

    expect(find.text('محل الدقي'), findsNothing,
        reason: 'العيب: شيبس الدقي فضلت معروضة أثناء تحميل الهرم');
    expect(find.byKey(const Key('home_strip_restaurants_loading')), findsOneWidget,
        reason: 'الشريط يعرض مؤشر تحميل لحد ما قوايم المنطقة الجديدة توصل');

    // نستنى الرد البطيء (400 مللي) يوصل.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await settle(t);
    expect(find.byKey(const Key('home_strip_restaurants_loading')), findsNothing);
    expect(find.text('مفيش مطاعم في منطقتك لسه'), findsOneWidget);
  });

  testWidgets('فشل تحميل المنطقة الجديدة: رسالة خطأ وزرار إعادة المحاولة مش بيانات قديمة',
      (t) async {
    final fake = await start(t);
    await t.pumpWidget(
        host(Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (_) {}))));
    await t.pump(const Duration(milliseconds: 1000));
    await settle(t);
    expect(find.text('محل الدقي'), findsOneWidget);

    fake.failRegion7 = true;
    await t.runAsync(() => live.saveRegion(haram));
    await settle(t);

    expect(live.shopsFailed, isTrue, reason: 'تحميل الهرم فشل فعلاً');
    expect(find.text('محل الدقي'), findsNothing,
        reason: 'العيب: بيانات الدقي فضلت معروضة بعد فشل تحميل الهرم');
    expect(find.byKey(const Key('home_strip_restaurants_error')), findsOneWidget,
        reason: 'لازم تظهر رسالة «تعذّر التحميل»');
    expect(find.text('تعذّر التحميل'), findsWidgets);
    expect(find.byKey(const Key('home_strip_restaurants_retry')), findsOneWidget,
        reason: 'زرار إعادة المحاولة موجود');

    // إعادة المحاولة بعد رجوع الشبكة بتحمّل قوايم الهرم من جديد.
    fake.failRegion7 = false;
    await t.tap(find.byKey(const Key('home_strip_restaurants_retry')));
    await settle(t);
    expect(find.byKey(const Key('home_strip_restaurants_error')), findsNothing);
    expect(find.text('مفيش مطاعم في منطقتك لسه'), findsOneWidget);
  });
}
