// تحذير «لا توجد إشارة اتصال حديثة من التطبيق»: السيرفر بيرجّعه في reasons
// وقت الانقطاع، واللوحة بترسمه. لما النبضة ترجع تنجح لازم التحذير يتشال فورًا
// بدل ما يفضل معروض لحد التحديث الدوري (شفناه حيًا عند مندوب بعد رجوع الشبكة).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';

const _stale = 'لا توجد إشارة اتصال حديثة من التطبيق';

/// عميل مزيف: النبضة تفشل طالما failBeat = true (زي الشبكة المقطوعة)،
/// و/courier/status بيرجّع سبب الانقطاع في الحالتين (زي السيرفر لما لسه
/// ما اتحدّثش) — عشان الاختبار يثبت إن الشيل جه من نجاح النبضة نفسه.
class StaleApi extends api.LaqinoApi {
  StaleApi() : super(base: 'http://127.0.0.1:9');
  bool failBeat = true;
  int beats = 0;
  int beatsOk = 0;

  @override
  Future<Map> courierStatus() async => {
        'status': 'approved',
        'online': !failBeat,
        'receiving': true,
        'region_id': 3,
        'user_id': 900,
        'reasons': const [_stale],
      };
  @override
  Future<Map> courierHeartbeat() async {
    beats++;
    if (failBeat) throw api.ApiError(403, 'الاتصال انقطع');
    beatsOk++;
    return {'ok': true};
  }

  @override
  Future<List> courierOrders() async => [];
  @override
  Future<List> courierAvailable() async => [];
  @override
  Future<Map> courierWallet() async => {'balance': 120};
  @override
  Future<Map> courierStats() async => {'rating_avg': 4.7, 'rating_count': 12};
  @override
  Future<List> courierRatings() async => [];
  @override
  Future<Map> courierSetOnline(bool online) async => {'receiving': online};
}

Widget app() => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: const Directionality(
          textDirection: TextDirection.rtl, child: CourierDashboardScreen()),
    );

Future<void> flush(WidgetTester t, [int rounds = 12]) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> loadFont() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
}

void main() {
  testWidgets('التحذير بيتشال أول ما النبضة ترجع تنجح', (t) async {
    await loadFont();
    final f = StaleApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t, 16);

    // (1) الشبكة مقطوعة: النبضة فاشلة والتحذير ظاهر — نفس اللي شافه المندوب.
    expect(f.beats, greaterThan(0), reason: 'النبضة لازم تتبعت');
    expect(f.beatsOk, 0);
    expect(find.textContaining(_stale), findsOneWidget,
        reason: 'وقت الانقطاع التحذير لازم يظهر');

    // (2) الشبكة رجعت: نبضة جاية بعد 30 ثانية تنجح، والتحذير يختفي فورًا.
    f.failBeat = false;
    await t.pump(const Duration(seconds: 31));
    await flush(t, 6);
    expect(f.beatsOk, greaterThan(0), reason: 'لازم نبضة ناجحة بعد رجوع الشبكة');
    expect(find.textContaining(_stale), findsNothing,
        reason: 'التحذير ما يفضلش معروض بعد نجاح النبضة');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });

  testWidgets('نبضة فاشلة ما بتشيلش التحذير', (t) async {
    await loadFont();
    final f = StaleApi();
    live.client = f;
    live.active = true;
    t.view.physicalSize = const Size(430, 2200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);

    await t.pumpWidget(app());
    await flush(t, 16);
    await t.pump(const Duration(seconds: 31));
    await flush(t, 6);
    expect(f.beatsOk, 0);
    expect(find.textContaining(_stale), findsOneWidget,
        reason: 'طالما النبضة فاشلة السبب لسه صح');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
  });
}
