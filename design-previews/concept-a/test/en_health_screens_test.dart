// English mode: «ارفع روشتة» screen and the doctors/labs screens must not show
// Arabic, and arguments passed to trArgs must be translated too.
import 'dart:convert';
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart' as m;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/directory_live.dart';

final _ar = RegExp(r'[\u0600-\u06FF]');

List<String> arabicOnScreen(WidgetTester t) {
  final out = <String>[];
  for (final w in t.widgetList<m.Text>(find.byType(m.Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_ar.hasMatch(s)) out.add(s);
  }
  for (final w in t.widgetList<m.TextField>(find.byType(m.TextField))) {
    final h = w.decoration?.hintText ?? '';
    if (_ar.hasMatch(h)) out.add(h);
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(installApiErrorLocalizer);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.en);
  });
  tearDown(() async => AppSettings.instance.setLang(AppLang.ar));

  test('trArgs translates Arabic static arguments, leaves data alone', () {
    expect(trArgs('ابعت {0} ({1} {2})', ['الروشتة', 1, 'صورة']),
        'Send Prescription (1 Photo)');
    expect(trArgs('ابعت {0} ({1} {2})', ['صورة الصنف', 3, 'صور']).contains(RegExp(r'[\u0600-\u06FF]')), false);
    // an Arabic pharmacy name from the server has no key: unchanged
    // بيانات عربي جوه جملة إنجليزي بتتعزل بـ FSI/PDI (الاسم والرقم مع بعض) — الناتج الفعلي للدالة
    expect(trArgs('طلبك من {0}', ['صيدلية الأمل 77']), 'Your order from \u2068صيدلية الأمل 77\u2069');
  });

  test('trArgs leaves arguments untouched in Arabic', () async {
    await AppSettings.instance.setLang(AppLang.ar);
    expect(trArgs('ابعت {0} ({1} {2})', ['الروشتة', 1, 'صورة']), 'ابعت الروشتة (1 صورة)');
  });

  testWidgets('upload screen has no Arabic in English and lays out LTR', (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    final f = XFile.fromData(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='), name: 'a.png');
    await t.pumpWidget(m.MaterialApp(
        locale: const Locale('en'),
        home: Directionality(
            textDirection: TextDirection.ltr,
            child: RxUploadScreen(initialFiles: [f]))));
    await t.pump();
    expect(arabicOnScreen(t), isEmpty);
    expect(find.text('Upload a prescription'), findsOneWidget);
    expect(find.textContaining('Send Prescription (1 Photo)'), findsOneWidget);
    final kinds = t.getTopLeft(find.byKey(const m.Key('rx_kind_rx')));
    final item = t.getTopLeft(find.byKey(const m.Key('rx_kind_item')));
    expect(kinds.dx < item.dx, true, reason: 'LTR: first chip on the left');
  });

  for (final kind in DirectoryKind.values) {
    testWidgets('directory ${kind.name} page has no Arabic in English', (t) async {
      t.view.physicalSize = const Size(430, 900);
      t.view.devicePixelRatio = 1.0;
      live.active = false;
      await t.pumpWidget(m.MaterialApp(
          locale: const Locale('en'),
          home: Directionality(
              textDirection: TextDirection.ltr, child: DirectoryLivePage(kind: kind))));
      await t.pump(const Duration(milliseconds: 300));
      expect(arabicOnScreen(t), isEmpty);
    });
  }
}
