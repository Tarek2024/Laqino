// _RxReservations كان بيعمل FutureBuilder(future: ...) جوه build، فكل إعادة
// بناء (ومنها تبديل اللغة) بتعمل طلب GET جديد. التست ده بيثبت إن النداء
// بيتعمل مرة واحدة مهما بدّلت اللغة، وإنه بيتكرر بس لما معرّف الطلب يتغير.
//
//   flutter test test/rx_reservations_fetch_once_test.dart
import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

class _CountingApi extends api.LaqinoApi {
  _CountingApi() : super(base: 'http://127.0.0.1:9');
  int calls = 0;
  String pharmacy = 'صيدلية رقم 1';
  @override
  Future<Map> prescriptionReservation(int id) async {
    calls++;
    return {
      'items': [
        {'pharmacy': pharmacy, 'expires_at': 9999999999}
      ]
    };
  }
}

Widget _app(Widget child) => AppLangScope(
      settings: AppSettings.instance,
      child: AnimatedBuilder(
        animation: AppSettings.instance,
        builder: (context, _) => m.MaterialApp(
          locale: AppSettings.instance.locale,
          theme: AppTheme.build(lightPalette),
          builder: (context, c) => Directionality(
              textDirection: AppSettings.instance.direction, child: c!),
          home: m.Scaffold(body: child),
        ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  testWidgets('نداء الحجوزات مرة واحدة مهما بدّلت اللغة', (t) async {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    final fake = _CountingApi();
    live.client = fake;
    live.active = true;
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(_app(const RxReservations(rxId: 7)));
    await t.pump(const Duration(milliseconds: 100));
    expect(fake.calls, 1, reason: 'النداء الأول');

    // ٣ تبديلات ذهاب وعودة والشاشة مفتوحة
    for (final l in [AppLang.en, AppLang.ar, AppLang.en]) {
      await AppSettings.instance.setLang(l);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(fake.calls, 1, reason: 'التبديل مايعملش طلبات زيادة: ${fake.calls}');

    // نفس المعرّف بدون reload في rebuild جديد: مفيش نداء زيادة
    await t.pumpWidget(_app(const RxReservations(rxId: 7)));
    await t.pump(const Duration(milliseconds: 100));
    expect(fake.calls, 1, reason: 'نفس المعرّف: ${fake.calls}');

    // سحب للتحديث: نفس الـid + reload جديد = نداء جديد والنص بيتحدث
    fake.pharmacy = 'صيدلية رقم 2';
    await t.pumpWidget(_app(const RxReservations(rxId: 7, reload: 1)));
    await t.pump(const Duration(milliseconds: 100));
    expect(fake.calls, 2, reason: 'reload جديد لازم يعمل نداء: ${fake.calls}');
    expect(
        t
            .widgetList<m.Text>(find.byType(m.Text))
            .map((w) => w.data ?? '')
            .any((x) => x.contains('رقم 2')),
        isTrue,
        reason: 'لوحة الحجوزات لازم تتعرض بالبيانات الجديدة');

    // معرّف مختلف: نداء واحد جديد
    await t.pumpWidget(_app(const RxReservations(rxId: 8, reload: 1)));
    await t.pump(const Duration(milliseconds: 100));
    expect(fake.calls, 3, reason: 'معرّف جديد: ${fake.calls}');
  });
}
