import 'dart:convert';

import './ui.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';
import 'i18n.dart';
import 'cart.dart';
import 'gps.dart';
import 'region_api.dart';
import 'app_cause_log.dart';
import 'push.dart';

/// Live connection to a Laqino test server (Ahmed). The URL comes from
/// --dart-define=API_BASE and can be changed inside the app (long-press the
/// logo on the login screen), so the APK does not need a rebuild when the
/// test server address changes.
class Live extends ChangeNotifier {
  api.LaqinoApi? _client;

  /// العميل الحالي. كل عميل بيتوصّل باستقبال 401 العام [_onSessionExpired] هنا
  /// في مكان واحد، فمافيش مسار (إعادة بناء للعميل في init أو في الاختبارات)
  /// بيسيبه من غير استقبال.
  api.LaqinoApi get client => _client ??= _wired(api.LaqinoApi());
  set client(api.LaqinoApi c) => _client = _wired(c);

  api.LaqinoApi _wired(api.LaqinoApi c) {
    c.onUnauthorized = _onSessionExpired;
    return c;
  }

  bool _unauthHandling = false;

  /// 401 على أي نداء محمي = الجلسة اتلغت. بنخرج محليًا (من غير نداء شبكة: logout
  /// نفسه هيرجع 401) ونبلّغ الواجهة ترجّع العميل لشاشة الدخول. قبل كده كان
  /// الاستقبال موجود في 3 مواضع بس، فأي 401 من شاشة تانية كان بيسيب المستخدم
  /// على التابات بلا جلسة.
  void _onSessionExpired(String? failedToken) {
    // 401 من طلب بتوكن قديم (جلسة سابقة أو وضع الضيف) ممنوع يطرد الجلسة
    // الحالية: المقارنة بالتوكن الحالي، مش بمجرد وصول 401.
    if (failedToken != client.token) return;
    _expireSession();
  }

  /// نقطة واحدة لانتهاء الجلسة: خروج محلي + إشارة واحدة للواجهة.
  /// النداء المتكرر آمن: أول نداء هو اللي بينفّذ، والباقي بيرجع فورًا — قبل
  /// كده كان الـ401 الواحد بيطلع إشارتين (الاستقبال العام + المسار القديم في
  /// refreshAccount) والتستات كانت بتقيس إشارة واحدة.
  Future<void> _expireSession() async {
    if (_unauthHandling || !active) return;
    _unauthHandling = true;
    try {
      await _dropSession();
    } finally {
      _unauthHandling = false;
    }
    bumpUnauthorized();
  }
  bool active = false; // true after a successful real login

  /// وضع الزائر (قرار المالك 8 ديسمبر 2026): التطبيق مفتوح من غير حساب.
  /// بيتصفح محتوى السيرفر الحقيقي لمنطقته (رئيسية/محلات/سوق/صحة)، وأي فعل
  /// تنفيذي (طلب/روشتة/إعلان/محادثة...) بيطلب تسجيل دخول.
  bool guest = false;

  /// التصفح متاح للمسجّل وللزائر. كل تحميل محتوى بيتشرط على ده، وأي فعل
  /// تنفيذي بيشترط [active] لوحده (مش [browsing]).
  bool get browsing => active || guest;

  /// فتح التطبيق والنت مقطوع: التوكن بيفضل والمستخدم جوه حسابه،
  /// والشاشة الرئيسية بتعرض «مفيش نت» بزرار إعادة محاولة.
  bool sessionOffline = false;
  // a6b — الدايرة (community circle): NOT adopted yet. Mirrors the
  // server-side `community_enabled` flag (default "0" — off). The home
  // sections grid shows a reserved الدايرة tile only while this is
  // true.
  // asm2 — test builds show the circle by default (TEST_BUILD=true);
  // a production build hides it with --dart-define=TEST_BUILD=false.
  static const bool _testBuild =
      bool.fromEnvironment('TEST_BUILD', defaultValue: true);
  bool communityEnabled = _testBuild;
  String? userName;
  String? userPhone;
  String? userRole;
  /// منطقة الحساب = نفس المصدر الوحيد للمنطقة: [activeRegion].
  /// قبل كده كان حقل تاني بيتزامن يدويًا مع activeRegion، وأي مكان ينسى
  /// التزامن بيفتح شاشة بمنطقة غير اللي العميل اختارها.
  int? get userRegionId => activeRegion?.id;
  // لوحاتك (وضع متصل): تظهر اللوحة فقط لو الحساب مؤهل لها فعلًا
  // (قرار الـ user: مرايا للنسخة الحقيقية — عميل عادي يشوف شاشات العميل بس).
  bool canCourier = false;
  // طلب مندوب لسه تحت المراجعة (من /api/courier/status بالتوكن).
  bool courierPending = false;
  /// حساب مندوب: معتمد من /courier/status أو دوره في /me = courier. أي واجهة/إشعار خاص بالمندوبين لازم يعدّي من هنا.
  bool get isCourierAccount => canCourier || userRole == 'courier';
  // طلب صيدلية لسه تحت المراجعة (من /my/applications).
  bool pharmacyPending = false;
  bool canPharmacy = false;
  // تعذّر تحميل /my/applications (شبكة أو 5xx): الحالة مش معروفة، مش «مش صيدلية».
  // الواجهة اللي بتعتمد على canPharmacy لازم تفرّق بين الحالتين وتعرض إعادة محاولة.
  bool pharmacyAppsLoadFailed = false;
  // فشل /me (شبكة أو 5xx): الدور نفسه مش معروف. طول ما هو كده ممنوع أي
  // مسار يفتح شاشة عميل أو يبعت نداء روشتات — بنعرض حالة «مش معروفة» وإعادة محاولة.
  bool accountLoadFailed = false;
  bool canShop = false;
  // محل لسه تحت المراجعة: نعرض كارت «طلبك تحت المراجعة» بدل ما تبان فاضية.
  bool shopPending = false;
  String baseUrl = api.kApiBase;
  static const _kUrl = 'api_base_override';
  static const _kTok = 'auth_token'; // جلسة محفوظة: تبقى بعد غلق التطبيق

  // a7 — region ------------------------------------------------------------
  /// «المنطقة الحالية» — القيمة الوحيدة اللي بتحكم كل حاجة تنفيذية: القوايم،
  /// الهيدر، الروشتة، استفسار الدوا، الدليفري، الصيدلية. مفيش منطقة حساب
  /// منفصلة بتحكم التنفيذ، ومفيش region_id للقوايم مختلف عن منطقة الهيدر.
  Region? activeRegion;

  /// توافق قديم: نفس القيمة بالظبط (كل الشاشات بتقرا منها).
  Region? get currentRegion => activeRegion;

  /// توافق قديم للاختبارات/الشاشات القديمة: بيكتب على نفس القيمة.
  /// لو المنطقة اتغيّرت فعلًا بنفضّي القوايم (نفس قاعدة saveRegion).
  set currentRegion(Region? r) {
    final changed = r?.id != activeRegion?.id;
    activeRegion = r;
    _syncRegionHeader();
    if (changed) _clearRegionLists();
  }

  /// الهيدر X-Region-Id لازم يتبع المنطقة النشطة في كل مسار بيغيّرها:
  /// الاختيار اليدوي، تحديد الـGPS، /me، وتسجيل الخروج. من غيره الزائر
  /// بياخد 403 REGION_REQUIRED على المحلات/السوق/الصيدليات/الأطباء/المعامل.
  void _syncRegionHeader() {
    api.LaqinoApi.regionId = activeRegion?.id;
  }

