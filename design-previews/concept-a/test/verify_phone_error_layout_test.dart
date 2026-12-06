// شاشة تأكيد الرقم لما الرقم متسجل بالفعل: الرسالة وزرار «حاول من جديد»
// لازم يكونوا في النص، مش ملزوقين في الشمال.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/verify_phone.dart';

class FakeApi extends api.LaqinoApi {
  FakeApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> verifyStart(String phone, String purpose) async =>
      throw api.ApiError(409, 'الرقم مسجل بالفعل');
}

void main() {
  testWidgets('خطأ «الرقم مسجل بالفعل»: النص والزرار متوسطين', (t) async {
    final fl = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    live.client = FakeApi();
    live.active = true;
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: RepaintBoundary(
                key: const Key('rb'),
                child: const VerifyPhoneScreen(phone: '01012345678', purpose: 'register')))));
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 80));
    }
    final msg = find.textContaining('مسجل بالفعل');
    final btn = find.text('حاول من جديد');
    expect(msg, findsOneWidget);
    final screenCx = 430 / 2;
    expect((t.getCenter(msg).dx - screenCx).abs(), lessThan(8));
    expect((t.getCenter(btn).dx - screenCx).abs(), lessThan(8));
    final out = Platform.environment['SHOT_OUT'];
    if (out != null) {
      await t.runAsync(() async {
        final b = t.renderObject(find.byKey(const Key('rb'))) as RenderRepaintBoundary;
        final im = await b.toImage();
        final d = await im.toByteData(format: ui.ImageByteFormat.png);
        File(out).writeAsBytesSync(d!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
