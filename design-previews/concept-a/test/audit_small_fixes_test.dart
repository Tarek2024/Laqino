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

  @override
  Future<Map> me() async => {'id': 5, 'name': 'تست', 'role': 'customer'};

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async =>
      throw const SocketLikeError();

  @override
  Future<List> shopTypes() async => const [];
}

class SocketLikeError implements Exception {
  const SocketLikeError();
}

void main() {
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
    live.client = _LoginApi();
    final err = await live.login('01000000000', 'pass');
    expect(err, isNull, reason: 'الدخول نجح والتوكن اتخفظ');
    expect(live.active, isTrue);
  });
}