  /// عدد الإشعارات غير المقروءة (الجرس). 0 لو مش مسجّل أو حصل خطأ.
  final ValueNotifier<int> notifUnread = ValueNotifier<int>(0);
  Future<void> refreshNotifCount() async {
    if (!active || userPhone == null) {
      notifUnread.value = 0;
      return;
    }
    try {
      notifUnread.value = await client.notificationsUnread();
    } catch (_) {}
  }

  /// صورة محمية بالتوكن: [NetworkImage] بهيدر Authorization. الصور دي مش
  /// بتتحفظ على الدسك (نفس قاعدة net_image.dart): المسارات المحمية زي
  /// /api/provider/identity/images/<fid> بترجع 401 من غير التوكن، وnetImage
  /// بيعمل CachedNetworkImageProvider من غير هيدرات — فاللوجو/الغلاف ما كانوش
  /// بيظهروا في لوحة الصيدلية (عيب 8 ديسمبر 2026).
  ImageProvider authImage(String url) =>
      NetworkImage(url, headers: {'Authorization': 'Bearer ${client.token}'});

  /// Last GPS fix we saw (set by the region screen on first open).
  double? gpsLat;
  double? gpsLng;
  /// منطقة الـGPS الحالية (مش منطقة الحساب). بتتحل مرة واحدة في الجلسة.
  int? gpsRegionId;
  bool gpsRegionTried = false;
  /// مفيش منطقة نعرض بيها: الشاشات بتقول للعميل يختار منطقته.
  bool shopsNeedRegion = false;
  bool pharmaciesNeedRegion = false;
  /// السوق: region_id اختياري، ولو مفيش منطقة بيرجع كل الإعلانات مع needs_region.
  bool marketNeedsRegion = false;

  // a15 — «صيدليات قريبة منك» (connected mode): real approved
  // pharmacies from GET /api/medical/pharmacies, nearest first.
  List<Map> nearbyPharmacies = [];
  bool nearbyLoading = false;
  /// آخر تحميل للصيدليات القريبة فشل (شبكة/سيرفر): الشاشة تعرض خطأ وإعادة محاولة.
  bool nearbyFailed = false;
  /// خلصت أول محاولة تحميل (نجحت أو فشلت): قبلها الشاشة بتعرض تحميل مش «مفيش».
  bool nearbyLoaded = false;
  /// حالة تحميل المحلات (للتابات والاختصارات: تحميل واضح، وخطأ بإعادة محاولة).
  bool shopsLoading = false;
  bool shopsFailed = false;

  /// Loads the nearby pharmacies. Uses the stored GPS fix; when none
  /// exists it quietly tries the OS last-known position (no prompt).
  /// المنطقة اللي القوايم بتتفلتر بيها: GPS الأول، وبعده المنطقة اللي
  /// العميل اختارها بنفسه. منطقة الحساب لوحدها مش كفاية.
  int? get activeRegionId => activeRegion?.id;

  /// القوايم بتفلتر بالمنطقة الحالية بس — الـGPS بيقترح مش بيفلتر.
  int? get listRegionId => activeRegionId;

  /// بيحل منطقة الـGPS مرة واحدة (من غير ما يطلب صلاحية لو مش ممنوحة).
  DateTime? _gpsTriedAt;

