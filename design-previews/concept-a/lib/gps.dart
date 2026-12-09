import 'package:geolocator/geolocator.dart';

/// سلسلة قراية موقع واحدة للتطبيق كله.
///
/// السبب: قراية واحدة بدقة high ومهلة 8 ثواني بتفشل جوه البيت أو في الدور
/// الأرضي (وضع الزائر كان بيرجع «مافيش بيانات» بسببها)، وأي استثناء كان
/// بينزّل العميل على الاختيار اليدوي على طول.
///
/// الترتيب:
///   1) قراية سريعة زي ما كانت (high/8s للشاشات اللي محتاجة دقة).
///   2) آخر موقع معروف لو عمره أقل من 5 دقايق (Geolocator.getLastKnownPosition).
///   3) محاولة تانية بدقة medium ومهلة 20 ثانية.
///   4) ولا واحدة نجحت → null، والمتصل هو اللي بيقرر (اختيار يدوي/رسالة).
///
/// أي قراية بتنجح بترجع فورًا، فالمتصل بيبعت نفس الإحداثيات لنفس النداء.
Future<Position?> readPositionChain({
  LocationAccuracy firstAccuracy = LocationAccuracy.high,
  Duration firstLimit = const Duration(seconds: 8),
}) async {
  try {
    return await Geolocator.getCurrentPosition(
        locationSettings:
            LocationSettings(accuracy: firstAccuracy, timeLimit: firstLimit));
  } catch (_) {
    // مهلة أو خطأ نظام: بنكمل للسلسلة بدل ما ننزل للمانوال.
  }
  try {
    final last = await Geolocator.getLastKnownPosition();
    if (last != null &&
        DateTime.now().difference(last.timestamp) <
            const Duration(minutes: 5)) {
      return last;
    }
  } catch (_) {
    // مفيش آخر موقع معروف أو المنصة مش بتدعمه (الويب).
  }
  try {
    return await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.medium,
      timeLimit: Duration(seconds: 20),
    ));
  } catch (_) {
    return null;
  }
}
