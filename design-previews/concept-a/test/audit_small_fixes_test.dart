// إصلاحات صغيرة مؤكدة بالكود (11 ديسمبر 2026):
//  - سقف الكمية 50 في مسارات الإضافة و+/- في السلة (السيرفر بيرفض 51).
//  - قراءة الأرقام العربية-الهندية في خانات السعر/الأجرة.
//  - أسماء حالات الطلب الناقصة.
//  - فشل قايمة المحلات بعد الدخول ما يفشّلش الدخول.
//   flutter test test/audit_small_fixes_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/ui.dart';

class _LoginApi extends api.LaqinoApi {
  _LoginApi() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> login(String phone, String password) async {
    token = 'tok';
    return {'id': 5, 'name': 'تست', 'role': 'customer'};
  }

  // region_id لازم: من غيره refreshAccount بيروح لمسار حفظ المنطقة،
  // والسيرفر بيرفضه (400) فيتصفّر activeRegion و loadShops ما بتوصلش
  // لنداء shops خالص.
  @override
  Future<Map> me() async =>
      {'id': 5, 'name': 'تست', 'role': 'customer', 'region_id': 7};

  /// عدّاد: التست لازم يتأكد إن النداء ده حصل فعلًا. لو المنطقة مش متحددة،
  /// _loadShopsImpl بترجع قبل ما تنادي shops، والتست بيبقى فاضي (بيمرّ على
  /// الكود القديم والجديد زي ما هو).
  int shopsCalls = 0;

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async {
    shopsCalls++;
    throw const SocketLikeError();
  }

  @override
  Future<List> shopTypes() async => const [];
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('سقف الكمية 50: setQtyLine و setPharmacyQty و + ما يعدّوش السقف', () {
    final c = CartModel();
    c.add(const MenuItem('صنف', 'وصف', 10, Icons.fastfood,
        Color(0xFFFF6B00), Color(0xFFC2410C)));
    final line = c.lines.first;
    c.setQtyLine(line, 51);
    expect(c.lines.first.qty, kMaxLineQty);
    c.setPharmacyQty(
        providerId: 3,
        providerName: 'صيدلية',
        offerId: 9,
        name: 'دوا',
        price: 20,
        qty: 500);
    expect(c.pharmacyLinesFor(3).single.qty, kMaxLineQty);
  });

  test('parseNumInput بيقرا الأرقام العربية والفاصلة العشرية', () {
    expect(parseNumInput('٠١٢'), 12);
    expect(parseNumInput('۴۰'), 40);
    expect(parseNumInput('40٫5'), 40.5);
    expect(parseNumInput('1,500'), 1500);
    expect(parseNumInput('40,5'), 40.5);
    expect(parseNumInput('1.500.000'), isNull);
    expect(parseNumInput(''), isNull);
  });

  test('orderStatusLabel بيغطي كل حالات السيرفر', () {
    for (final s in [
      'searching',
      'assigned',
      'collecting',
      'heading_pickup',
      'picked_up',
      'heading_customer',
      'arrived',
      'awaiting_confirmation',
      'disputed',
      'completed',
      'cancelled',
    ]) {
      expect(orderStatusLabel(s), isNot(s),
          reason: 'الحالة $s لازم يبقى لها اسم عربي مش كود خام');
    }
  });

  test('فشل تحميل المحلات بعد الدخول ما يرجّعش خطأ دخول', () async {
    // منطقة محددة: من غيرها _loadShopsImpl بترجع قبل نداء shops، فالفشل اللي
    // التست بيتكلم عنه ما بيحصلش أصلاً (كان بيعدّي على الكود القديم كمان).
    live.activeRegion = const Region(7, 'الجيزة', level: 1);
    // GPS اتجرّب خلاص: ensureGpsRegion بترجع فورًا بدل ما تنادي Geolocator
    // (مفيش plugin في التست)، فالاختبار بيوصل لنداء shops فعلًا.
    live.gpsRegionTried = true;
    final fake = _LoginApi();
    live.client = fake;
    final err = await live.login('01000000000', 'pass');
    expect(fake.shopsCalls, 1, reason: 'قايمة المحلات اتحاولت فعلًا وفشلت');
    expect(err, isNull, reason: 'الدخول نجح والتوكن اتخفظ');
    expect(live.active, isTrue);
  });
}
