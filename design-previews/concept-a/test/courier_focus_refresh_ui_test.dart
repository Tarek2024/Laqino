// فتح لوحة المندوب من إشعار طلب جديد: القوايم بتتقرا فورًا، ولو الطلب مش في
// أول رد بنعيد المحاولة بسرعة — مش نستنى الـpoll (15/45 ثانية).
//   flutter test test/courier_focus_refresh_ui_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

class FakeCourierApi extends api.LaqinoApi {
  FakeCourierApi({this.orderAppearsOnCall = 2, this.availableCount = 1})
      : super(base: 'http://127.0.0.1:9');
  final int orderAppearsOnCall; // رقم النداء اللي الطلب بيظهر فيه
  final int availableCount; // كام طلب في القايمة (لاختبار الـscroll)
  int availableCalls = 0;
  int heartbeats = 0;

  @override
  Future<Map> courierStatus() async => {'status': 'approved', 'receiving': true};
  @override
  Future<Map> courierHeartbeat() async {
    heartbeats++;
    return {'ok': true};
  }

  @override
  Future<List> courierAvailable() async {
    availableCalls++;
    if (availableCalls < orderAppearsOnCall) return const [];
    return [
      for (var i = 1; i <= availableCount; i++)
        {'id': i == availableCount ? 55 : 100 + i, 'region_name': 'الجيزة', 'offer_fee': 25, 'expires_in': 300}
    ];
  }

  @override
  Future<List> courierOrders() async => const [];
  @override
  Future<Map> courierWallet() async => {'balance': 0};
  @override
  Future<Map> courierStats() async => const {};
  @override
  Future<List> courierRatings() async => const [];
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> boot(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  t.view.physicalSize = const Size(430, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  testWidgets('إشعار طلب: الطلب بيظهر في أقل من 3 ثواني من غير انتظار الـpoll',
      (t) async {
    await boot(t);
    final f = FakeCourierApi(orderAppearsOnCall: 2);
    live.client = f;
    live.active = true;
    live.canCourier = true;

    await t.pumpWidget(host(const CourierDashboardScreen(focusOrderId: 55)));
    // أول دورة: تحميل الحالة والقوايم.
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }

    expect(f.heartbeats, greaterThanOrEqualTo(1),
        reason: 'النبضة بتتبعت قبل قراءة الطلبات (السيرفر بيرفض القبول لو قديمة)');

    var elapsed = 0;
    while (elapsed < 3000 && find.byKey(const Key('courier_focus_order')).evaluate().isEmpty) {
      await t.pump(const Duration(milliseconds: 250));
      elapsed += 250;
    }

    expect(find.byKey(const Key('courier_focus_order')), findsOneWidget,
        reason: 'الطلب المستهدف ظهر بعد إعادة المحاولة السريعة');
    expect(elapsed, lessThan(3000),
        reason: 'ظهور الطلب أقل من 3 ثواني — مش مستنيين poll 15/45 ثانية');
    expect(f.availableCalls, greaterThanOrEqualTo(2),
        reason: 'اتعملت إعادة قراءة فعلية للقايمة');

    // نخلّي مؤقت الإبراز (2.5 ثانية) يخلص قبل ما الشجرة تتقفل.
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('لو الطلب مش موجود خالص: رسالة واضحة بعد المحاولات', (t) async {
    await boot(t);
    final f = FakeCourierApi(orderAppearsOnCall: 99);
    live.client = f;
    live.active = true;
    live.canCourier = true;

    await t.pumpWidget(host(const CourierDashboardScreen(focusOrderId: 55)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(find.byKey(const Key('courier_focus_status')), findsOneWidget,
        reason: 'حالة تحميل واضحة أثناء المحاولات');

    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }
    expect(find.text('الطلب مش ظاهر في القايمة لسه — اسحب لتحديث'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('طلب متاح لسه ماتحمّلش: المندوب يفضل على تاب «متاح» مش «طلبي الحالي»',
      (t) async {
    await boot(t);
    final f = FakeCourierApi(orderAppearsOnCall: 99);
    live.client = f;
    live.active = true;
    live.canCourier = true;

    // نفس اللي شاشة الإشعارات بتعمله دلوقتي: تاب «متاح» + رقم الطلب.
    await t.pumpWidget(
        host(const CourierDashboardScreen(initialTab: 0, focusOrderId: 55)));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 250));
    }

    expect(find.byKey(const Key('courier_tab_available')), findsOneWidget,
        reason: 'المندوب فضل على تاب «متاح» — هو مكان الطلب المتاح');
    expect(find.byKey(const Key('courier_tab_current')), findsNothing,
        reason: 'مفيش تحويل لتاب «طلبي الحالي» قبل ما الطلب يتحصّل');
    expect(find.text('الطلب مش ظاهر في القايمة لسه — اسحب لتحديث'), findsOneWidget,
        reason: 'الرسالة بتقول إن الطلب لسه مش ظاهر');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الطلب المستهدف رقم 8 من 10: بيتعمله scroll وبيبرز ثم الإبراز يطفي',
      (t) async {
    await boot(t);
    t.view.physicalSize = const Size(430, 800); // شاشة قصيرة عشان القايمة تحتاج scroll
    final f = FakeCourierApi(orderAppearsOnCall: 1, availableCount: 10);
    live.client = f;
    live.active = true;
    live.canCourier = true;

    await t.pumpWidget(host(const CourierDashboardScreen(focusOrderId: 55)));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 50));
    }
    // وقت الأنيميشن بتاع الـscroll
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }

    final card = find.byKey(const Key('courier_focus_order'));
    expect(card, findsOneWidget, reason: 'كارت الطلب المستهدف موجود');

    final rect = t.getRect(card);
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(800),
        reason: 'الكارت ظاهر على الشاشة، مش تحت في القايمة');

    final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(pos.pixels, greaterThan(0), reason: 'القايمة اتعملها scroll فعلًا');

    final lit = t.widget<AppCard>(card).borderColor;
    expect(lit, AppColors.orange, reason: 'الكارت مبروز بعد الفتح');

    // الإبراز بيطفي لوحده بعد شوية
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(t.widget<AppCard>(card).borderColor, isNull,
        reason: 'الإبراز مؤقت مش دائم');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
