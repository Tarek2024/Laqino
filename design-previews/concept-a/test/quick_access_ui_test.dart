// الوصول السريع: دواير بوجهات مباشرة + ترتيب شخصي بعدد الضغطات (محلي).
//   API_URL=http://127.0.0.1:8099 flutter test test/quick_access_ui_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/delivery.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/restaurants.dart';

Future<dynamic> raw(String url, String m, String p, {String? token, Map? body}) async {
  final c = HttpClient();
  final req = await c.openUrl(m, Uri.parse('$url/api$p'));
  req.headers.set('Content-Type', 'application/json');
  if (token != null) req.headers.set('Authorization', 'Bearer $token');
  if (body != null) {
    final b = utf8.encode(jsonEncode(body));
    req.contentLength = b.length;
    req.add(b);
  }
  final res = await req.close();
  final txt = await res.transform(utf8.decoder).join();
  c.close();
  if (res.statusCode >= 400) throw StateError('$m $p -> ${res.statusCode}: $txt');
  return txt.trim().isEmpty ? null : jsonDecode(txt);
}

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('الوصول السريع: كل دايرة تفتح وجهتها، والترتيب بيتغير بعد الضغطات', (t) async {
    if (url == null) {
      // مش pass: التست ده محتاج سيرفر حقيقي (API_URL) عشان يشتغل.
      markTestSkipped('محتاج سيرفر: API_URL مش متظبط');
      return;
    }
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    // خريطة التوصيل (flutter_map) بتطلب path_provider؛ في الاختبار بنرجّع فولدر مؤقت
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (call) async => Directory.systemTemp.path);
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    late api.LaqinoApi cust;
    await t.runAsync(() async {
      Process.runSync('sqlite3', ['/tmp/gaptest/t.db', 'delete from throttle']);
      final adm = await raw(url, 'POST', '/login', body: {'phone': '01000000001', 'password': 'adminpass1'}) as Map;
      await raw(url, 'POST', '/home-sections', token: adm['token'] as String, body: {
        'sections': [
          {'key': 'dlv', 'name': 'x', 'description': 'x', 'visible': true, 'order': 1},
          {'key': 'med', 'name': 'x', 'description': 'x', 'visible': true, 'order': 2},
          {'key': 'souq', 'name': 'x', 'description': 'x', 'visible': true, 'order': 3},
          {'key': 'svc', 'name': 'x', 'description': 'x', 'visible': true, 'order': 4},
        ],
      });
      cust = api.LaqinoApi(base: url);
      await cust.login('01199200001', 'password1');
      live.client = cust;
      live.active = true;
      await live.loadShops();
    });
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1.0;
    int? tab;
    final resets = restaurantsChipReset.value;
    Future<void> settle([int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }
    Future<void> home() async {
      await t.pumpWidget(const SizedBox());
      tab = null;
      await t.pumpWidget(MaterialApp(
          theme: ThemeData(fontFamily: 'Cairo'),
          home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: HomeTab(cart: CartModel(), onGoToTab: (i) => tab = i)))));
      await settle();
    }
    List<String> order() {
      final keys = ['pharm', 'doctors', 'labs', 'rest', 'market', 'dlv'];
      final xs = {for (final k in keys) k: find.byKey(Key('qa_$k'))};
      for (final k in keys) {
        expect(xs[k], findsOneWidget, reason: 'دايرة $k ظاهرة');
      }
      final pos = {for (final k in keys) k: t.getCenter(xs[k]!).dx};
      return ([...keys]..sort((a, b) => pos[b]!.compareTo(pos[a]!))); // RTL: الأيمن = الأول
    }
    Future<void> tapKey(String k) async {
      await t.tap(find.byKey(Key('qa_$k')));
      await settle(6);
      await t.pump(const Duration(seconds: 1));
    }
    await home();
    expect(find.text('الوصول السريع'), findsOneWidget);
    expect(order(), ['pharm', 'doctors', 'labs', 'rest', 'market', 'dlv'], reason: 'الترتيب الافتراضي');
    print('DEFAULT ORDER ${order()}');
    await tapKey('pharm');
    expect(find.byType(AllPharmaciesPage), findsOneWidget, reason: 'صيدليات → كل الصيدليات');
    await home();
    await tapKey('doctors');
    final dd = t.widget<DirectoryLivePage>(find.byType(DirectoryLivePage));
    expect(dd.kind, DirectoryKind.doctors);
    await home();
    await tapKey('labs');
    expect(t.widget<DirectoryLivePage>(find.byType(DirectoryLivePage)).kind, DirectoryKind.labs);
    await home();
    await tapKey('rest');
    expect(tab, 1, reason: 'مطاعم → تاب المحلات');
    expect(restaurantsChipReset.value, greaterThan(resets), reason: 'وبيرجّع شيب مطاعم');
    await home();
    await tapKey('market');
    expect(tab, 2, reason: 'السوق → تاب السوق');
    await home();
    await tapKey('market');
    await home();
    await tapKey('dlv');
    expect(find.byType(DeliveryPage), findsOneWidget, reason: 'اطلب دليفري → DeliveryPage');
    await home();
    final after = order();
    print('ORDER AFTER TAPS $after');
    expect(after.first, 'market', reason: 'السوق اتضغطت مرتين فبقت الأولى');
    expect(after.sublist(1), ['pharm', 'doctors', 'labs', 'rest', 'dlv'], reason: 'التعادل بالترتيب الافتراضي');
    final sp = await SharedPreferences.getInstance();
    print('STORED ${sp.getString('quick_taps_v1')}');
    // العناصر كلها لسه موجودة (مفيش حاجة اتشالت)
    expect(find.byKey(const Key('home_strip_pharmacies'), skipOffstage: false).evaluate().length + find.text('صيدليات قريبة منك', skipOffstage: false).evaluate().length, greaterThan(0));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 25));
  });
}
