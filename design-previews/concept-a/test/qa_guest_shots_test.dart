// هارنس لقطات وضع الزائر — بيولّد دليل بصري ويكتبه PNG، أوفلاين بالكامل
// (live.active=false، مفيش سيرفر). الشاشة بتتحط جوه Scaffold لأن InkWell
// بيرمي من غيره، والاستثناء كان بيطلع صندوق أحمر فاضي وبيتقري غلط كعيب في
// التطبيق. من دلوقتي: أي استثناء أثناء الرسم بيفشّل التست (_noRenderErrors).
//   SHOTS_DIR=/tmp/qa-guest flutter test --no-pub test/qa_guest_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/add_listing.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/theme.dart';

const _k = Key('shot');
final Directory _dir = Directory(
    Platform.environment['SHOTS_DIR'] ?? '${Directory.systemTemp.path}/qa-guest')
  ..createSync(recursive: true);

Widget _frame(Widget child) => RepaintBoundary(
      key: _k,
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: child),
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
  throw StateError('MaterialIcons font not found (FLUTTER_ROOT=$root)');
}

Future<void> _boot(WidgetTester t) async {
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
  final icon = File(_iconFont());
  await (FontLoader('MaterialIcons')
        ..addFont(Future.value(ByteData.sublistView(icon.readAsBytesSync()))))
      .load();
  t.view.physicalSize = const Size(430, 932);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  // الزائر: مفيش جلسة، بس عنده منطقة مفعّلة (13).
  live.active = false;
}

/// أي استثناء أثناء الرسم بيفشّل التست. ممنوع يتبلع: استثناء مبلوع بيطلع
/// في اللقطة كصندوق أحمر وبيتقري غلط كعيب في التطبيق.
void _noRenderErrors(WidgetTester t, String where) {
  final e = t.takeException();
  if (e != null) {
    fail('استثناء أثناء رسم «$where»: $e');
  }
}

Future<void> _shot(WidgetTester t, String name, String what) async {
  _noRenderErrors(t, name);
  final boundary = t.renderObject<RenderRepaintBoundary>(find.byKey(_k));
  await t.runAsync(() async {
    final img = await boundary.toImage(pixelRatio: 2);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('${_dir.path}/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
  });
  final texts = <String>[];
  for (final e in find.byType(Text).evaluate()) {
    final d = (e.widget as Text).data;
    if (d != null && d.trim().isNotEmpty) texts.add(d.trim());
  }
  // ignore: avoid_print
  print('SHOT $name :: $what :: ${_dir.path}/$name.png :: texts=${texts.take(40).join(" | ")}');
}

void main() {
  testWidgets('حسابي كضيف', (t) async {
    await _boot(t);
    await t.pumpWidget(_frame(ProfileTab(onLogout: () {})));
    await t.pump(const Duration(milliseconds: 600));
    await _shot(t, '01-profile-guest', 'شاشة حسابي وانت زائر');
    _noRenderErrors(t, '01-profile-guest بعد اللقطة');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('الرئيسية كضيف — بمنطقة 13 مفعّلة', (t) async {
    live.currentRegion = const Region(13, 'الدقي',
        level: 2, pathOverride: 'الجيزة — الدقي');
    await _boot(t);
    live.currentRegion = const Region(13, 'الدقي',
        level: 2, pathOverride: 'الجيزة — الدقي');
    await t.pumpWidget(_frame(HomeTab(
        cart: CartModel(), onGoToTab: (_) {}, onBell: null, onUnauthorized: null)));
    await t.pump(const Duration(seconds: 2));
    await _shot(t, '02-home-guest', 'الرئيسية وانت زائر بمنطقة 13');
    _noRenderErrors(t, '02-home-guest بعد اللقطة');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('إضافة إعلان كضيف', (t) async {
    await _boot(t);
    // شاشة أطول عشان الفورم كله يبان في اللقطة.
    t.view.physicalSize = const Size(430, 1700);
    await t.pumpWidget(_frame(const AddListingScreen()));
    await t.pump(const Duration(milliseconds: 600));
    final phones = <String>[];
    for (final e in find.byType(TextField).evaluate()) {
      final w = e.widget as TextField;
      final txt = w.controller?.text ?? '';
      if (txt.isNotEmpty) phones.add('${w.keyboardType}:$txt');
    }
    // ignore: avoid_print
    print('ADD_LISTING fields=$phones');
    await _shot(t, '03-add-listing-guest', 'إضافة إعلان وانت زائر (رقم التواصل)');
    // الرقم بيبان لما يختار «تليفون».
    final phoneChip = find.text('تليفون');
    if (phoneChip.evaluate().isNotEmpty) {
      await t.tap(phoneChip.first);
      await t.pump(const Duration(milliseconds: 300));
      final vals = <String>[];
      for (final e in find.byType(TextField).evaluate()) {
        final w = e.widget as TextField;
        if ((w.controller?.text ?? '').isNotEmpty) {
          vals.add(w.controller!.text);
        }
      }
      // ignore: avoid_print
      print('ADD_LISTING phone-mode values=$vals');
      await _shot(t, '04-add-listing-guest-phone', 'إضافة إعلان كضيف — وضع «تليفون»');
    }
    await t.pumpWidget(const SizedBox());
  });
}
