// مولّد لقطات — **مش اختبار**.
//
// الملف ده مبيعملش أي تأكيد (مفيش expect)، فمينفعش يتقرأ على إنه «التحقق
// البصري عدّى». اللي بيتأكد فعليًا من اتجاه السهم بالبكسل هو
// test/chevron_direction_test.dart. الملف ده بيولّد PNG لكل شاشة عربية
// (ومكان كل سهم) عشان المراجعة البشرية/التسليم بس.
//
// تحقق بصري من اتجاه أسهم التنقل في الوضع العربي (RTL).
// بيحفظ لقطة PNG لكل شاشة (افتراضيًا في مجلد مؤقت، أو CHEVRON_SHOTS_DIR)
// ويطبع مكان كل سهم.
//   flutter test tool/chevron_shots.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/guest_gate.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/about_page.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/delivery.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:concept_a/screens/market_hub.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/screens/pharmacy_storefront.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart' show ForwardChevron, BackChevron;
// نفس helper التستات: مسار خط الأيقونات من FLUTTER_ROOT (مفيش مسار مثبّت).
import '../test/icon_font.dart';

const _shotKey = Key('shot');
// مكان اللقطات: افتراضيًا مجلد مؤقت، وينفع تغيّره بـ CHEVRON_SHOTS_DIR.
final Directory _outDir = Directory(
    Platform.environment['CHEVRON_SHOTS_DIR'] ?? '${Directory.systemTemp.path}/chevrons')
  ..createSync(recursive: true);

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

Widget _frame(Widget child) => RepaintBoundary(
      key: _shotKey,
      child: MaterialApp(
        theme: AppTheme.light,
        // لغة عربية على مستوى التطبيق كله: كده الشيتات والمسارات المدفوعة
        // (زي منتقي المنطقة) بتطلع RTL كمان، مش الشاشة الأولى بس.
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: child,
      ),
    );

Future<void> _boot(WidgetTester t) async {
  // path_provider مش موجود في التست: بنرجّع مسار مؤقت عشان سجل الأخطاء
  // (AppCauseLog) يقدر يكتب ومنكسرش فتح الشيتات.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => Directory.systemTemp.path);
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  await loadMaterialIcons();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0; // منطقي 430×932، واللقطة بضرب 2
  addTearDown(t.view.reset);
}

/// بيحفظ اللقطة ويطبع مكان كل سهم على الشاشة.
/// استثناءات بيئة التست (plugins ناقصة/overflow) مش جزء من الشكل، بنستهلكها
/// عشان التست يكمّل ونشوف اللقطة.
void _drain(WidgetTester t) {
  for (var i = 0; i < 12; i++) {
    if (t.takeException() == null) return;
  }
}

Future<void> _shot(WidgetTester t, String name, {double h = 932}) async {
  _drain(t);
  // بعض التيستات بتفتح شيت/مسار بيغيّر الـ view: بنثبّت المقاس قبل اللقطة.
  // h أكبر = شاشة أطول عشان الأسهم اللي تحت الطية تبان برضه.
  t.view.physicalSize = Size(430, h);
  t.view.devicePixelRatio = 1.0;
  await t.pump();
  if (h != 932) name = '$name-tall';
  final arrows = <String>[];
  for (final f in find.byType(ForwardChevron).evaluate()) {
    final w = f.widget as ForwardChevron;
    arrows.add('تقدّم${w.outlined ? "(outlined)" : ""}@${t.getRect(find.byWidget(w))}'
        ' cp=${_iconCp(f)} dir=${Directionality.of(f)}');
  }
  for (final f in find.byType(BackChevron).evaluate()) {
    final w = f.widget as BackChevron;
    arrows.add('رجوع${w.outlined ? "(outlined)" : ""}@${t.getRect(find.byWidget(w))}'
        ' cp=${_iconCp(f)} dir=${Directionality.of(f)}');
  }
  // ignore: avoid_print
  print('SHOT $name arrows=${arrows.length} :: ${arrows.join(" | ")}');
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_shotKey));
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    File('${_outDir.path}/$name.png')
        .writeAsBytesSync(data!.buffer.asUint8List());
  });
}

