// بوابة الدخول على «إضافة منتج صيدلية للسلة» (وضع الزائر).
//
// الزائر بياخد رسالة الدخول الزرقاء (guest_login_prompt) والسلة مابتتغيرش،
// والمسجّل بيضيف عادي. نفس سياسة المطاعم (restaurants.dart:_addItem).
//   flutter test test/pharmacy_guest_cart_gate_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';

const int _pid = 246;

const Map<String, dynamic> _page = {
  'id': _pid,
  'name_ar': 'صيدلية النور',
  'name_en': '',
  'address': 'شارع الجيزة',
  'region_name': 'الجيزة',
  'is_open': true,
  'items': [
    {'id': 9001, 'title': 'بانادول ٥٠٠', 'price': 55, 'images': <int>[]},
  ],
  'total': 1,
};

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async =>
      _page;
}

Widget _wrap(Widget child) => MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: child),
    );

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    CartModel.shared.clear();
    live.client = FakePharmacyApi();
    live.currentRegion = const Region(3, 'الجيزة', level: 3);
  });

  testWidgets('زائر: الإضافة بتفتح بوابة الدخول والسلة مابتتغيرش', (t) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    live.active = false;
    await t.pumpWidget(_wrap(
        const LivePharmacyPage(pharmacyId: _pid, name: 'صيدلية النور')));
    await t.pump(const Duration(milliseconds: 200));

    final add = find.byKey(const Key('ph_qty_add_9001'));
    expect(add, findsOneWidget, reason: 'زرار الإضافة لازم يبان للمنتج');

    await t.ensureVisible(add);
    await t.pump();
    await t.tap(add);
    await t.pump();

    expect(find.byKey(const Key('guest_login_prompt')), findsOneWidget,
        reason: 'الزائر لازم ياخد رسالة «لازم تسجيل دخول»');
    expect(CartModel.shared.pharmacyLinesFor(_pid), isEmpty,
        reason: 'السلة مابتتغيرش للزائر');

    await t.pumpWidget(const SizedBox());
  });

  testWidgets('مسجّل دخول: الإضافة بتشتغل عادي', (t) async {
    t.view.physicalSize = const Size(430, 932);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    live.active = true;
    await t.pumpWidget(_wrap(
        const LivePharmacyPage(pharmacyId: _pid, name: 'صيدلية النور')));
    await t.pump(const Duration(milliseconds: 200));

    final add = find.byKey(const Key('ph_qty_add_9001'));
    await t.ensureVisible(add);
    await t.pump();
    await t.tap(add);
    await t.pump();

    final lines = CartModel.shared.pharmacyLinesFor(_pid);
    expect(lines.length, 1, reason: 'المسجّل بيضيف للسلة');
    expect(lines.first.qty, 1);
    expect(find.byKey(const Key('guest_login_prompt')), findsNothing);

    // التقليل (مسح) مش فعل تنفيذي: بيمشي من غير بوابة.
    await t.tap(find.byKey(const Key('ph_qty_rm_9001')));
    await t.pump();
    expect(CartModel.shared.pharmacyLinesFor(_pid), isEmpty);

    await t.pumpWidget(const SizedBox());
  });
}
