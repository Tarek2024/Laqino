// لقطات التبديل الفوري: كل تاب قبل التبديل (ar) وبعده (en) في نفس الجلسة.
//   SHOTS_DIR=/downloads/lang-shots flutter test --no-pub test/lang_switch_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart' as app_main;
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/theme.dart';

const _k = Key('shot');
final Directory _dir = Directory(
    Platform.environment['SHOTS_DIR'] ?? '${Directory.systemTemp.path}/lang-shots')
  ..createSync(recursive: true);

Widget _frame(Widget child, int tab) => RepaintBoundary(
      key: _k,
      child: AppLangScope(
        settings: AppSettings.instance,
        child: AnimatedBuilder(
          animation: AppSettings.instance,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.light,
            locale: AppSettings.instance.locale,
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            builder: (context, c) => Directionality(
                textDirection: AppSettings.instance.direction, child: c!),
            home: Scaffold(
              body: child,
              bottomNavigationBar:
                  app_main.AppBottomNav(selectedIndex: tab, onSelect: (_) {}),
            ),
          ),
        ),
      ),
    );

String _iconFont() {
  final root = Platform.environment['FLUTTER_ROOT'];
  const rel = 'bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (root != null && File('$root/$rel').existsSync()) return '$root/$rel';
  final exe = Platform.resolvedExecutable;
  final i = exe.indexOf('/bin/cache/dart-sdk');
  if (i > 0 && File('${exe.substring(0, i)}/$rel').existsSync()) {
    return '${exe.substring(0, i)}/$rel';
  }
  throw StateError('MaterialIcons font not found');
}

Future<void> _boot(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({'app_lang': 'ar', 'app_dark': false});
  await AppSettings.instance.load();
  AppSettings.instance.resetForTest(lang: AppLang.ar);
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final icon = File(_iconFont());
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icon.readAsBytesSync()))))
      .load();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  live.active = false;
}

Future<void> _shot(WidgetTester t, String name, String what) async {
  final e = t.takeException();
  if (e != null) fail('استثناء أثناء رسم «$name»: $e');
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_k));
  await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${_dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  final texts = <String>[];
  for (final el in find.byType(Text).evaluate()) {
    final d = (el.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) texts.add(d.trim());
  }
  // ignore: avoid_print
  print('SHOT $name :: $what :: ${_dir.path}/$name.png :: ${texts.take(25).join(" | ")}');
}

void main() {
  final tabs = <String, Widget Function(CartModel)>{
    '1-home': (c) => HomeTab(
        cart: c, onGoToTab: (_) {}, onBell: null, onUnauthorized: null),
    '2-restaurants': (c) => RestaurantsTab(cart: c),
    '3-market': (c) => MarketTab(cart: c),
    '4-health': (c) => PharmacyTab(cart: c),
    '5-profile': (c) => ProfileTab(onLogout: () {}),
  };
  var i = 0;
  for (final entry in tabs.entries) {
    final tabIndex = i++;
    testWidgets('لقطة ${entry.key} قبل/بعد التبديل', (t) async {
      await _boot(t);
      final cart = CartModel();
      await t.pumpWidget(_frame(entry.value(cart), tabIndex));
      await t.pump(const Duration(milliseconds: 800));
      await _shot(t, '${entry.key}-ar', 'قبل التبديل (عربي)');
      await AppSettings.instance.setLang(AppLang.en);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await _shot(t, '${entry.key}-en', 'بعد التبديل (إنجليزي)');
      await t.pumpWidget(const SizedBox());
    });
  }
}