  /// [force] = المستخدم فتح شاشة محتاجة المنطقة بنفسه (دليل/معامل/محلات):
  /// بنحاول من جديد فورًا بدل ما نستنى الـ30 ثانية. من غير كده أول محاولة
  /// فاشلة عند فتح التطبيق كانت بتخلي الشاشة تقول «محتاجين منطقتك» لحد ما
  /// يعدّي الوقت أو المستخدم يدخل تاب تاني ويرجع.
  Future<void> ensureGpsRegion({bool force = false}) async {
    if (!active) return;
    final now = DateTime.now();
    if (!force &&
        gpsRegionTried &&
        _gpsTriedAt != null &&
        now.difference(_gpsTriedAt!) < const Duration(seconds: 30)) {
      return;
    }
    gpsRegionTried = true;
    _gpsTriedAt = now;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        // لسه ممنوحة؟ نسيب المحاولة مفتوحة: أول ما العميل يسمح من الإعدادات
        // أو من البرومبت، القراءة الجاية بتحل المنطقة. الفاصل الزمني فوق
        // بيمنع النداء المتكرر على طول.
        gpsRegionTried = false;
        return;
      }
      // نفس سلسلة شاشة المنطقة: قراية سريعة → آخر موقع معروف (أقل من
      // 5 دقايق) → محاولة تانية medium/20s.
      final pos = await readPositionChain(firstAccuracy: LocationAccuracy.low);
      if (pos == null) return;
      gpsLat = pos.latitude;
      gpsLng = pos.longitude;
      final r = await resolveGps(pos.latitude, pos.longitude);
      // r.trusted: بيرفض نتيجة بعيدة عن نصف قطر منطقتها (إحداثيات مقلوبة).
      if (r.trusted) {
        gpsRegionId = r.region!.id;
        // نفس applyRegion في main (static/location.js): لو مفيش منطقة
        // محفوظة خالص، الـGPS بيكتبها على الحساب فورًا (POST /api/me/region)
        // والقوايم بتتفلتر بيها على طول — مش اقتراح للعرض بس. لو فيه منطقة
        // محفوظة (اختيار يدوي أو من /me)، الاختيار بيفضل للعميل والـGPS
        // بيقترح بس ومش بيغيّر حاجة لوحده.
        if (activeRegion == null && _savedRegionId == null) {
          final err = await saveRegion(r.region!);
          if (err == null) return; // اتحفظت واتفلترت بيها (saveRegion بيعيد التحميل)
        }
        _noteGpsRegion(r.region!);
        notifyListeners();
      }
    } catch (_) {}
  }

  /// منطقة الـGPS المستقرة (نفس المنطقة 3 دقايق على الأقل) ومختلفة عن
  /// الحالية — للعرض بس. ممنوع التحويل التلقائي: التحويل بيحصل لما العميل
  /// يضغط، وبيتحفظ.
  Region? regionSuggestion;
  /// مدة الاستقرار المطلوبة قبل ما نعرض الاقتراح (قابلة للتغيير في التستات).
  Duration gpsStableFor = const Duration(minutes: 3);

  @visibleForTesting
  void debugNoteGpsRegionForTest(Region r) => _noteGpsRegion(r);

  @visibleForTesting
  void debugSetSavedRegionId(int? id) => _savedRegionId = id;
  int? _gpsCandidateId;
  DateTime? _gpsCandidateSince;
  /// مقترحات اترفضت («ابقَ على Y») — ما تتكررش لنفس المنطقة في الجلسة.
  final Set<int> _dismissedSuggestions = {};
  /// المنطقة اللي كان فيها قبل آخر تحويل — زرار «رجّعني لـ».
  Region? regionRevertTo;

  void _noteGpsRegion(Region r) {
    final now = DateTime.now();
    if (_gpsCandidateId != r.id) {
      _gpsCandidateId = r.id;
      _gpsCandidateSince = now;
    }
    final since = _gpsCandidateSince;
    final stable = since != null && now.difference(since) >= gpsStableFor;
    final different = activeRegion?.id != r.id;
    final dismissed = _dismissedSuggestions.contains(r.id);
    regionSuggestion = (stable && different && !dismissed) ? r : null;
  }

  /// العميل قبل الاقتراح: بنحوّل المنطقة الحالية وبنحفظها.
  Future<void> applyRegionSuggestion() async {
    final r = regionSuggestion;
    if (r == null) return;
    final previous = activeRegion;
    regionSuggestion = null;
    await saveRegion(r);
    // بعد التحويل: زرار «رجّعني لـ<المنطقة السابقة>».
    if (previous != null && previous.id != r.id) {
      regionRevertTo = previous;
      notifyListeners();
    }
  }

  /// «رجّعني لـ<السابقة>»: رجوع بضغطة للمنطقة اللي كان فيها قبل التحويل.
  Future<void> revertRegion() async {
    final back = regionRevertTo;
    if (back == null) return;
    regionRevertTo = null;
    await saveRegion(back);
  }

  /// العميل رفض الاقتراح: الحالية زي ما هي، والعدّاد بيبدأ من جديد.
  void dismissRegionSuggestion() {
    final s = regionSuggestion;
    if (s != null) _dismissedSuggestions.add(s.id);
    regionSuggestion = null;
    _gpsCandidateId = null;
    _gpsCandidateSince = null;
    notifyListeners();
  }

  Future<void> loadNearbyPharmacies() async {
    if (!browsing) return;
    final gen = ++_nearbyGen;
    bool stale() => gen != _nearbyGen; // اتحمّلت بعده قايمة أحدث (منطقة أحدث)
    nearbyLoading = true;
    nearbyFailed = false;
    notifyListeners();
    try {
      // ensureGpsRegion بتحل الإحداثيات والمنطقة مع بعض (من غير برومبت).
      await ensureGpsRegion();
      if (stale()) return;
      final rid = listRegionId;
      if (rid == null) {
        // مفيش منطقة: قايمة فاضية وحالة واضحة، مش كل الصيدليات ومش سبينر.
        nearbyPharmacies = const [];
        pharmaciesLoadedFor = rid;
        pharmaciesNeedRegion = true;
        return;
      }
      final rows = (await client.nearbyPharmacies(
              lat: gpsLat, lng: gpsLng, regionId: rid))
          .whereType<Map>()
          .toList();
      if (stale()) return; // رد المنطقة القديمة وصل متأخر
      // السيرفر ممكن يقول needs_region مع with_meta=1 (المنطقة اتشالت من
      // النص أو مش مفعّلة): بنعرض حالة اختيار المنطقة بقايمة فاضية، مش نتايج
      // نصها صح — نفس سلوك المحلات.
      final needs = client.lastPharmaciesNeedsRegion;
      pharmaciesNeedRegion = needs;
      nearbyPharmacies = needs ? const [] : rows;
      pharmaciesLoadedFor = rid;
    } catch (_) {
      if (!stale()) nearbyFailed = true;
      rethrow;
    } finally {
      if (!stale()) {
        nearbyLoading = false;
        nearbyLoaded = true;
        notifyListeners();
      }
    }
  }


  /// True once a region is known (saved locally or resolved from /me).
  bool get hasRegion => currentRegion != null;

  /// Header text: full region path, or the previous static text
  /// while no region is saved yet.
  String get regionDisplay => currentRegion?.path ?? tr('اختر منطقتك');

  /// City/center name for the delivery map fallback (regionCenterFor
  /// in data.dart). The path is «governorate — city — district», so
  /// the level-1 segment is parts[1]; a district resolves to its
  /// parent city, a bare governorate to itself. Empty when nothing is
  /// saved: the map then centres on the country, never on an invented
  /// district.
  /// مفتاح مركز الخريطة: أقرب سلف على مستوى المدينة/المركز — بالاسم العربي
  /// لأنه مفتاح regionCenters، مش بنص المسار المعروض (اللي بيتغير مع اللغة).
  /// [regionCenterSlug] هو المفتاح الثابت اللي بيتقرا الأول في regionCenterFor.
  Map<String, dynamic>? get _regionCenterNode {
    final r = currentRegion;
    if (r == null) return null;
    final chain = <Map<String, dynamic>>[...r.ancestors, r.ancestorMap];
    if (chain.isEmpty) return null;
    return chain.length > 1 ? chain[1] : chain.first;
  }

  String get regionCenterName {
    final node = _regionCenterNode;
    if (node == null) return '';
    final ar = '${node['name_ar'] ?? ''}'.trim();
    if (ar.isNotEmpty) return ar;
    return '${node['name_en'] ?? ''}'.trim();
  }

  String? get regionCenterSlug {
    final node = _regionCenterNode;
    final slug = '${node?['slug'] ?? ''}'.trim();
    return slug.isEmpty ? null : slug;
  }

  /// إحداثيات المنطقة المختارة كما رجّعها السيرفر (الحي نفسه أولًا، وبعده
  /// أقرب سلف عنده إحداثيات). الخريطة بتفتح عليها بدل جدول أسماء ثابت في
  /// الكود — الجدول مش عارف أسماء الإنتاج فكان بيرجع لمركز مصر.
  double? get regionCenterLat => _regionCoord()?.$1;
  double? get regionCenterLng => _regionCoord()?.$2;

  (double, double)? _regionCoord() {
    final r = currentRegion;
    if (r == null) return null;
    if (r.lat != null && r.lng != null && (r.lat != 0 || r.lng != 0)) {
      return (r.lat!, r.lng!);
    }
    for (final a in r.ancestors.reversed) {
      final la = (a['lat'] as num?)?.toDouble();
      final ln = (a['lng'] as num?)?.toDouble();
      if (la != null && ln != null) return (la, ln);
    }
    return null;
  }

  static const _kRegionId = 'saved_region_id';
  static const _kRegionPath = 'saved_region_path';
  static const _kRegionAnc = 'saved_region_ancestors';
  static const _kRegionNameAr = 'saved_region_name_ar';
  static const _kRegionNameEn = 'saved_region_name_en';
  int? _savedRegionId;
  /// المنطقة المحفوظة من غير سيرفر (نفس الشكل اللي اتخزن: أسلاف + الاسم
  /// بالعربي والإنجليزي) — بترجّع الهيدر بالمسار الصح حتى بدون نت، وبتتبني
  /// باللغة الحالية وقت العرض.
  Region? _savedRegionFallback;

  /// قايمة المناطق من السيرفر للزائر وللمسجّل — نفس الـendpoint العلني
  /// (`GET /api/regions`). مفيش قايمة ديمو فاضية تخلّي الشاشة تقف.
  ///
  /// نداء المناطق في الإنتاج بيفشل أحيانًا على الشبكة (لوج 7 ديسمبر 2026:
  /// 12 محاولة فاشلة من 13 — urlopen error / Remote end closed). فبنجرّب
  /// [attempts] مرات بتراجع بسيط قبل ما نعلن الفشل. الفشل النهائي بيترمي
  /// (مش بيرجع قايمة فاضية) عشان الشاشة تعرض رسالة + إعادة محاولة، ومفيش
  /// شاشة تفضل على التحميل للأبد.
  Future<List<Region>> loadRegions({int? parentId, int attempts = 3}) async {
    Object? last;
    for (var i = 0; i < attempts; i++) {
      try {
        return await RegionApi(client).regions(parentId: parentId);
      } on api.ApiError catch (e) {
        // 401/404 مش مشكلة شبكة — التكرار مش هيفيد.
        if (e.status != 0) rethrow;
        last = e;
      } catch (e) {
        last = e;
      }
      if (i + 1 < attempts) {
        await Future<void>.delayed(Duration(milliseconds: 300 * (i + 1)));
      }
    }
    throw last!;
  }

  /// مسح المنطقة المختارة محليًا (زائر اختار قبل التسجيل والسيرفر رفض منطقته):
  /// بوابة المنطقة ترجع تظهر بدل قوايم فاضية.
  Future<void> clearRegion() async {
    activeRegion = null;
    _syncRegionHeader();
    _clearRegionLists();
    regionSuggestion = null;
    regionRevertTo = null;
    _savedRegionId = null;
    _savedRegionFallback = null;
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kRegionId);
      await p.remove(_kRegionPath);
      await p.remove(_kRegionAnc);
      await p.remove(_kRegionNameAr);
      await p.remove(_kRegionNameEn);
    } catch (_) {}
    notifyListeners();
  }

  /// a7b — real GPS resolve (POST /api/location/resolve, public).
  /// Returns the parsed ResolveResult; ApiError propagates to the
  /// caller (the region screen maps state → clear/ambiguous/
  /// unspecified and falls back to manual on failure).
  Future<ResolveResult> resolveGps(double lat, double lng) =>
      RegionApi(client).resolve(lat, lng);

  /// Returns null on success; on a 400 the server message verbatim
  /// (expected «المنطقة غير مفعّلة»); on a 401 signs out and returns
  /// the sentinel '__unauthorized__' so the caller routes to login.
  ///
  /// السيرفر بيسجّل المنطقة على الحساب بس (`POST /api/me/region` بيعدي من
  /// `self.need(u)` في server.py)، فالاختيار بيتحفظ على السيرفر للمسجّل
  /// فورًا، وللزائر محليًا — وأول ما يدخل أو يعمل حساب بيتبعت من
  /// [refreshAccount] مرة واحدة. ممنوع نبعت النداء من غير جلسة: بيرجع 401
  /// وبيطلّع الزائر من وضع الزائر على شاشة الدخول.
  Future<String?> saveRegion(Region r) async {
    if (active) {
      try {
        await RegionApi(client).saveRegion(r.id);
      } on api.ApiError catch (e) {
        if (e.status == 401) {
          await signOut();
          return '__unauthorized__';
        }
        return e.message;
      } catch (e) {
        return _err(e);
      }
    }
    activeRegion = r;
    _syncRegionHeader();
    _clearRegionLists(); // قوايم المنطقة القديمة ممنوع تفضل معروضة (مراجعة 8 ديسمبر)
    // الاختيار اليدوي دايمًا يكسب: بنصفّر مرشّح الـGPS عشان ما يقترحش
    // نفس المنطقة اللي العميل لسه مختارها، وبنشيل زرار الرجوع.
    regionSuggestion = null;
    regionRevertTo = null;
    _gpsCandidateId = null;
    _gpsCandidateSince = null;
    _savedRegionId = r.id;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_kRegionId, r.id);
      await p.setString(_kRegionPath, r.path);
      // الأسلاف + الاسمين بالعربي والإنجليزي: تبديل اللغة بيبني المسار من
      // جديد، فمفيش نص عربي محفوظ بيتعرض في واجهة إنجليزية.
      await p.setString(_kRegionAnc, jsonEncode(r.ancestors));
      await p.setString(_kRegionNameAr, r.nameAr ?? r.name);
      await p.setString(_kRegionNameEn, r.nameEn ?? '');
    } catch (_) {}
    notifyListeners();
    // الاختيار هو الفلتر على كل القوايم: أي قايمة اتحمّلت قبل الاختيار
    // (مثلًا المحلات وقت الدخول، والمنطقة لسه فاضية) بتتحمّل تاني فورًا.
    reloadRegionData();
    return null;
  }

  /// بيعيد تحميل القوايم المتفلترة بالمنطقة بعد أي تغيير فيها. الفشل صامت:
  /// كل شاشة بتعرض حالتها وبتعيد المحاولة من عندها.
  Future<void> reloadRegionData() async {
    if (!browsing) return;
    for (final job in <Future<void> Function()>[
      loadShops,
      loadNearbyPharmacies,
      loadMarket,
    ]) {
      try {
        await job();
      } catch (_) {}
    }
  }

  /// Resolve a region id to a Region and set it as current. Demo
  /// mode looks the id up in the demo tree; live mode walks the
  /// /regions tree so the full path (governorate — city — district)
  /// is built from the server's own names.
  Future<void> resolveRegion(int? id) async {
    if (id == null) return;
    try {
      Region? found;
      if (!browsing) {
        found = demoRegionById[id];
      } else {
        found = await _findRegion(id);
      }
      found ??= _savedRegionFallback;
      if (found != null) {
        if (found.id != activeRegion?.id) _clearRegionLists();
        activeRegion = found;
        _syncRegionHeader();
        notifyListeners();
      }
    } catch (_) {}
  }

  /// بيرجّع المنطقة بالـid من شجرة السيرفر (أو شجرة الديمو) من غير ما يغيّر
  /// المنطقة الحالية — بيستخدمه حوار OUT_OF_REGION قبل التحويل.
  Future<Region?> lookupRegion(int id) async {
    try {
      return active ? await _findRegion(id) : demoRegionById[id];
    } catch (_) {
      return null;
    }
  }

  Future<Region?> _findRegion(int id,
      {int? parentId, List<Map<String, dynamic>> ancestors = const []}) async {
    final list = await loadRegions(parentId: parentId);
    for (final r in list) {
      if (r.id == id) return r.copyWith(ancestors: ancestors);
      if (r.hasChildren) {
        final found = await _findRegion(id,
            parentId: r.id, ancestors: [...ancestors, r.ancestorMap]);
        if (found != null) return found;
      }
    }
    return null;
  }

  Future<void> init() async {
    String? savedTok;
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_kUrl);
      if (saved != null && saved.isNotEmpty) baseUrl = saved;
      _savedRegionId = p.getInt(_kRegionId);
      _savedRegionFallback = _regionFromPrefs(p);
      savedTok = p.getString(_kTok);
    } catch (_) {}
    client = api.LaqinoApi(base: baseUrl);
    AppCauseLog.attach(client);  // كل نداء فاشل بيتسجل في لوج الأسباب
    // استرجاع الجلسة: 401 = توكن غلط → خروج ومسح. أي فشل تاني (شبكة أو
    // سيرفر واقع) مش سبب نطلّع بيه العميل من حسابه — نسيب التوكن ونعرض
    // حالة «مفيش نت» بزرار إعادة محاولة.
    if (savedTok != null && savedTok.isNotEmpty) {
      client.token = savedTok;
      await _restoreSession(savedTok);
    }
    // a7 — region: restore a previously saved region (demo tree
    // until a live login resolves it from /me).
    if (_savedRegionId != null) await resolveRegion(_savedRegionId);
  }

  /// المنطقة المحفوظة من الـprefs كأسلاف + الاسم بالعربي والإنجليزي (مش نص
  /// مسار جاهز)، فالمسار بيتبني وقت العرض باللغة الحالية.
  Region? _regionFromPrefs(SharedPreferences p) {
    final id = p.getInt(_kRegionId);
    if (id == null) return null;
    final nameAr = p.getString(_kRegionNameAr) ?? '';
    final nameEn = p.getString(_kRegionNameEn) ?? '';
    final anc = <Map<String, dynamic>>[];
    final ancRaw = p.getString(_kRegionAnc);
    if (ancRaw != null && ancRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(ancRaw);
        if (decoded is List) {
          for (final e in decoded) {
            if (e is Map) anc.add(Map<String, dynamic>.from(e));
          }
        }
      } catch (_) {}
    }
    final legacy = p.getString(_kRegionPath) ?? '';
    return Region(id, nameAr,
        level: 0,
        nameAr: nameAr.isEmpty ? null : nameAr,
        nameEn: nameEn.isEmpty ? null : nameEn,
        ancestors: anc,
        pathOverride: anc.isEmpty && legacy.isNotEmpty ? legacy : null);
  }

  /// للاختبارات: نفس المنطقة اللي init بيسترجعها من الـprefs.
  Future<Region?> debugRegionFromPrefsForTest() async =>
      _regionFromPrefs(await SharedPreferences.getInstance());

  /// بيجرّب يرجّع الجلسة بالتوكن المحفوظ.
  /// 401 → التوكن غلط/منتهي: خروج ومسح (زي الأول بالظبط).
  /// أي فشل تاني → نفضل داخلين، sessionOffline = true.
  Future<void> _restoreSession(String tok) async {
    try {
      await client.me();
      await _loadAfterAuth();
      sessionOffline = false;
    } on api.ApiError catch (e) {
      if (e.status == 401) {
        await _dropSession();
        return;
      }
      // رد سيرفر مش 401 (500/502/503): مشكلة مؤقتة، مش توكن غلط
      client.token = tok;
      active = true;
      sessionOffline = true;
    } catch (_) {
      // شبكة مقطوعة أو timeout: نفس السلوك — نفضل جوه الحساب
      client.token = tok;
      active = true;
      sessionOffline = true;
    }
    notifyListeners();
  }

  /// مزامنة اللغة/الوضع الداكن مع الحساب (main: GET/POST /api/me/prefs):
  /// بتتقرا عند الدخول وبتتكتب عند أي تغيير، والحفظ المحلي زي ما هو.
  /// فشل السيرفر ما يوقفش الدخول ولا بيمنع التغيير.
  Future<void> syncPrefsFromAccount() async {
    if (!active) return;
    _wirePrefsSync();
    try {
      final p = await client.accountPrefs();
      await AppSettings.instance
          .applyRemote(lang: p['lang'] as String?, theme: p['theme'] as String?);
    } catch (_) {}
  }

  void _wirePrefsSync() {
    // الإسناد idempotent: بيمسك العميل الحالي، فالخروج بيلغيه والدخول بيرجّعه.
    AppSettings.instance.onSync = (lang, theme) async {
      // مفيش جلسة = مفيش رفع. لازم نرمي مش نرجع بسلام، وإلا i18n بيعتبره
      // نجاح ويشيل علم «محتاج رفع» والتغيير يتبلع.
      if (!active || client.token == null) throw StateError('no_session');
      await client.saveAccountPrefs(lang: lang, theme: theme);
    };
  }

  /// خروج حقيقي: التوكن يتشال من الذاكرة ومن الجهاز.
  Future<void> _dropSession() async {
    // الخروج بيمسح السلة: سلة حساب مش بتفضل على الجهاز بعد خروجه.
    CartModel.shared.setOwner(null);
    accountId = null;
    client.token = null;
    active = false;
    guest = false;
    sessionOffline = false;
    // من غير حساب مفيش مزامنة: التغيير بيفضل محلي.
    AppSettings.instance.onSync = null;
    try {
      (await SharedPreferences.getInstance()).remove(_kTok);
    } catch (_) {}
    notifyListeners();
  }

  /// زرار «إعادة المحاولة» في حالة «مفيش نت».
  Future<void> retrySession() async {
    final tok = client.token;
    if (tok == null || tok.isEmpty) return;
    sessionOffline = false;
    notifyListeners();
    await _restoreSession(tok);
  }

  Future<void> setBase(String url) async {
    var u = url.trim();
    if (u.isEmpty) return;
    if (!u.startsWith('http')) u = 'https://$u';
    baseUrl = u.replaceFirst(RegExp(r'/+$'), '');
    client = api.LaqinoApi(base: baseUrl);
    AppCauseLog.attach(client);  // كل نداء فاشل بيتسجل في لوج الأسباب
    active = false;
    try {
      (await SharedPreferences.getInstance()).setString(_kUrl, baseUrl);
    } catch (_) {}
    notifyListeners();
  }

  String _err(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

  /// Returns null on success, else an Arabic message to show.
  Future<String?> login(String phone, String password) async {
    try {
      await client.login(phone.trim(), password);
    } catch (e) {
      // فشل الدخول نفسه (رقم/كلمة سر غلط أو شبكة مقطوعة): ده اللي يتعرض.
      return _err(e);
    }
    try {
      final t = client.token;
      if (t != null) {
        (await SharedPreferences.getInstance()).setString(_kTok, t);
      }
    } catch (_) {}
    // من هنا الدخول نجح والتوكن اتحفظ. تحميل قوايم ما بعد الدخول مش شرط للدخول:
    // قبل كده فشل /shops واحد كان بيرجّع «تعذّر الاتصال» والمستخدم برّه الحساب
    // وهو داخل فعلًا والتوكن على الجهاز. كل شاشة بتعرض حالتها وبتعيد المحاولة.
    await _loadAfterAuth();
    notifyListeners();
    return null;
  }

  /// ما بعد تسجيل الدخول/استرجاع الجلسة: بيانات الحساب + القوايم الحية.
  /// كل خطوة هنا «أحسن محاولة»: فشل أي قايمة ممنوع يفشّل الدخول.
  Future<void> _loadAfterAuth() async {
    active = true;
    guest = false; // الدخول بينهى وضع الزائر
    await refreshAccount();
    // مزامنة التفضيلات مش شرط للدخول: بتجري في الخلفية بعد ما الحساب يتحمل،
    // فالدخول مش بيستنى نداء شبكة زيادة.
    syncPrefsFromAccount();
    try {
      await loadShops();
    } catch (_) {}
    try {
      await loadMarket();
    } catch (_) {}
    try {
      await loadPharmacy();
    } catch (_) {}
    try {
      await loadProfile();
    } catch (_) {}
    notifyListeners();
  }

  /// دخول وضع الزائر: نفس المحتوى العلني اللي بعد الدخول (محلات/سوق/صيدليات
  /// قريبة) من غير توكن. كل تحميل فاشل صامت — كل شاشة بتعرض حالتها وبتعيد
  /// المحاولة من عندها. الأفعال التنفيذية بتتقفل بـ[requireLogin] في الواجهة.
  Future<void> enterGuest() async {
    active = false;
    guest = true;
    // ضيف بعد حساب: سلة الحساب ما تفضلش مكشوفة للضيف.
    CartModel.shared.setOwner('guest');
    notifyListeners();
    try {
      await loadShops();
    } catch (_) {}
    try {
      await loadMarket();
    } catch (_) {}
    try {
      await loadNearbyPharmacies();
    } catch (_) {}
    notifyListeners();
  }

  /// تحديث بيانات الحساب والصلاحيات (مندوب/صيدلية/محل) من السيرفر.
  /// بتتنادى عند الدخول، وكل ما تفتح «حسابي» — عشان موافقة الأدمن
  /// على طلب مندوب/صيدلية/محل تظهر فورًا من غير تسجيل خروج ودخول.
  Future<void> refreshAccount() async {
    if (!active) return;
    try {
      Map me;
      try {
        me = await client.me();
        accountLoadFailed = false;
      } catch (_) {
        // الدور مش معروف: بنوقف هنا بدل ما نكمل بصلاحيات وهمية — بس تسجيل
        // البوش لازم يحصل زي المسار العادي، وإلا فشل /me بيسيب الجلسة من غير بوش.
        accountLoadFailed = true;
        Push.register(client);
        notifyListeners();
        return;
      }
      // السلة بتتعلق بالحساب: لو الجهاز كان عليه سلة حساب تاني بتتمسح
      // (بند عمرو المانع: حساب B يلاقي سلة A ويبعتها باسمه).
      final _meId = me['id'];
      if (_meId is num) {
        accountId = _meId.toInt();
        CartModel.shared.setOwner('u$accountId');
      }
      userName = me['name'] as String?;
      userPhone = me['phone'] as String?;
      userRole = me['role'] as String?;
      final meRegion = me['region_id'] as int?;
      // a7 — region: /me returns only region_id, no name — resolve
      // it to a Region so the header can show the name. This closes
      // the a5 honest limit (id without a name).
      if (meRegion != null) {
        await resolveRegion(meRegion);
      } else if (currentRegion != null) {
        // الزائر بيختار منطقته محليًا قبل ما يسجّل والسيرفر مايعرفهاش؛
        // أول دخول بنبعتها مرة واحدة. لو رفضها بنمسح الاختيار المحلي.
        try {
          await RegionApi(client).saveRegion(currentRegion!.id);
        } on api.ApiError catch (e) {
          // 401 زي live.saveRegion بالظبط: الجلسة مش صالحة. بنخرج وبنسيب
          // إشارة للواجهة، مش خروج صامت والعميل قاعد على التابات من غير جلسة.
          if (e.status == 401) {
            // الإشارة للواجهة بتيجي من _onSessionExpired (استقبال 401 العام) —
            // إشارة واحدة بس. هنا بس بنسجّل خروج كامل (إلغاء تسجيل البوش).
            await signOut();
            return;
          }
          // 400/404 = السيرفر رافض المنطقة نهائيًا: بنمسحها محليًا فمافيش
          // إعادة محاولة كل فتح. أي خطأ تاني (شبكة/5xx) مش رفض، فبنسيبه
          // للمرة الجاية بدل ما نمسح اختيار العميل.
          if (e.status == 400 || e.status == 404) await clearRegion();
        } catch (_) {}
      }
      // الدايرة في الوضع المتصل: تظهر بس لو السيرفر مفعّلها فعلًا
      try {
        communityEnabled = await client.communityEnabledOnServer();
      } catch (_) {
        communityEnabled = false;
      }
      // شاشات المندوب بتتفتح على «مندوب معتمد» من /courier/status (بالتوكن)،
      // مش على الدور. /push/state بيقرا endpoint الجهاز من البودي وبيرجّع
      // courier:false لأي طلب من غيره، فمايصحّش نبني عليه صلاحية.
      // ملاحظة: مابنصفّرش الصلاحية قبل النداء. فشل الشبكة أو خطأ 5xx مش
      // إجابة من السيرفر، فبنسيب آخر حالة معروفة زي ما هي؛ الرفض الحقيقي
      // (4xx أو حالة غير approved) هو اللي بيقفل اللوحة.
      try {
        final cs = await client.courierStatus();
        canCourier = cs['status'] == 'approved';
        courierPending = cs['status'] == 'pending';
      } on api.ApiError catch (e) {
        if (e.status >= 400 && e.status < 500) {
          canCourier = false;
          courierPending = false;
        }
      } catch (_) {
        // فشل الشبكة: آخر حالة معروفة تفضل زي ما هي.
      }
      // الصيدلية: /my/applications بيرجّع صف providers نفسه وحالته، فالدور
      // مش شرط — صيدلية معتمدة ممكن يكون دور حسابها مش medical_provider.
      try {
        final apps = await client.myApplications();
        canPharmacy = (apps['pharmacy'] as Map?)?['status'] == 'approved';
        pharmacyPending = (apps['pharmacy'] as Map?)?['status'] == 'pending';
        pharmacyAppsLoadFailed = false;
      } on api.ApiError catch (e) {
        if (e.status >= 400 && e.status < 500) {
          canPharmacy = false;
          pharmacyPending = false;
          pharmacyAppsLoadFailed = false;
        } else {
          // 5xx = السيرفر وقع في النداء نفسه، مش إجابة «مش صيدلية».
          pharmacyAppsLoadFailed = true;
        }
      } catch (_) {
        // فشل شبكة: الحالة مش معروفة — مش معناها إن الحساب مش صيدلية.
        pharmacyAppsLoadFailed = true;
      }
      try {
        final shops = await client.ownerShops();
        canShop = shops.any((s) => s is Map && s['status'] == 'approved');
        shopPending = shops.any((s) => s is Map && s['status'] == 'pending');
      } on api.ApiError catch (e) {
        if (e.status >= 400 && e.status < 500) {
          canShop = false;
          shopPending = false;
        }
      } catch (_) {}
    } catch (_) {}
    Push.register(client); // لا ننتظره: فشله ما يعطّلش الدخول — ويحاول تاني لو فشل قبل كده
    notifyListeners();
  }

  // ---- WhatsApp verification + password reset (same endpoints as the web)
  Future<Map?> verifyStart(String phone, String purpose, void Function(String) onErr) async {
    try {
      final r = await client.verifyStart(phone.trim(), purpose);
      if (!RegExp(r'^https://wa\.me/').hasMatch('${r['wa_link']}')) {
        onErr('تعذّر تجهيز رابط واتساب');
        return null;
      }
      return r;
    } catch (e) {
      onErr(_err(e));
      return null;
    }
  }

  /// null = request failed (keep polling), else verified or not.
  Future<bool?> verifyStatus(String phone, String purpose) async {
    try {
      return await client.verifyStatus(phone.trim(), purpose);
    } catch (_) {
      return null;
    }
  }

  /// Returns null on success, else an Arabic message.
  Future<String?> resetPassword(String phone, String newPassword, {String? code}) async {
    try {
      if (code == null) {
        await client.resetPasswordWa(phone.trim(), newPassword);
      } else {
        await client.resetPasswordCode(phone.trim(), code.trim(), newPassword);
      }
      return null;
    } catch (e) {
      return _err(e);
    }
  }

  Future<String?> register(String phone, String name, String password) async {
    try {
      try {
        await client.register(phone.trim(), name.trim(), password);
      } on api.ApiError catch (e) {
        // same as the web: if the number is already registered (retry after verify), just log in
        if (!RegExp('الرقم مسجّل بالفعل|الرقم مسجل بالفعل').hasMatch(e.message)) rethrow;
      }
      return await login(phone, password);
    } catch (e) {
      return _err(e);
    }
  }

  static const _palette = [
    (Color(0xFFFF6B00), Color(0xFFC2410C)),
    (Color(0xFF7C3AED), Color(0xFF4C1D95)),
    (Color(0xFF0EA5E9), Color(0xFF0369A1)),
    (Color(0xFFEC4899), Color(0xFF9D174D)),
    (Color(0xFF00B15E), Color(0xFF065F46)),
  ];

  /// أنواع المحلات من GET /shop-types بترتيب main (id, slug, name_ar).
  List<Map> shopTypeList = [];

  /// رقم آخر تحميل لكل قايمة: التحميل الجديد بيبطل اللي قبله، فأي رد قديم
  /// (منطقة قديمة) يرجع بعد التحويل مايكتبش فوق قوايم المنطقة الجديدة.
  /// ده كان بيخلي القوايم تفضل «منطقة ورا» بعد تغيير المنطقة (عيب 7 ديسمبر 2026).
  int _shopsGen = 0;
  int _nearbyGen = 0;
  int _marketGen = 0;

  /// المنطقة اللي القوايم الحالية اتحمّلت بيها. أي قايمة مش تابعة لمنطقة الطلب
  /// الحالية ممنوع تتعرض على الشاشة (مراجعة 8 ديسمبر 2026): قبل كده بعد تأكيد
  /// منطقة جديدة كان العميل يفضل شايف شيبس المنطقة القديمة — وتحتها اسم المنطقة
  /// القديمة — لحد ما رد المنطقة الجديدة يوصل، ولو الرد فشل تفضل على الشاشة
  /// من غير أي رسالة خطأ.
  int? shopsLoadedFor;
  int? pharmaciesLoadedFor;
  int? marketLoadedFor;

  /// القوايم المعروضة فعلاً: فاضية لو مش تابعة لمنطقة الطلب الحالية.
  List<Restaurant> get shopsForRegion =>
      shopsLoadedFor == listRegionId ? restaurants : const <Restaurant>[];
  List<Map> get pharmaciesForRegion =>
      pharmaciesLoadedFor == listRegionId ? nearbyPharmacies : const <Map>[];
  List<MarketAd> get marketForRegion =>
      marketLoadedFor == listRegionId ? marketAds : const <MarketAd>[];

  /// تفضية قوايم المنطقة القديمة لحظة تغيير المنطقة: أي شاشة بتقرا القوايم
  /// مباشرة تعرض تحميل/فاضي بدل بيانات منطقة تانية.
  ///
  /// بتتنادى في أي لحظة بيتغيّر فيها [listRegionId]، مش في اختيار المستخدم بس:
  /// 1) saveRegion (اختيار العميل من شاشة المنطقة)،
  /// 2) حل الـGPS لمنطقة جديدة (ensureGpsRegion بينادي saveRegion نفسه)،
  /// 3) resolveRegion بعد الدخول/استرجاع المنطقة المحفوظة،
  /// 4) clearRegion وتسجيل الخروج.
  /// يعني لو شفت القوايم اختفت، ده مش عيب «قوايم راحت»: القوايم اللي كانت
  /// معروضة كانت لمنطقة تانية، وعرضها تحت منطقة جديدة هو العيب نفسه.
  void _clearRegionLists() {
    restaurants = <Restaurant>[];
    nearbyPharmacies = const <Map>[];
    marketAds = <MarketAd>[];
    featuredAds = <MarketAd>[];
  }

  Future<void> loadShops({bool forceRegion = false}) async {
    final gen = ++_shopsGen;
    shopsLoading = true;
    shopsFailed = false;
    notifyListeners();
    try {
      await _loadShopsImpl(forceRegion, gen);
    } catch (_) {
      if (gen == _shopsGen) shopsFailed = true;
      rethrow;
    } finally {
      if (gen == _shopsGen) {
        shopsLoading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _loadShopsImpl([bool forceRegion = false, int? gen]) async {
    bool stale() => gen != null && gen != _shopsGen; // اتحمّلت بعده قايمة أحدث
    await ensureGpsRegion(force: forceRegion);
    if (stale()) return;
    var rid = listRegionId;
    if (rid == null) {
      // مفيش منطقة نفلتر بيها: منعرضش كل المحلات.
      restaurants = [];
      shopsLoadedFor = rid;
      shopsNeedRegion = true;
      notifyListeners();
      return;
    }
    shopsNeedRegion = false;
    final shops = await client.shops(regionId: rid);
    if (stale()) return; // رد المنطقة القديمة وصل متأخر: ممنوع يكتب فوق الجديد
    // السيرفر بيرجع needs_region=true (items فاضية) لما المنطقة اللي بعتناها
    // مش بتغطي حاجة: محاولة واحدة بـforce، وبعدها حالة «محتاجين منطقتك».
    if (client.lastShopsNeedsRegion) {
      // مفيش ريتري بـGPS هنا: ensureGpsRegion بتكتب منطقة الـGPS على الحساب بس
      // لما مفيش منطقة محفوظة (زي main)، وغير كده بتبني اقتراح للعرض بس؛
      // فإعادة القراية مش هتغيّر listRegionId في الحالتين.
      // فإعادة القراية كانت كود ميت. بنعرض حالة «محتاجين منطقتك» على طول.
      restaurants = [];
      shopsLoadedFor = rid;
      shopsNeedRegion = true;
      notifyListeners();
      return;
    }
    // slug هو المفتاح الثابت للنوع (الإدارة ممكن تغيّر الاسم).
    final slugById = <int, String>{};
    try {
      final ts = await client.shopTypes();
      shopTypeList = [for (final t in ts) if (t is Map && t['id'] is num) t];
      for (final t in shopTypeList) {
        slugById[(t['id'] as num).toInt()] = '${t['slug'] ?? ''}';
      }
    } catch (_) {}
    if (stale()) return;
    var i = 0;
    for (final s in shops) {
      if (s.id > 0) {
        shopNamesById[s.id] = {'name_ar': s.nameAr, 'name_en': s.nameEn};
      }
    }
    restaurants = [
      for (final s in shops)
        () {
          final c = _palette[i++ % _palette.length];
          return Restaurant(s.name, s.typeName, s.regionName, s.address,
              s.itemCount, Icons.restaurant_outlined, c.$1, c.$2,
              id: s.id,
              nameAr: s.nameAr,
              nameEn: s.nameEn,
              typeId: s.typeId,
              typeSlug: slugById[s.typeId] ?? '',
              open: s.isOpen,
              outOfRegion: s.outOfRegion,
              outOfRegionName: s.outOfRegionName,
              coverImage: s.coverFileId == null
                  ? null
                  : client.shopImageUrl(s.id, s.coverFileId!));
        }()
    ];
    shopsLoadedFor = rid;
    notifyListeners();
  }

  /// معرّف الحساب الحالي (من /me). null = ضيف أو جلسة لسه ما اتأكدتش.
  int? accountId;

  /// أسماء المحلات بلغتين بالـid: سلة التطبيق بتخزّن اسم المحل نص واحد،
  /// فبنعرضه وقت الرسم من هنا عشان ما يتجمّدش بلغة لحظة الإضافة.
  final Map<int, Map<String, String?>> shopNamesById = {};
  Map<String, String?> shopName(int id) => shopNamesById[id] ?? const {};

  static const _adColors = [
    (Color(0xFF0C1A30), Color(0xFF1D3A6E)),
    (Color(0xFFEC4899), Color(0xFF9D174D)),
    (Color(0xFF7C3AED), Color(0xFF4C1D95)),
    (Color(0xFF0EA5E9), Color(0xFF0369A1)),
    (Color(0xFFB45309), Color(0xFF78350F)),
  ];

  /// Souq listings (approved only) + the server's souq categories as chips.
  Future<void> loadMarket() async {
    final gen = ++_marketGen;
    bool stale() => gen != _marketGen;
    final cats = await client.categories();
    final souq = cats.where((c) => c.section == 'souq' && c.parentId != null).toList();
    final names = {for (final c in souq) c.id: c.name};
    final ls = await client.listings(regionId: listRegionId);
    marketNeedsRegion = client.lastListingsNeedsRegion;
    // Featured listings (المرحلة 30) for the مميز strip on top of the
    // market — same endpoint with featured=1, like the web market.
    List<api.Listing> feat = const [];
    try {
      feat = await client.listings(featured: true, regionId: listRegionId);
    } catch (_) {}
    var i = 0;
    marketChips = ['الكل', for (final c in souq) c.name];
    MarketAd toAd(api.Listing l) {
      final c = _adColors[i++ % _adColors.length];
      // Server fields only: title, category, price, seller,
      // description, images. No area/region name comes back, so
      // `area` stays empty and the UI shows the seller instead.
      return MarketAd(l.title, names[l.categoryId] ?? 'أخرى', (l.price ?? 0).round(),
          '', Icons.sell_outlined, c.$1, c.$2,
          seller: l.seller,
          listingId: l.id,
          desc: l.description.isEmpty ? null : l.description,
          featured: l.featured,
          outOfRegion: l.outOfRegion,
          regionName: l.regionName,
          // كل صور الإعلان بالترتيب اللي راجع من السيرفر (listing_images
          // مرتبة بالموضع)، والأولى هي الرئيسية — القايمة بتاخد `photo`
          // (أول صورة) وصفحة الإعلان بتعرض `photos` كلها في المعرض.
          photo: l.imageIds.isEmpty
              ? null
              : client.listingImageUrl(l.id, l.imageIds.first),
          photos: [
            for (final f in l.imageIds) client.listingImageUrl(l.id, f)
          ]);
    }
    if (stale()) return; // رد منطقة قديمة: ممنوع يكتب فوق إعلانات المنطقة الجديدة
    marketAds = [for (final l in ls) toAd(l)];
    featuredAds = [for (final l in feat) toAd(l)];
    marketLoadedFor = listRegionId;
    notifyListeners();
  }

  /// Featured market listings (admin-highlighted), live mode only.
  List<MarketAd> featuredAds = [];

  /// The customer's own prescriptions with admin-approved pharmacy offers.
  List<api.Prescription> prescriptions = [];

  Future<void> loadPharmacy() async {
    prescriptions = await client.prescriptions();
    notifyListeners();
  }

  /// Real order count for the profile stats row.
  int? orderCount;

  Future<void> loadProfile() async {
    // العدد = طلبات التوصيل + طلبات السلة (نفس اللي شاشة «طلباتي» بتعرضه)،
    // وإلا عميل طلبه الوحيد من السلة يشوف «0 طلب».
    try {
      var n = (await client.deliveryOrders()).length;
      try {
        n += (await client.cartOrders()).length;
      } catch (_) {
        // السلة مقفولة على السيرفر: طلبات main زي ما هي.
      }
      orderCount = n;
    } catch (_) {
      orderCount = null;
    }
    notifyListeners();
  }

  /// Server logout + back to demo mode.
  Future<void> signOut() async {
    try {
      await Push.unregister(client);
    } catch (_) {}
    try {
      await client.logout();
    } catch (_) {}
    // نفس مسار _dropSession: توكن + سلة + مزامنة التفضيلات. قبل كده كان
    // الخروج العادي بيسيب سلة الحساب على القرص وفي الذاكرة.
    await _dropSession();
    userName = null;
    userPhone = null;
    userRole = null;
    // activeRegion بتتصفّر تحت في نفس دالة الخروج.
    canCourier = false;
    courierPending = false;
    canPharmacy = false;
    pharmacyPending = false;
    pharmacyAppsLoadFailed = false;
    canShop = false;
    accountLoadFailed = false;
    shopPending = false;
    communityEnabled = _testBuild;
    // a7 — region: clear the saved region too.
    activeRegion = null;
    _syncRegionHeader();
    _clearRegionLists();
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kRegionId);
      await p.remove(_kRegionPath);
      await p.remove(_kRegionAnc);
      await p.remove(_kRegionNameAr);
      await p.remove(_kRegionNameEn);
      _savedRegionFallback = null;
      await p.remove(_kTok);
    } catch (_) {}
    orderCount = null;
    prescriptions = [];
    notifyListeners();
  }

  /// أقسام المنيو + الأصناف من نفس رد السيرفر، مع فلترة اختيارية بالقسم
  /// وبكلمة بحث (السيرفر هو اللي بيفلتر، زي js/shops.js).
  /// السيرفر بيفلتر العربي بس (q=Margherita بيرجّع صفر)، فبنبعتله q لما
  /// تكون الكلمة عربي، والإنجليزي بيتفلتر عندنا من name_en/name_ar.
  static bool isArabicQuery(String q) =>
      RegExp(r'[\u0600-\u06FF]').hasMatch(q);

  Future<({List<api.MenuCategory> categories, List<MenuItem> items})> menuWithCats(
      int shopId, {int? categoryId, String q = ''}) async {
    final serverQ = isArabicQuery(q) ? q : '';
    final page = await client.menuPage(shopId, categoryId: categoryId, q: serverQ);
    return (
      categories: page.categories,
      items: [
        for (final m in page.items)
          // الاسم اللي بيتخزن في MenuItem.name لازم يكون ثابت مهما كانت لغة
          // الواجهة، لأنه مفتاح السلة (shopId|name). بنخزّن العربي الخام دايمًا،
          // والعرض بياخد displayName اللي بيختار اللغة وقت الرسم.
          MenuItem((m.nameAr ?? '').trim().isEmpty ? m.name : m.nameAr!, m.description, m.price.round(),
              Icons.restaurant_outlined, const Color(0xFFFF6B00),
              const Color(0xFFC2410C),
              id: m.id,
              groups: m.groups,
              categoryId: m.categoryId,
              nameEn: m.nameEn,
              nameAr: m.nameAr,
              images: [for (final f in m.imageIds) client.shopImageUrl(shopId, f)])
      ],
    );
  }

  Future<List<MenuItem>> menu(int shopId) async {
    final items = await client.menu(shopId);
    return [
      for (final m in items)
        // نفس القاعدة هنا: الاسم الثابت للسلة + الاسمين للعرض.
        MenuItem((m.nameAr ?? '').trim().isEmpty ? m.name : m.nameAr!, m.description, m.price.round(),
            Icons.restaurant_outlined, const Color(0xFFFF6B00),
            const Color(0xFFC2410C),
            id: m.id,
            groups: m.groups,
            nameEn: m.nameEn,
            nameAr: m.nameAr,
            images: [for (final f in m.imageIds) client.shopImageUrl(shopId, f)])
    ];
  }
}

final live = Live();

/// نبضة تحديث الطلبات: أي بوش بيخص طلب بيزوّد الرقم ده، وكل شاشة بتعرض طلبات
/// بتسمعه وتعمل refresh فورًا بدل ما تستنى التايمر (10 ثواني/5 ثواني).
final ValueNotifier<int> ordersTick = ValueNotifier<int>(0);
void bumpOrders() => ordersTick.value++;
/// زرار «تحديث البيانات» في لوحة المندوب: يخلّي قايمة السلة تتحمّل تاني فورًا.
final ValueNotifier<int> cartPanelRefresh = ValueNotifier<int>(0);

/// إشارة «الجلسة بقت غير صالحة» من كود مش شاشة (زي دفع منطقة الزائر بعد أول
/// دخول): RootShell سامعها وبيرجّع العميل لشاشة الدخول.
final ValueNotifier<int> unauthorizedTick = ValueNotifier<int>(0);
void bumpUnauthorized() => unauthorizedTick.value++;
