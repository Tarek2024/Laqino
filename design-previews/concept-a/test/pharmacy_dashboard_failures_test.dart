// لوحة الصيدلية: فشل نداء واحد ما يحوّلش اللوحة كلها لشاشة خطأ، و401 معناها
// «الجلسة اتلغت» مش «الحساب مش صيدلية معتمدة».
//
// قبل الإصلاح: catchError في _load كان بيرجّع <dynamic>[false, const []] بينما
// الـthen بيرجّع List<Object>، فالـhandler نفسه كان بيرمي ArgumentError، والنتيجة
// إن لوحة الصيدلية كلها تبقى شاشة خطأ و_refreshLive يسكت.
//   flutter test test/pharmacy_dashboard_failures_test.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakeDashApi extends api.LaqinoApi {
  FakeDashApi() : super(base: 'http://127.0.0.1:9');
  bool failDeliveryRequests = false;
  api.ApiError? inquiriesError;

  @override
  Future<List> providerInquiries() async {
    if (inquiriesError != null) throw inquiriesError!;
    return const [];
  }

  @override
  Future<List> providerPrescriptions() async => const [];

  @override
  Future<List> providerDeliveries() async => const [];

  @override
  Future<List> providerStockList() async => const [];

  @override
  Future<Map> providerIdentityInfo() async => const {};

  @override
  Future<Map> providerDeliveryRequests() async {
    if (failDeliveryRequests) throw Exception('boom');
    return {'enabled': false, 'items': const []};
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: w)),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<FakeDashApi> setup(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakeDashApi();
  live.client = f;
  live.active = true;
  t.view.physicalSize = const Size(430, 3600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  return f;
}

void main() {
  testWidgets('فشل «طلبات التوصيل» ما يحوّلش اللوحة لشاشة خطأ', (t) async {
    final f = await setup(t);
    f.failDeliveryRequests = true;
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);
    expect(find.text('حصل خطأ في تحميل البيانات'), findsNothing);
  });

  testWidgets('401 = جلسة منتهية، مش «الحساب مش صيدلية معتمدة»', (t) async {
    final f = await setup(t);
    f.inquiriesError = api.ApiError(401, 'غير مصرح', 'UNAUTHORIZED');
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);
    expect(find.text('الحساب ده مش مسجل كصيدلية معتمدة — مفيش بيانات للعرض.'),
        findsNothing);
    expect(find.text('انتهت الجلسة، سجّل الدخول تاني.'), findsOneWidget);
  });

  testWidgets('403 = حساب مش صيدلية معتمدة (الرسالة الصادقة)', (t) async {
    final f = await setup(t);
    f.inquiriesError = api.ApiError(403, 'ليس لديك صلاحية', 'FORBIDDEN');
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);
    expect(find.text('الحساب ده مش مسجل كصيدلية معتمدة — مفيش بيانات للعرض.'),
        findsOneWidget);
  });
}
