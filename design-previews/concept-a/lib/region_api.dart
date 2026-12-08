import 'package:laqino_api/laqino_api.dart' as api;
import 'data.dart';

/// a7b — region endpoints: the ONE swap point for regions.
/// CONFIRMED server contracts (Ahmed, 2026-12-03 — these replace
/// the a7 assumptions):
///
/// 1) GET /api/regions (public), parameter parent_id (NOT parent).
///    No parameter returns the ROOTS. Response is a DIRECT LIST of
///    {id, parent_id, level, slug, name_ar, is_active, lat, lng};
///    level is one of country / governorate / markaz / village /
///    zone; sorted by sort then name_ar; only active regions by
///    default. (An object with an 'items' list is still tolerated
///    defensively.)
/// 2) POST /api/location/resolve (public), body {lat, lng}:
///    {"region": {id, name_ar, level, path:[...]} | null,
///     "distance_km": number | null,
///     "state": "clear"|"ambiguous"|"unspecified"}.
///    Ambiguous means region == null — the server returns NO
///    candidates; the user must choose manually. A point inside a
///    village/zone of Markaz Al-Riyadh returns the MARKAZ itself as
///    region, with the village name inside the returned path.
/// 3) POST /api/me/region {region_id} → {"ok":true}; a 400 means the
///    region is not activated («المنطقة غير مفعّلة») and its message
///    is shown verbatim. GET /api/me includes region_id.
///
/// PATH PREFIX (confirmed from laqino_api.dart): client.raw goes
/// through LaqinoApi._call, which builds '$base/api$path' — i.e.
/// raw() ALREADY prepends /api. So the paths below must NOT include
/// /api; the actual HTTP requests are /api/regions,
/// /api/location/resolve and /api/me/region exactly.
///
/// Error contract: api.ApiError propagates with its status +
/// message; Live.saveRegion turns a 400 into the verbatim message
/// and a 401 into a re-login (sentinel '__unauthorized__').
class RegionApi {
  final api.LaqinoApi client;
  const RegionApi(this.client);

  Future<List<Region>> regions({int? parentId}) async {
    final path =
        parentId == null ? '/regions' : '/regions?parent_id=$parentId';
    final r = await client.raw('GET', path);
    final List list;
    if (r is Map) {
      list = (r['items'] as List?) ?? const [];
    } else if (r is List) {
      list = r;
    } else {
      list = const [];
    }
    return [for (final j in list) Region.fromJson(j as Map)];
  }

  Future<void> saveRegion(int regionId) async {
    await client.raw('POST', '/me/region', {'region_id': regionId});
  }

  Future<ResolveResult> resolve(double lat, double lng) async {
    final r = await client.raw(
        'POST', '/location/resolve', {'lat': lat, 'lng': lng});
    final m = r is Map ? r : <String, dynamic>{};
    final regionJson = m['region'];
    return ResolveResult(
      region: regionJson is Map ? Region.fromJson(regionJson) : null,
      distanceKm: (m['distance_km'] as num?)?.toDouble(),
      state: (m['state'] as String?)?.toLowerCase() ?? 'unspecified',
    );
  }
}

/// Result of POST /api/location/resolve (confirmed contract).
class ResolveResult {
  /// The resolved region, or null when state is ambiguous or
  /// unspecified. Ambiguous NEVER carries candidates — the user
  /// must choose manually.
  final Region? region;

  /// Distance in km from the point to the region (parsed; the UI
  /// shows no distance).
  final double? distanceKm;

  /// 'clear' | 'ambiguous' | 'unspecified'.
  final String state;
  const ResolveResult({this.region, this.distanceKm, required this.state});

  /// أوسع نصف قطر في السيرفر (RESOLVE_RADIUS_KM في server.py:238:
  /// markaz = 40 كم، zone = 10 كم).
  static const double maxMarkazKm = 40;
  static const double maxZoneKm = 10;

  /// مركز بعيد 25 كم أو أكتر عن النقطة = علامة إحداثيات مقلوبة (الحالة
  /// الحقيقية: 28.85 كم لـ«مركز بيلا»). السيرفر بيقبل لحد 40 كم، فالمسافة
  /// لوحدها مش كفاية ترفض؛ العتبة دي هي اللي بتمسك الحالة.
  static const double suspectMarkazKm = 25;

  /// حماية العميل من نتيجة غير متسقة: السيرفر بيحلّ أقرب منطقة حتى لو
  /// النقطة بعيدة. بإحداثيات مقلوبة (30.928087, 31.31481) بيرجع «مركز بيلا»
  /// على 28.85 كم من غير أي تحذير — منطقة غلط بتتخزن على الحساب.
  /// أي مسافة أكبر من نصف قطر المستوى، أو منطقة بعيدة عن أوسع نصف قطر،
  /// بتعتبر فشل: مش بتتعرض ومش بتتخزن.
  bool get trusted {
    if (state != 'clear' || region == null) return false;
    final d = distanceKm;
    if (d == null) return true; // الرد مفيهوش مسافة: مفيش تناقض نتحقق منه
    if (d > maxMarkazKm) return false;
    if (region!.levelName == 'zone' && d > maxZoneKm) return false;
    if (region!.levelName == 'markaz' && d > suspectMarkazKm) return false;
    return true;
  }
}
