// عيب df00313: live.dart كان بيبدأ loadNearbyPharmacies بـ
//   if (!active) return;
// يعني الزائر مابيبعتش طلب صيدليات للسيرفر أصلًا، والفراغ اللي بيشوفه في
// الرئيسية مش إجابة السيرفر. الإصلاح (dce5d3c): البوابة بقت !browsing.
//
// التست ده بيقيس السلوك من بره الدالة: مستخدم مش مسجّل + منطقة 13 مفعّلة
// → لازم يطلع طلب صيدليات واحد بالمنطقة 13، والنتيجة توصل للشاشة.
// على df00313 نفس التست بيرجع صفر طلبات (يفشل).
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';

/// عميل بيعدّ الطلبات بدل ما يروح للسيرفر (أوفلاين).
class _CountingApi extends api.LaqinoApi {
  _CountingApi() : super(base: 'http://127.0.0.1:9');
  final List<int?> pharmacyRegionIds = <int?>[];

  @override
  Future<List> nearbyPharmacies(
      {double? lat, double? lng, int? regionId}) async {
    pharmacyRegionIds.add(regionId);
    lastPharmaciesNeedsRegion = false;
    return [
      {'id': 7, 'name': 'صيدلية النور', 'region_id': 13},
    ];
  }
}

void main() {
  test('زائر بمنطقة 13 بيبعت طلب صيدليات واحد وبيوصله المحتوى', () async {
    live.active = false;
    live.guest = true; // وضع الزائر: بيسمح بالتصفح من غير توكن
    live.gpsRegionTried = true; // مفيش GPS في التست
    live.gpsRegionId = null;
    final counter = _CountingApi();
    live.client = counter;
    live.currentRegion = const Region(13, 'الدقي',
        level: 2, pathOverride: 'الجيزة — الدقي');
    live.nearbyPharmacies = const [];

    await live.loadNearbyPharmacies();

    expect(counter.pharmacyRegionIds, [13],
        reason: 'الزائر لازم يبعت طلب صيدليات بالسيرفر بالمنطقة 13');
    expect(live.nearbyPharmacies.length, 1,
        reason: 'نتيجة السيرفر لازم توصل للشاشة، مش تفضل فاضية');
    expect(live.pharmaciesNeedRegion, isFalse);
  });

  test('زائر من غير منطقة: مفيش طلب، وحالة «اختار منطقتك» صريحة', () async {
    live.active = false;
    live.guest = true;
    live.gpsRegionTried = true;
    live.gpsRegionId = null;
    final counter = _CountingApi();
    live.client = counter;
    live.currentRegion = null;
    live.nearbyPharmacies = const [];

    await live.loadNearbyPharmacies();

    expect(counter.pharmacyRegionIds, isEmpty);
    expect(live.nearbyPharmacies, isEmpty);
    expect(live.pharmaciesNeedRegion, isTrue);
  });
}
