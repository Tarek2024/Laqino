// Connected verification for WhatsApp register verification + password reset.
// Needs a LOCAL main server with LAQINO_WA_VERIFY=1 (default) and an admin:
//   API_URL=http://127.0.0.1:8099 ADMIN_PHONE=01000000001 ADMIN_PASS=AdminPass123 flutter test test/auth_verify_ui_test.dart
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/verify_phone.dart';
import 'package:concept_a/screens/reset_password.dart';

/// Runs real socket I/O in the real zone so widget-initiated requests work under the test binding.
class RealZoneClient extends http.BaseClient {
  final Zone zone;
  final http.Client inner = http.Client();
  RealZoneClient(this.zone);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) => zone.run(() => inner.send(r));
}

Widget host(Widget Function(BuildContext) open, ValueNotifier<bool?> res) =>
    MaterialApp(
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Builder(
                builder: (c) => Scaffold(
                    body: Center(
                        child: ElevatedButton(
                            key: const Key('open'),
                            onPressed: () async {
                              res.value = await Navigator.push<bool>(
                                  c,
                                  MaterialPageRoute(
                                      builder: (_) => Directionality(
                                          textDirection: TextDirection.rtl,
                                          child: open(c))));
                            },
                            child: const Text('open')))))));

Future<void> wait(WidgetTester t, int ms) async {
  await t.runAsync(() => Future.delayed(Duration(milliseconds: ms)));
  await t.pump(const Duration(milliseconds: 100));
}

/// Fires the screen's 3s poll timer (fake clock) and lets the real HTTP finish.
Future<void> poll(WidgetTester t) async {
  for (var i = 0; i < 3; i++) {
    await t.pump(const Duration(seconds: 3));
    await wait(t, 700);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final url = Platform.environment['API_URL'];
  final ap = Platform.environment['ADMIN_PHONE'] ?? '', apw = Platform.environment['ADMIN_PASS'] ?? '';
  final skip = url == null ? 'set API_URL' : null;
  testWidgets('register + reset flows against main', (t) async {
    HttpOverrides.global = null;
    t.view.physicalSize = const Size(900, 2600);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final stamp = DateTime.now().millisecondsSinceEpoch % 100000000;
    final phone = '010${stamp.toString().padLeft(8, '0')}';
    final admin = api.LaqinoApi(base: url!);
    await t.runAsync(() => admin.login(ap, apw));
    final rz = (await t.runAsync(() async => Zone.current))!;
    live.client = api.LaqinoApi(base: url, client: RealZoneClient(rz));
    final anon = api.LaqinoApi(base: url);

    // 1) register blocked without verification
    final e403 = await t.runAsync(() async {
      try {
        await anon.register(phone, 'اختبار', 'password1');
        return null;
      } on api.ApiError catch (e) {
        return e;
      }
    });
    expect(e403!.status, 403);
    expect(e403.message, 'تحقق من رقمك عبر واتساب أولًا');

    // 2) verify screen: shows the code + wa link, flips after admin confirm
    final res = ValueNotifier<bool?>(null);
    await t.pumpWidget(host(
        (_) => VerifyPhoneScreen(phone: phone, purpose: 'register'), res));
    await t.tap(find.byKey(const Key('open')));
    await t.pump();
    await wait(t, 1500);
    // الشاشة بتستخدم Text بتاع concept_a/ui.dart مش بتاع material، فالcast
    // المباشر بيرمي TypeError — بنقرا .data ديناميكيًا.
    final code = (t.widget(find.byKey(const Key('verify-code'))) as dynamic).data as String;
    expect(code, matches(r'^\d{6}$'));
    expect(find.textContaining('01017011170'), findsOneWidget); // wa_number from server
    expect(await t.runAsync(() => anon.verifyStatus(phone, 'register')), false);
    await t.runAsync(() => admin.raw('POST', '/admin/verifications/confirm',
        {'phone': phone, 'code': code, 'purpose': 'register'}));
    await poll(t);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(res.value, true, reason: 'screen should pop true once verified');
    expect(await t.runAsync(() => anon.verifyStatus(phone, 'register')), true);

    // 3) register now succeeds (live.register = register + login)
    final err = await t.runAsync(() => live.register(phone, 'اختبار', 'password1'));
    expect(err, isNull);
    final id = (await t.runAsync(() => live.client.me()))!['id'];

    // 4) reset via WhatsApp
    live.client = api.LaqinoApi(base: url, client: RealZoneClient(rz));
    final res2 = ValueNotifier<bool?>(null);
    await t.pumpWidget(host((_) => ResetPasswordScreen(initialPhone: phone), res2));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('reset-pass')), 'newpass123');
    await t.tap(find.byKey(const Key('reset-wa')));
    await t.pump();
    await wait(t, 1500);
    final c2 = (t.widget(find.byKey(const Key('verify-code'))) as dynamic).data as String;
    await t.runAsync(() => admin.raw('POST', '/admin/verifications/confirm',
        {'phone': phone, 'code': c2, 'purpose': 'reset'}));
    await poll(t);
    await wait(t, 1500);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(res2.value, true, reason: 'reset screen closes on success');
    final okNew = await t.runAsync(() => live.login(phone, 'newpass123'));
    expect(okNew, isNull);
    expect(await t.runAsync(() => live.login(phone, 'password1')), isNotNull);

    // 5) reset with admin code
    final rc = await t.runAsync(() => admin.raw('POST', '/admin/users/$id/reset-code', {})) as Map;
    final res3 = ValueNotifier<bool?>(null);
    await t.pumpWidget(host((_) => ResetPasswordScreen(initialPhone: phone), res3));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('reset-code')), '${rc['code']}');
    await t.enterText(find.byKey(const Key('reset-pass')), 'thirdpass99');
    await t.ensureVisible(find.byKey(const Key('reset-admin')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('reset-admin')));
    await wait(t, 1500);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(res3.value, true);
    expect(await t.runAsync(() => live.login(phone, 'thirdpass99')), isNull);
    // one-time: the same code must now fail
    final again = await t.runAsync(() => live.resetPassword(phone, 'fourthpass1', code: '${rc['code']}'));
    expect(again, 'الكود غير صحيح أو منتهي، اطلب كودًا جديدًا من الإدارة');
  }, skip: skip != null);
}
