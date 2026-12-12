// 401 متأخر من جلسة قديمة ممنوع يطرد الجلسة الحالية:
// سيناريو حقيقي — المستخدم كان في وضع الضيف (أو جلسة سابقة) وفيه طلب لسه في
// الطريق بتوكن قديم، دخل بحسابه، وبعد الدخول وصل رد 401 للطلب القديم. قبل
// الحماية كان ده بيعمل _dropSession: خروج فوري + تصفير السلة.
//   flutter test test/session_expiry_stale_token_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';

class _TokApi extends api.LaqinoApi {
  _TokApi() : super(base: 'http://127.0.0.1:9');

  @override
  Future<Map> login(String phone, String password) async {
    token = 'new-token';
    return {'id': 5, 'name': 'تست', 'role': 'customer', 'region_id': 7};
  }

  @override
  Future<Map> me() async =>
      {'id': 5, 'name': 'تست', 'role': 'customer', 'region_id': 7};

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async =>
      const [];

  @override
  Future<List> shopTypes() async => const [];
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 120));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CartModel.shared.clear();
    live.active = false;
    live.activeRegion = const Region(7, 'الجيزة', level: 1);
    live.gpsRegionTried = true; // مفيش plugin لـGeolocator في التست
  });

  Future<_TokApi> loginAs() async {
    final f = _TokApi();
    live.client = f;
    expect(await live.login('01000000000', 'pass'), isNull);
    expect(live.active, isTrue);
    expect(live.client.token, 'new-token');
    return f;
  }

  test('401 بتوكن قديم بعد دخول جديد: المستخدم فاضل داخل وسلته ما تتمسحش',
      () async {
    final f = await loginAs();
    CartModel.shared.setOwner('u5');
    CartModel.shared.add(
        const MenuItem('صنف', '', 10, Icons.fastfood_outlined,
            Colors.orange, Colors.red,
            id: 1),
        shop: 'محل',
        shopId: 3);
    final before = CartModel.shared.count;
    expect(before, greaterThan(0), reason: 'السلة فيها سطر قبل الـ401');

    // الطلب القديم (توكن الضيف/الجلسة السابقة) رجع 401 بعد الدخول الجديد.
    f.onUnauthorized!('old-token');
    await _settle();

    expect(live.active, isTrue, reason: 'الـ401 من جلسة قديمة ما يعملش خروج');
    expect(live.client.token, 'new-token', reason: 'التوكن الحالي ما اتلمسش');
    expect(CartModel.shared.count, before, reason: 'السلة ما تتمسحش');
  });

  test('401 بالتوكن الحالي = جلسة منتهية فعلًا: خروج وتصفير السلة', () async {
    final f = await loginAs();
    CartModel.shared.setOwner('u5');
    CartModel.shared.add(
        const MenuItem('صنف', '', 10, Icons.fastfood_outlined,
            Colors.orange, Colors.red,
            id: 1),
        shop: 'محل',
        shopId: 3);
    expect(CartModel.shared.count, greaterThan(0));

    f.onUnauthorized!('new-token');
    await _settle();

    expect(live.active, isFalse, reason: 'الجلسة الحالية انتهت فعلًا');
    expect(live.client.token, isNull, reason: 'التوكن اتشال');
    expect(CartModel.shared.count, 0, reason: 'سلة الحساب بتتمسح مع الخروج');
  });
}