void main() {
  setUp(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.activeRegion = null;
  });

  tearDown(() {
    live.active = false;
    live.guest = false;
    live.client.token = null;
    live.activeRegion = null;
  });

  testWidgets('theme — SectionHeader action', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(Scaffold(
      backgroundColor: AppColors.bg,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          SectionHeader(
              title: 'أحدث الإعلانات',
              action: 'شوف الكل',
              onAction: () {}),
          const SizedBox(height: 24),
          SectionHeader(
              title: 'صيدليات في منطقتك',
              action: 'الكل',
              onAction: () {},
              actionColor: AppColors.orangeDark),
        ]),
      ),
    )));
    await t.pump();
    await _shot(t, '01-theme-sectionheader');
  });

  testWidgets('market_hub', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(Scaffold(
        backgroundColor: AppColors.bg, body: MarketHubTab(cart: CartModel()))));
    await t.pump(const Duration(milliseconds: 200));
    await _shot(t, '02-market_hub');
  });

  testWidgets('about_page', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(const AboutPage()));
    await t.pump(const Duration(milliseconds: 200));
    await _shot(t, '03-about_page');
  });

  testWidgets('profile — زائر (بانر الدخول)', (t) async {
    await _boot(t);
    live.guest = true;
    await t.pumpWidget(_frame(Scaffold(
        backgroundColor: AppColors.bg, body: ProfileTab(onLogout: () {}))));
    await t.pump(const Duration(milliseconds: 300));
    await _shot(t, '04-profile-guest');
    await _shot(t, '04-profile-guest', h: 1600);
  });

  testWidgets('profile — مسجّل (صفوف الحساب)', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/me')) {
            return _j('{"id":1,"name":"عميل","phone":"01000000000",'
                '"role":"customer","region_id":3}');
          }
          return _j('{"items":[]}');
        }));
    live.client.token = 'test-token';
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    await t.pumpWidget(_frame(Scaffold(
        backgroundColor: AppColors.bg, body: ProfileTab(onLogout: () {}))));
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, '05-profile-active');
    await _shot(t, '05-profile-active', h: 1600);
  });

  testWidgets('region — قايمة المناطق فيها مناطق فرعية', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/regions')) {
            return _j('{"items":['
                '{"id":3,"name":"الجيزة","level":"governorate","has_children":true},'
                '{"id":4,"name":"القاهرة","level":"governorate","has_children":true}]}');
          }
          return _j('{"items":[]}');
        }));
    live.active = true;
    live.client.token = 'test-token';
    await t.pumpWidget(_frame(const RegionScreen()));
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.text('أو اختار منطقتك بنفسك'));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, '06-region-manual');
  });

  testWidgets('delivery — صف طلباتي', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async => _j('{"items":[]}')));
    live.client.token = 'test-token';
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    await t.pumpWidget(_frame(const DeliveryPage()));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, '07-delivery');
  });

  testWidgets('my_delivery_orders', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.contains('/delivery/orders')) {
            return _j('[{"id":51,"status":"assigned",'
                '"pickup_text":"الدقي","dropoff_text":"المهندسين",'
                '"courier_name":"مندوب تجربة","fee":25}]');
          }
          return _j('[]');
        }));
    live.client.token = 'test-token';
    live.active = true;
    await t.pumpWidget(_frame(const MyDeliveryOrdersPage()));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, '08-my_delivery_orders');
  });

  testWidgets('delivery_live — كارت المتابعة', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.contains('/delivery/orders')) {
            return _j('[{"id":51,"status":"assigned","pickup_text":"الدقي",'
                '"dropoff_text":"المهندسين","courier_id":9,'
                '"courier_name":"مندوب تجربة","fee":25,"fare_status":"agreed"}]');
          }
          return _j('[]');
        }));
    live.client.token = 'test-token';
    live.active = true;
    await t.pumpWidget(_frame(const DeliveryLiveTrackingPage(orderId: 51)));
    await t.pump(const Duration(milliseconds: 700));
    await _shot(t, '09-delivery_live');
  });

  testWidgets('pharmacy — تاب العميل (ديمو)', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(Scaffold(
        backgroundColor: AppColors.bg,
        body: PharmacyTab(cart: CartModel()))));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, '10-pharmacy-demo');
    await _shot(t, '10-pharmacy-demo', h: 1600);
  });

  testWidgets('pharmacy — مسجّل (صيدليات قريبة)', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.contains('/medical/pharmacies')) {
            return _j('{"items":[{"id":7,"name":"صيدلية النور",'
                '"region":"الدقي","open":true}]}');
          }
          return _j('{"items":[]}');
        }));
    live.client.token = 'test-token';
    live.active = true;
    live.activeRegion = const Region(3, 'الجيزة', level: 1);
    await t.pumpWidget(_frame(Scaffold(
        backgroundColor: AppColors.bg,
        body: PharmacyTab(cart: CartModel()))));
    await t.pump(const Duration(milliseconds: 800));
    await _shot(t, '11-pharmacy-live');
    await _shot(t, '11-pharmacy-live', h: 1600);
  });

  testWidgets('pharmacy_storefront — هيدر الصيدلية (زرار رجوع)', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(PharmacyStorefrontPage(
        pharmacy: const Pharmacy('صيدلية النور', 'الدقي'),
        cart: CartModel())));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, '12-pharmacy_storefront');
  });

  testWidgets('circle_home', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(const CircleHomePage()));
    await t.pump(const Duration(milliseconds: 400));
    await _shot(t, '13-circle_home');
    await _shot(t, '13-circle_home', h: 1600);
  });

  testWidgets('join — منتقي المنطقة (رجوع + مناطق فرعية)', (t) async {
    await _boot(t);
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          final p = req.url.path;
          if (p.endsWith('/regions')) {
            return _j('{"items":['
                '{"id":3,"name":"الجيزة","level":"governorate","has_children":true}]}');
          }
          return _j('{"items":[]}');
        }));
    live.active = true;
    live.client.token = 'test-token';
    await t.pumpWidget(_frame(Scaffold(
      backgroundColor: AppColors.bg,
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: RegionPickerField(onPicked: (_) {}),
      ),
    )));
    await t.pump(const Duration(milliseconds: 200));
    await t.tap(find.text('اختار منطقتك'));
    await t.pump(const Duration(milliseconds: 700));
    // ننزل جوه «الجيزة» عشان يظهر سهم الرجوع في هيدر الشيت + صف فرعي بسهم تقدّم.
    try {
      await t.pumpAndSettle(const Duration(milliseconds: 50));
    } catch (_) {}
    _drain(t);
    // نضغط على صف «الجيزة» من مكان سهمه (الصف نفسه مش ListTile من material).
    if (find.byType(ForwardChevron).evaluate().isNotEmpty) {
      await t.tapAt(t.getCenter(find.byType(ForwardChevron).first));
      await t.pump(const Duration(milliseconds: 400));
      try {
        await t.pumpAndSettle(const Duration(milliseconds: 50));
      } catch (_) {}
      _drain(t);
    }
    await _shot(t, '14-join-picker');
  });

  testWidgets('guest_gate — رسالة لازم تسجيل دخول', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(Scaffold(
      backgroundColor: AppColors.bg,
      body: Builder(
        builder: (ctx) => Center(
          child: ElevatedButton(
            onPressed: () => showLoginRequired(ctx, action: 'إضافة إعلان'),
            child: const Text('جرّب فعل'),
          ),
        ),
      ),
    )));
    await t.tap(find.text('جرّب فعل'));
    await t.pump(const Duration(milliseconds: 500));
    await _shot(t, '15-guest_gate');
  });
}


String _iconCp(Element e) {
  String? found;
  void visit(Element el) {
    if (found != null) return;
    final w = el.widget;
    if (w is Icon) {
      found = w.icon?.codePoint.toRadixString(16);
      return;
    }
    el.visitChildren(visit);
  }

  e.visitChildren(visit);
  return found ?? '?';
}
