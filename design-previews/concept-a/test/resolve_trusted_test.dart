// قاعدة الثقة في نتيجة /location/resolve لوحدها (بدون واجهة).
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/region_api.dart';

void main() {
  test('ResolveResult.trusted: المسافة لازم تكون متسقة مع مستوى المنطقة', () {
    const markaz = Region(3, 'مركز الرياض', level: 2, levelName: 'markaz');
    const zone = Region(11, 'الدقي', level: 4, levelName: 'zone');
    // 28.85 كم جوه نصف قطر المركز (40): مستخدم حقيقي ممكن يبقى بعيد كده
    expect(
        const ResolveResult(state: 'clear', distanceKm: 28.85, region: markaz)
            .trusted,
        isTrue);
    // جوه النطاق الطبيعي
    expect(
        const ResolveResult(state: 'clear', distanceKm: 0.4, region: markaz)
            .trusted,
        isTrue);
    expect(
        const ResolveResult(state: 'clear', distanceKm: 7.3, region: markaz)
            .trusted,
        isTrue);
    // أوسع من نصف قطر المركز نفسه
    expect(
        const ResolveResult(state: 'clear', distanceKm: 41.2, region: markaz)
            .trusted,
        isFalse);
    // zone نصف قطرها 10 كم
    expect(
        const ResolveResult(state: 'clear', distanceKm: 15, region: zone)
            .trusted,
        isFalse);
    expect(
        const ResolveResult(state: 'clear', distanceKm: 3, region: zone).trusted,
        isTrue);
    // مفيش منطقة = مفيش اقتراح
    expect(
        const ResolveResult(state: 'clear', distanceKm: 0.4).trusted, isFalse);
    // state مش clear مش اقتراح أصلًا
    expect(
        const ResolveResult(state: 'unspecified', distanceKm: 0.4, region: markaz)
            .trusted,
        isFalse);
  });

}
