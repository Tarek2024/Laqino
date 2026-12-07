import 'package:flutter_test/flutter_test.dart';
import 'package:admin/models.dart';

// م89: التحويل الإداري = نقل. الرد بيقول للأدمن حصل إيه فعلًا: added / already / moved_from.
void main() {
  test('رد التحويل الكامل بيتقرأ زي ما السيرفر بيبعته', () {
    final r = RxTransfer.fromJson(const {
      'ok': true,
      'added': 1,
      'already': 0,
      'moved_from': [7, 9],
      'offers_opened': 1,
      'closed_offers': 1,
    });
    expect(r.added, 1);
    expect(r.already, 0);
    expect(r.movedFrom, [7, 9]);
    expect(r.offersOpened, 1);
  });

  test('رد قديم/ناقص ميكسرش الشاشة', () {
    final r = RxTransfer.fromJson(const {'ok': true});
    expect(r.added, 0);
    expect(r.already, 0);
    expect(r.movedFrom, isEmpty);
  });

  test('تحويل متكرر: already=1 وadded=0', () {
    final r = RxTransfer.fromJson(const {'ok': true, 'added': 0, 'already': 1, 'moved_from': <int>[]});
    expect(r.added, 0);
    expect(r.already, 1);
    expect(r.movedFrom, isEmpty);
  });
}
