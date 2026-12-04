import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'live.dart';
import 'theme.dart';

/// SINGLE BINDING POINT — all screen data comes from this file
/// (DemoOrder + the demo lists below). Widgets read these named fields,
/// never hardcoded values.
///
/// laqino_api binding (Ahmed, branch design/ui-ux-phase):
/// - Always use the `api.` prefix — local names collide with the package
///   (MenuItem, CartLine and Shop exist here too).
/// - Base URL via --dart-define=API_BASE; Ahmed runs `flutter pub get`
///   after applying the patch.
/// - The typedefs below bind this file to Ahmed's classes by name.
///   Activation = replace the demo factories/lists here with api objects;
///   the screens already read these named fields only.
/// - Mapping (server fields, per Ahmed's contract):
///   Restaurant (name/type/region/address/itemCount/open/coverImage)
///     -> ApiShop; MenuItem (name/description/price/images) -> ApiMenuItem;
///   CartLine (name/desc/price/qty/shop/photo) -> ApiCartLine;
///   CartModel + DemoOrder (orderId/pickupCode/captainSuggestedFee/
///   replyDeadlineMinutes) -> ApiCart / ApiCartOrder (order),
///   ApiCartShop (per-shop group), ApiCartStop (per-shop delivery stop);
///   OrderStatus.apiValue is already exactly
///   new/accepted/ready/picked/rejected.
/// - The Cart/CartShop/CartOrder/CartStop grouping must be confirmed
///   against the package source — the demo per-shop groups carry that data.
typedef ApiClient = api.LaqinoApi;
typedef ApiError = api.ApiError;
typedef ApiShop = api.Shop;
typedef ApiMenuItem = api.MenuItem;
typedef ApiCart = api.Cart;
typedef ApiCartShop = api.CartShop;
typedef ApiCartLine = api.CartLine;
typedef ApiCartOrder = api.CartOrder;
typedef ApiCartStop = api.CartStop;

class MenuItem {
  final String name;
  final String description;
  final int price;
  final List<String> images;
  final IconData icon;
  final Color from;
  final Color to;
  final int id; // server item id (0 = demo)
  final List<api.OptGroup> groups; // خيارات الصنف من السيرفر (فاضية = بدون خيارات)
  const MenuItem(this.name, this.description, this.price, this.icon,
      this.from, this.to, {this.images = const [], this.id = 0, this.groups = const []});
}

/// Server fields only (laqino_api contract): name, type, region, address,
/// open/closed, itemCount, coverImage. No rating, no reviews, no delivery
/// time, no per-shop fee — the server does not return those.
class Restaurant {
  final String name;
  final String type;
  final String region;
  final String address;
  final int itemCount;
  final bool open;
  final String? coverImage;
  // Presentation fallbacks (not server fields): gradient + icon shown
  // when there is no cover image.
  final IconData icon;
  final Color from;
  final Color to;
  final int id; // server shop id (0 = demo)
  final int typeId; // server shop type id (0 = demo)
  final String typeSlug; // stable key from /shop-types ('restaurants', ...)
  const Restaurant(this.name, this.type, this.region, this.address,
      this.itemCount, this.icon, this.from, this.to,
      {this.open = true, this.coverImage, this.id = 0, this.typeId = 0, this.typeSlug = ''});
}

/// a15 — how the buyer reaches the seller for one listing.
/// «شات» hides the seller's number entirely.
enum ContactMethod {
  chat('شات'),
  phone('رقم'),
  both('الاتنين');

  const ContactMethod(this.label);
  final String label;
}

class MarketAd {
  final String title;
  final String cat;
  final int price;
  final String area;
  final IconData icon;
  final Color from;
  final Color to;
  final String? badge;
  // a15c — multiple photos. `photos` holds every picked photo; the
  // first one is the main image (market list + listing detail).
  // `photo` stays as a compatibility getter — first of `photos`,
  // else the legacy single photo — so existing readers (market,
  // chat image) and existing demo/live ads keep working unchanged.
  // (Both are getters — the constructor stays const; a list literal
  // of a parameter is not a valid const-constructor initializer.)
  final String? _photo;
  final List<String>? _photos;
  List<String> get photos =>
      _photos ?? (_photo == null ? const <String>[] : <String>[_photo]);
  String? get photo => photos.isNotEmpty ? photos.first : _photo;
  // Live listings only (server fields): seller name + description.
  // Preview ads leave these null and use `area` instead.
  final String? seller;
  final String? desc;
  // a12: seller's phone number. a15: display-only — NEVER launched
  // (no external-app link, no dialer). WhatsApp is cancelled. Null for
  // demo ads — and for live listings until the contact route returns it.
  final String? phone;
  // a12: live listing id (GET /api/listings/<id>/contact, POST /api/listings/<id>/chat).
  final int? listingId;
  // a15: how the buyer reaches the seller for THIS listing.
  // chat → the number is hidden everywhere; phone/both → the number
  // is shown as text in the listing detail (ProductPage).
  final ContactMethod contactMethod;
  // a15: anonymous listing — the seller shows as «مستخدم مجهول».
  final bool anonymous;
  // a15: false when the listing is gone — its thread stays readable
  // but sending is disabled.
  final bool available;
  // Featured listing (المرحلة 30): the admin highlighted it — the
  // market shows it with a gold frame/badge like the web version.
  final bool featured;
  const MarketAd(this.title, this.cat, this.price, this.area, this.icon,
      this.from, this.to,
      {this.badge,
      String? photo,
      List<String>? photos,
      this.seller,
      this.desc,
      this.phone,
      this.listingId,
      this.contactMethod = ContactMethod.both,
      this.anonymous = false,
      this.available = true,
      this.featured = false})
      : _photo = photo,
        _photos = photos;
}

/// Server fields only (laqino_api contract): name, type, region, address,
/// open/closed, itemCount, coverImage. No rating, no distance — the server
/// does not return those.
class Shop {
  final String name;
  final String type;
  final String region;
  final String address;
  final int itemCount;
  final bool open;
  final String? coverImage;
  // Presentation fallbacks (not server fields): gradient + icon shown
  // when there is no cover image.
  final IconData icon;
  final Color from;
  final Color to;
  const Shop(this.name, this.type, this.region, this.address, this.itemCount,
      this.icon, this.from, this.to,
      {this.open = true, this.coverImage});
}

class PharmacyOffer {
  final String name;
  final String area;
  final double rating;
  final int price;
  final String time;
  final String distance;
  final bool open;
  const PharmacyOffer(this.name, this.area, this.rating, this.price, this.time,
      {this.distance = '', this.open = true});
}

class Doctor {
  final String name;
  final String spec;
  final String clinic;
  final double rating;
  final int fee;
  final bool available;
  final String? avatar;
  const Doctor(this.name, this.spec, this.clinic, this.rating, this.fee,
      {this.available = true, this.avatar});
}

/// a6 — Pharmacy product catalog (demo until the server exposes
/// products). SWAP POINT: replace `pharmacyProducts` with the
/// approved-pharmacies products endpoint; screens read these named
/// fields only (name / section / price / pharmacy). No rating,
/// no distance — the server does not return those.
/// `storeCategory` is the storefront taxonomy (see
/// `pharmacyStoreCategories`); `section` is the catalog chip taxonomy.
class PharmacyProduct {
  final String name;
  final String section;
  final String storeCategory;
  final int price;
  final String pharmacy;
  final IconData icon;
  final Color from;
  final Color to;
  const PharmacyProduct(this.name, this.section, this.price, this.pharmacy,
      this.icon, this.from, this.to,
      {required this.storeCategory});
}

const pharmacyProductSections = [
  'الكل',
  'مسكنات',
  'فيتامينات',
  'عناية بالبشرة',
  'أطفال',
];

/// a6 — Approved pharmacies (demo until the server exposes them).
/// SWAP POINT: replace `approvedPharmacies` with the pharmacies
/// endpoint; screens read name / region / open only. No rating,
/// no distance — the server does not return those.
class Pharmacy {
  final String name;
  final String region;
  final bool open;
  const Pharmacy(this.name, this.region, {this.open = true});
}

const approvedPharmacies = [
  Pharmacy('صيدلية النور', 'مدينة نصر'),
  Pharmacy('صيدلية الشفاء', 'الدقي'),
  Pharmacy('صيدلية الحياة', 'المعادي'),
  Pharmacy('صيدلية السلام', 'مصر الجديدة', open: false),
];

/// a6 — Storefront category taxonomy (fixed, Egyptian, no Gulf
/// category). Each category is (name, icon).
const pharmacyStoreCategories = [
  ('فيتامينات ومكملات', Icons.medication_liquid_outlined),
  ('العناية بالبشرة', Icons.spa_outlined),
  ('الاسعافات الأولية', Icons.medical_services_outlined),
  ('الأدوية', Icons.medication_outlined),
  ('العناية بالطفل والأم', Icons.child_care_outlined),
  ('مستحضرات التجميل', Icons.face_outlined),
  ('المعدات والرعاية المنزلية', Icons.home_outlined),
  ('اللياقة والنظام الغذائي', Icons.fitness_center_outlined),
  ('تنظيم الأسرة', Icons.family_restroom_outlined),
  ('العناية بالمرأة', Icons.woman_outlined),
  ('نظر', Icons.visibility_outlined),
  ('العناية الشخصية', Icons.person_outlined),
];

const pharmacyProducts = [
  PharmacyProduct('بانادول إكسترا 24 قرص', 'مسكنات', 45, 'صيدلية النور',
      Icons.medication_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      storeCategory: 'الأدوية'),
  PharmacyProduct('بروفين 400 مجم 20 قرص', 'مسكنات', 38, 'صيدلية الشفاء',
      Icons.medication_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      storeCategory: 'الأدوية'),
  PharmacyProduct('كتافلام 50 مجم 20 قرص', 'مسكنات', 52, 'صيدلية الحياة',
      Icons.medication_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      storeCategory: 'الأدوية'),
  PharmacyProduct('فيتامين سي 1000 مجم 10 أقراص فوارة', 'فيتامينات', 65,
      'صيدلية النور', Icons.medication_liquid_outlined, Color(0xFF00B15E),
      Color(0xFF065F46),
      storeCategory: 'فيتامينات ومكملات'),
  PharmacyProduct('فيتامين د 5000 وحدة 30 كبسولة', 'فيتامينات', 120,
      'صيدلية الشفاء', Icons.medication_liquid_outlined, Color(0xFF00B15E),
      Color(0xFF065F46),
      storeCategory: 'فيتامينات ومكملات'),
  PharmacyProduct('كريم مرطب للبشرة 100 مل', 'عناية بالبشرة', 95,
      'صيدلية الحياة', Icons.spa_outlined, Color(0xFFEC4899),
      Color(0xFF9D174D),
      storeCategory: 'العناية بالبشرة'),
  PharmacyProduct('واقي شمس SPF 50+ 50 مل', 'عناية بالبشرة', 180,
      'صيدلية النور', Icons.spa_outlined, Color(0xFFEC4899),
      Color(0xFF9D174D),
      storeCategory: 'العناية بالبشرة'),
  PharmacyProduct('شراب خافض حرارة للأطفال 120 مل', 'أطفال', 42,
      'صيدلية الشفاء', Icons.child_care_outlined, Color(0xFF7C3AED),
      Color(0xFF4C1D95),
      storeCategory: 'العناية بالطفل والأم'),
];

/// a6 — Drug availability search (demo until the server exposes
/// stock). SWAP POINT: replace `drugAvailability` with the
/// availability endpoint; the results page reads these named fields
/// only (drug / pharmacy / region / price). No rating, no distance.
class DrugStock {
  final String pharmacy;
  final String region;
  final int price;
  const DrugStock(this.pharmacy, this.region, this.price);
}

class DrugAvailability {
  final String drug;
  final List<DrugStock> stocks;
  const DrugAvailability(this.drug, this.stocks);
}

const drugAvailability = [
  DrugAvailability('بانادول', [
    DrugStock('صيدلية النور', 'مدينة نصر', 45),
    DrugStock('صيدلية الشفاء', 'الدقي', 48),
    DrugStock('صيدلية الحياة', 'المعادي', 45),
  ]),
  DrugAvailability('أوجمنتين', [
    DrugStock('صيدلية النور', 'مدينة نصر', 120),
    DrugStock('صيدلية الحياة', 'المعادي', 125),
  ]),
  DrugAvailability('كونجستال', [
    DrugStock('صيدلية الشفاء', 'الدقي', 28),
    DrugStock('صيدلية النور', 'مدينة نصر', 30),
  ]),
  DrugAvailability('فيتامين سي', [
    DrugStock('صيدلية النور', 'مدينة نصر', 65),
    DrugStock('صيدلية الشفاء', 'الدقي', 68),
    DrugStock('صيدلية الحياة', 'المعادي', 65),
  ]),
  DrugAvailability('ريفوا', [
    DrugStock('صيدلية الحياة', 'المعادي', 18),
  ]),
  DrugAvailability('فلاجيل', [
    DrugStock('صيدلية الشفاء', 'الدقي', 35),
    DrugStock('صيدلية النور', 'مدينة نصر', 35),
  ]),
];

/// Substring search over the demo drug index (Arabic, case-insensitive
/// for the Latin letters that may appear in a typed name).
List<DrugAvailability> searchDrugAvailability(String query) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return drugAvailability
      .where((d) => d.drug.contains(q))
      .toList(growable: false);
}

/// a6 — Labs (display only, demo until the server exposes labs).
/// SWAP POINT: replace `labs` with the labs endpoint; screens read
/// these named fields only (name / tests / homeSampling / fromPrice).
/// No rating, no distance.
class Lab {
  final String name;
  final String tests;
  final bool homeSampling;
  final int fromPrice;
  final String region;
  const Lab(this.name, this.tests, this.homeSampling, this.fromPrice,
      this.region);
}

const labs = [
  Lab('معمل المختبر', 'تحاليل دم • سكر • كوليسترول • وظائف كبد', true, 150,
      'مدينة نصر'),
  Lab('معمل ألفا', 'تحاليل دم • هرمونات • فيتامين د', true, 180,
      'مصر الجديدة'),
  Lab('معمل النيل', 'تحاليل بول • مزرعة • سكر تراكمي', false, 120, 'الدقي'),
  Lab('معمل الشفاء', 'تحاليل دم • سيولة • وظائف كلى', true, 140, 'المعادي'),
];

/// a6 (map centring) — approximate centres of the demo regions
/// (latitude, longitude). The delivery map opens on the centre of
/// the user's selected region when GPS is unavailable; the region
/// step (a7) passes the real saved region name here.
/// SWAP POINT: replace with the server's region geometry when it exists.
const regionCenters = {
  'مدينة نصر': (30.05, 31.32),
  'مصر الجديدة': (30.09, 31.32),
  'المعادي': (29.96, 31.25),
  'عين شمس': (30.13, 31.32),
  'حلوان': (29.84, 31.30),
  'الدقي': (30.04, 31.21),
  'المهندسين': (30.05, 31.20),
  'فيصل': (30.00, 31.18),
  'الهرم': (29.99, 31.13),
  '6 أكتوبر': (29.97, 30.92),
  'مركز الرياض': (31.10, 30.94),
  'كفر الشيخ': (31.11, 30.94),
  'دسوق': (31.13, 30.65),
  'فوه': (31.20, 30.55),
};

/// Centre of a region by name (demo coordinates above); null when unknown.
(double, double)? regionCenterFor(String name) => regionCenters[name];

/// a7 — Regions (governorate → city/center → district).
/// CONFIRMED server shape (Ahmed, 2026-12-03): GET /api/regions
/// returns a direct list of {id, parent_id, level, slug, name_ar,
/// is_active, lat, lng}; level is one of country / governorate /
/// markaz / village / zone (a STRING, not an int — there is NO
/// has_children field; Region.fromJson derives it from the level:
/// country/governorate/markaz drill down, village/zone are leaves).
/// RegionApi (region_api.dart) is the single call site.
/// Demo tree is Egyptian only — «الرياض» appears only as
/// «مركز الرياض» in كفر الشيخ, never as a Saudi city.
class Region {
  final int id;
  final String name;
  final int? parentId;
  final int level; // demo tree: 0 = governorate, 1 = city/center, 2 = district
  final String? levelName; // server level string, null for demo regions
  final bool hasChildren;
  final String? slug;
  final bool isActive;
  final double? lat;
  final double? lng;
  final String? pathOverride;
  const Region(this.id, this.name,
      {this.parentId,
      required this.level,
      this.levelName,
      this.hasChildren = false,
      this.slug,
      this.isActive = true,
      this.lat,
      this.lng,
      this.pathOverride});

  /// Full path built from the tree, e.g. «القاهرة — مدينة نصر».
  /// Live regions resolved through the API carry their path in
  /// [pathOverride]; demo regions walk the demo tree via parentId.
  String get path {
    if (pathOverride != null && pathOverride!.isNotEmpty) {
      return pathOverride!;
    }
    final parts = <String>[name];
    var p = parentId;
    final seen = <int>{id};
    while (p != null && !seen.contains(p)) {
      seen.add(p);
      final parent = demoRegionById[p];
      if (parent == null) break;
      parts.insert(0, parent.name);
      p = parent.parentId;
    }
    return parts.join(' — ');
  }

  Region copyWith({String? pathOverride}) => Region(id, name,
      parentId: parentId,
      level: level,
      levelName: levelName,
      hasChildren: hasChildren,
      slug: slug,
      isActive: isActive,
      lat: lat,
      lng: lng,
      pathOverride: pathOverride ?? this.pathOverride);

  /// Server level string → int (the int is not compared anywhere;
  /// kept for the demo tree's int field). An int level passes
  /// through unchanged.
  static int _levelInt(Object? v) {
    if (v is int) return v;
    return switch (v) {
      'country' => 0,
      'governorate' => 1,
      'markaz' => 2,
      'village' => 3,
      'zone' => 4,
      _ => 0,
    };
  }

  /// Drill-down levels (have children); village/zone are leaves.
  /// Used only when the response carries no has_children field
  /// (the confirmed /regions contract has none).
  static bool _levelHasChildren(Object? v) {
    if (v is String) {
      return v == 'country' || v == 'governorate' || v == 'markaz';
    }
    return false;
  }

  /// Display path from a resolve response: a list of names (or
  /// {name_ar} objects) — the village name stays visible in the
  /// address even when the resolved region is the markaz.
  static String? _pathFromJson(Object? v) {
    if (v is! List || v.isEmpty) return null;
    final parts = <String>[
      for (final e in v)
        if (e is String && e.isNotEmpty)
          e
        else if (e is Map && (e['name_ar'] ?? e['name']) is String)
          (e['name_ar'] ?? e['name']) as String,
    ];
    if (parts.isEmpty) return null;
    return parts.join(' — ');
  }

  factory Region.fromJson(Map j) => Region(
        j['id'] as int,
        (j['name_ar'] ?? j['name'] ?? '') as String,
        parentId: j['parent_id'] as int?,
        level: _levelInt(j['level']),
        levelName: j['level'] is String ? j['level'] as String : null,
        hasChildren: j['has_children'] is bool
            ? j['has_children'] as bool
            : _levelHasChildren(j['level']),
        slug: j['slug'] as String?,
        isActive: j['is_active'] != false,
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        pathOverride: _pathFromJson(j['path']),
      );
}

/// a7 — Demo region tree (same shape as the API: id / name /
/// parent_id / level). Level-2 children exist only under مدينة نصر,
/// to demonstrate the third level; every other level-1 node is a leaf.
const demoRegions = [
  Region(1, 'القاهرة', level: 0, hasChildren: true),
  Region(11, 'مدينة نصر', parentId: 1, level: 1, hasChildren: true),
  Region(111, 'الحي الثامن', parentId: 11, level: 2),
  Region(112, 'الحي العاشر', parentId: 11, level: 2),
  Region(113, 'زهراء مدينة نصر', parentId: 11, level: 2),
  Region(12, 'مصر الجديدة', parentId: 1, level: 1),
  Region(13, 'المعادي', parentId: 1, level: 1),
  Region(14, 'عين شمس', parentId: 1, level: 1),
  Region(15, 'حلوان', parentId: 1, level: 1),
  Region(2, 'الجيزة', level: 0, hasChildren: true),
  Region(21, 'الدقي', parentId: 2, level: 1),
  Region(22, 'المهندسين', parentId: 2, level: 1),
  Region(23, 'فيصل', parentId: 2, level: 1),
  Region(24, 'الهرم', parentId: 2, level: 1),
  Region(25, '6 أكتوبر', parentId: 2, level: 1),
  Region(3, 'كفر الشيخ', level: 0, hasChildren: true),
  Region(31, 'مركز الرياض', parentId: 3, level: 1),
  Region(32, 'كفر الشيخ', parentId: 3, level: 1),
  Region(33, 'دسوق', parentId: 3, level: 1),
  Region(34, 'فوه', parentId: 3, level: 1),
];

final Map<int, Region> demoRegionById = {
  for (final r in demoRegions) r.id: r,
};

/// Demo slice of the tree: children of [parentId], or the
/// governorates when [parentId] is null. Same shape as the API.
List<Region> demoChildRegions({int? parentId}) => demoRegions
    .where((r) => r.parentId == parentId)
    .toList(growable: false);

/// Shop/order status — the exact API values (English) for laqino_api
/// binding. `new` is a Dart keyword, so the enum value is `newOrder`
/// with apiValue 'new'. Labels are the 1:1 Arabic renderings
/// (new = بانتظار الرد، accepted = مقبول، ready = جاهز،
/// picked = تم الاستلام، rejected = مرفوض).
enum OrderStatus {
  newOrder('new', 'بانتظار الرد'),
  accepted('accepted', 'مقبول'),
  ready('ready', 'جاهز'),
  picked('picked', 'تم الاستلام'),
  rejected('rejected', 'مرفوض');

  const OrderStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// v1 demo journey — the single source of truth for the demo order values
/// Ahmed's API layer will replace. Screens must read these named fields,
/// never hardcode the same values inside widgets.
abstract final class DemoOrder {
  static const String orderId = '4821';
  static const String pickupCode = '483920';
  static const String captainName = 'أحمد محمد';
  static const String captainFirstName = 'أحمد';
  static const int captainSuggestedFee = 25; // EGP, suggested by the captain
  static const int replyDeadlineMinutes = 30; // per-shop reply deadline
  static const String deliveryAddress = 'مدينة نصر – شارع عباس العقاد';
  static const String deliveryArea = 'مدينة نصر';

  /// Demo journey cart lines — the exact lines CartModel.fillDemoOrder
  /// loads. (name, desc, price, qty, shop, photo)
  static const demoLines = [
    ('مارجريتا (وسط + جبنة زيادة)', 'بيتزا كينج • وسط 30 سم', 110, 1,
        'بيتزا كينج', 'assets/img/pizza.jpg'),
    ('فطير مشكل', 'بيتزا كينج • فطير', 40, 2, 'بيتزا كينج',
        'assets/img/pizza3.jpg'),
    ('كباب مشكل', 'كبابجي الحاتي • مشويات', 160, 1, 'كبابجي الحاتي',
        'assets/img/bbq.jpg'),
  ];

  /// Per-shop statuses for the demo journey — the cart model and the
  /// tracking page both read this map.
  static const demoShopStatuses = {
    'بيتزا كينج': OrderStatus.accepted,
    'كبابجي الحاتي': OrderStatus.rejected,
  };

  /// Minutes each demo shop took to reply.
  static const demoReplyMinutes = {'بيتزا كينج': 10};

  /// Per-shop product totals for the static tracking summary.
  static const demoShopTotals = {'بيتزا كينج': 190, 'كبابجي الحاتي': 160};
}

const pizzaKing = Restaurant('بيتزا كينج', 'بيتزا • فطير • فراخ', 'مدينة نصر',
    'شارع عباس العقاد', 66, Icons.local_pizza_outlined,
    Color(0xFFFF6B00), Color(0xFFC2410C),
    coverImage: 'assets/img/pizza.jpg');

List<Restaurant> restaurants = [
  pizzaKing,
  Restaurant('كبابجي الحاتي', 'مشويات • كباب', 'مدينة نصر',
      'شارع مصطفى النحاس', 24, Icons.restaurant_outlined,
      Color(0xFF7C3AED), Color(0xFF4C1D95),
      coverImage: 'assets/img/bbq.jpg'),
  Restaurant('برجر هاوس', 'برجر • بطاطس', 'مصر الجديدة', 'شارع روكسي', 32,
      Icons.fastfood_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      coverImage: 'assets/img/burger.jpg'),
  Restaurant('فطاطري النيل', 'فطير • حلويات', 'الدقي', 'شارع التحرير', 18,
      Icons.cake_outlined, Color(0xFFEC4899), Color(0xFF9D174D),
      open: false, coverImage: 'assets/img/dessert.jpg'),
  Restaurant('شاورما زمان', 'شاورما • سوري', 'المعادي', 'شارع 9', 27,
      Icons.kebab_dining_outlined, Color(0xFF00B15E), Color(0xFF065F46),
      coverImage: 'assets/img/sandwich.jpg'),
];

const pizzaMenu = [
  MenuItem('مارجريتا', 'صلصة طماطم • موزاريلا • ريحان', 105,
      Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
      images: ['assets/img/pizza.jpg']),
  MenuItem('سوبر سوبريم', 'بيبروني • فلفل • زيتون • مشروم', 140,
      Icons.local_pizza_outlined, Color(0xFF7C3AED), Color(0xFF4C1D95),
      images: ['assets/img/pizza2.jpg']),
  MenuItem('تشيكن باربكيو', 'فراخ مشوية • صوص باربكيو • بصل', 120,
      Icons.local_pizza_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      images: ['assets/img/bbq.jpg']),
  MenuItem('فطير مشكل', 'جبنة • سجق • طماطم • فلفل', 40,
      Icons.cake_outlined, Color(0xFFEC4899), Color(0xFF9D174D),
      images: ['assets/img/pizza3.jpg']),
  MenuItem('زنجر', 'فراخ مقرمشة • صوص حار • خس', 115,
      Icons.fastfood_outlined, Color(0xFFEAB308), Color(0xFF92400E),
      images: ['assets/img/burger.jpg']),
  MenuItem('كريسبي', 'فراخ كريسبي • جبنة • مايونيز', 115,
      Icons.fastfood_outlined, Color(0xFF00B15E), Color(0xFF065F46),
      images: ['assets/img/crispy.jpg']),
];

/// Market chips (live mode replaces them with the server's souq categories).
List<String> marketChips = ['الكل', 'سيارات', 'ملابس', 'موبايلات', 'أثاث', 'عقارات'];

List<MarketAd> marketAds = [
  // a15 demo values: Honda is chat-only (its number stays hidden);
  // عباية بيتي shows the number (both); فستان سهرة is phone-only;
  // العباية السوداء is anonymous; الآيفون is unavailable.
  MarketAd('هوندا سيتي 2016', 'سيارات', 615000, 'مدينة نصر',
      Icons.directions_car_outlined, Color(0xFF0C1A30), Color(0xFF1D3A6E),
      photo: 'assets/img/ad-honda-city.jpg',
      phone: '01011112222',
      contactMethod: ContactMethod.chat,
      featured: true),
  MarketAd('عباية بيتي', 'ملابس', 1500, 'مصر الجديدة', Icons.checkroom_outlined,
      Color(0xFFEC4899), Color(0xFF9D174D),
      badge: 'جديد',
      photo: 'assets/img/ad-abaya-home.jpg',
      phone: '01012345678',
      contactMethod: ContactMethod.both,
      featured: true),
  MarketAd('فستان سهرة', 'ملابس', 350, 'المعادي', Icons.checkroom_outlined,
      Color(0xFF7C3AED), Color(0xFF4C1D95),
      photo: 'assets/img/ad-evening-dress.jpg',
      phone: '01098765432',
      contactMethod: ContactMethod.phone),
  MarketAd('عباية سوداء مطرزة', 'ملابس', 800, 'الدقي', Icons.checkroom_outlined,
      Color(0xFF0EA5E9), Color(0xFF0369A1),
      photo: 'assets/img/ad-abaya-black.jpg', anonymous: true),
  MarketAd('آيفون 13 - 128GB', 'موبايلات', 18500, 'مدينة نصر',
      Icons.smartphone_outlined, Color(0xFF1B2433), Color(0xFF475569),
      photo: 'assets/img/ad-iphone.jpg', available: false),
  MarketAd('كنبة 3 مقاعد', 'أثاث', 4200, 'مصر الجديدة', Icons.weekend_outlined,
      Color(0xFFB45309), Color(0xFF78350F),
      photo: 'assets/img/ad-sofa.jpg'),
  MarketAd('شقة 90م - إيجار', 'عقارات', 8500, 'المعادي', Icons.apartment_outlined,
      Color(0xFF00B15E), Color(0xFF065F46),
      photo: 'assets/img/ad-apartment.jpg',
      featured: true),
  MarketAd('غسالة أوتوماتيك', 'أجهزة', 6800, 'الدقي', Icons.local_laundry_service_outlined,
      Color(0xFF0284C7), Color(0xFF0C4A6E),
      photo: 'assets/img/ad-washer.jpg'),
];

const marketShops = [
  Shop('سوبر ماركت أولاد رجب', 'سوبر ماركت', 'مدينة نصر', 'شارع عباس العقاد',
      120, Icons.shopping_basket_outlined, Color(0xFF00B15E),
      Color(0xFF065F46)),
  Shop('مخبز الفرن الذهبي', 'مخبوزات', 'مصر الجديدة', 'شارع روكسي', 45,
      Icons.bakery_dining_outlined, Color(0xFFB45309), Color(0xFF78350F)),
  Shop('صيدلية النور', 'صيدلية', 'الدقي', 'شارع التحرير', 300,
      Icons.local_pharmacy_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1)),
  Shop('تك ستور للموبايلات', 'موبايلات', 'المعادي', 'شارع 9', 85,
      Icons.smartphone_outlined, Color(0xFF1B2433), Color(0xFF475569)),
  Shop('مطعم كبابجي الأصيل', 'مطاعم', 'مدينة نصر', 'شارع مكرم عبيد', 60,
      Icons.restaurant_outlined, Color(0xFF7C3AED), Color(0xFF4C1D95)),
  Shop('كافيه روسترو', 'مقاهي', 'مصر الجديدة', 'شارع الكوربة', 25,
      Icons.local_cafe_outlined, Color(0xFFB45309), Color(0xFF78350F),
      open: false),
];

const pharmacyOffers = [
  PharmacyOffer('صيدلية النور', 'شارع الجلاء', 4.8, 320, 'توصيل 30 د',
      distance: '1.2 كم'),
  PharmacyOffer('صيدلية الشفاء', 'شارع التحرير', 4.6, 310, 'توصيل 25 د',
      distance: '0.8 كم'),
  PharmacyOffer('صيدلية الحياة', 'حي الجامعة', 4.9, 335, 'توصيل 40 د',
      distance: '2.1 كم'),
];

const doctors = [
  Doctor('د. أحمد سامي', 'باطنة - استشاري', 'عيادة النور - شارع الجلاء', 4.9, 200,
      available: true, avatar: 'assets/img/avatar-doctor-ahmed.png'),
  Doctor('د. سارة محمد', 'أطفال وحديثي الولادة', 'مركز الشفاء الطبي', 4.8, 120,
      available: false, avatar: 'assets/img/avatar-doctor-sara.png'),
  Doctor('د. عمر خالد', 'عظام ومفاصل', 'عيادة السلام', 4.7, 180,
      available: true, avatar: 'assets/img/avatar-doctor-omar.png'),
  Doctor('د. منى علي', 'جلدية وتجميل', 'مركز الحياة', 4.9, 200,
      available: false, avatar: 'assets/img/avatar-doctor-mona.png'),
];

const notifications = [
  ('تم توصيل طلبك', 'طلبك من بيتزا كينج وصل بالسلامة. بالهنا والشفا!', '2 س', Icons.check_circle_outlined, Color(0xFF00B15E)),
  ('مطعم جديد: كبابجي الحاتي', 'مشويات وكباب — مدينة نصر.', '5 س', Icons.local_offer_outlined, Color(0xFFFF6B00)),
  ('روشتتك جاهزة', 'صيدلية النور ردت على روشتتك بعرض 320 ج. اختار العرض المناسب.', '1 ي', Icons.local_pharmacy_outlined, Color(0xFF0EA5E9)),
  ('دليفري في الطريق', 'الكابتن أحمد استلم طلبك وهو في الطريق ليك دلوقتي.', '1 ي', Icons.delivery_dining_outlined, Color(0xFF7C3AED)),
];

const categories = [
  ('مطاعم', Icons.restaurant_outlined, Color(0xFFFF6B00)),
  ('ماركت', Icons.shopping_basket_outlined, Color(0xFF00B15E)),
  ('صيدلية', Icons.local_pharmacy_outlined, Color(0xFF0EA5E9)),
  ('خضار', Icons.eco_outlined, Color(0xFF65A30D)),
  ('حلويات', Icons.cake_outlined, Color(0xFFEC4899)),
  ('مشروبات', Icons.local_cafe_outlined, Color(0xFFB45309)),
  ('مخبوزات', Icons.bakery_dining_outlined, Color(0xFF7C3AED)),
];

/// a15 — in-app buyer↔seller chat (demo only, replaces WhatsApp).
/// No network anywhere: the store is in-memory; sending a message
/// only appends it locally. The thread screen polls with a Timer
/// placeholder (see chat_thread.dart) — it never calls the network.
class ChatMessage {
  final String id;
  final String text; // empty when the message is an image
  final String? image; // asset path, null for a text message
  final bool mine;
  final String time; // display string, e.g. '10:24 ص'
  // connected mode: server message id; remoteImage = an image fetched
  // from GET /api/chats/<thread>/images/<id> (needs the auth header).
  final int? serverId;
  final bool remoteImage;
  const ChatMessage(this.id, this.text,
      {this.image,
      required this.mine,
      required this.time,
      this.serverId,
      this.remoteImage = false});
  bool get isImage => image != null || remoteImage;
}

class ChatThread {
  final String id; // listing title (stable demo id)
  final String listingTitle;
  final int listingPrice;
  final String? listingPhoto;
  final String sellerName;
  final bool anonymousSeller;
  bool listingAvailable;
  bool blocked;
  bool blockedByMe = false;
  // connected mode: real thread id (null = local demo thread).
  int? serverId;
  int? lastServerMsgId;
  String? sellerNameLive;
  String? listingTitleLive;
  // الوضع الحي: بيانات الإعلان من payload الثريد + GET /listings/<id>
  int? listingId;
  String? listingStatus;
  int? listingPriceLive;
  String? listingPhotoLive;
  bool listingFetched = false;
  String? lastTimeLive;
  String? reportedReason;
  final List<ChatMessage> messages;
  int unread;
  ChatThread({
    required this.id,
    required this.listingTitle,
    required this.listingPrice,
    this.listingPhoto,
    required this.sellerName,
    this.anonymousSeller = false,
    this.listingAvailable = true,
    this.blocked = false,
    this.reportedReason,
    List<ChatMessage>? messages,
    this.unread = 0,
  }) : messages = messages ?? [];

  bool get hasMessages => messages.isNotEmpty;
  ChatMessage? get lastMessage =>
      messages.isEmpty ? null : messages.last;

  /// List preview: an image message shows the word «صورة».
  String get lastPreview {
    final m = lastMessage;
    if (m == null) return '';
    return m.isImage ? 'صورة' : m.text;
  }

  String get lastTime => lastTimeLive ?? lastMessage?.time ?? '';
  String get sellerDisplay =>
      anonymousSeller ? 'مستخدم مجهول' : (sellerNameLive ?? sellerName);
  String get titleDisplay => listingTitleLive ?? listingTitle;

  /// Sending is off when the listing is gone or the thread is blocked.
  bool get canSend => listingAvailable && !blocked;
}

/// a15 — the in-memory chat store. Single source of truth for the
/// chat list, the thread screens and the Profile «محادثاتي» badge.
/// Demo threads cover every case: unread, image last message,
/// blocked, anonymous seller, unavailable listing.
class ChatStore extends ChangeNotifier {
  final List<ChatThread> _threads = _demoThreads();
  List<ChatThread> get threads => List.unmodifiable(_threads);

  /// Threads with at least one message, most recent first. Empty
  /// threads never appear in the list.
  List<ChatThread> get visibleThreads => live.active
      ? List.unmodifiable(_liveThreads)
      : _threads.where((t) => t.hasMessages).toList(growable: false);

  int get totalUnread => (live.active ? _liveThreads : _threads)
      .where((t) => t.hasMessages)
      .fold(0, (sum, t) => sum + t.unread);

  // ---------------- connected mode (real chat.py endpoints) ----------------
  // POST /api/listings/<id>/chat, GET /api/chats, GET /api/chats/<id>?after=,
  // POST .../messages, .../images, .../block, .../report. Polling, no socket.
  final List<ChatThread> _liveThreads = [];

  static String _fmtTime(int epoch) {
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
    final n = DateTime.now();
    var h = d.hour % 12;
    if (h == 0) h = 12;
    final m = d.minute.toString().padLeft(2, '0');
    final t = '$h:$m ${d.hour < 12 ? 'ص' : 'م'}';
    if (d.year == n.year && d.month == n.month && d.day == n.day) return t;
    return '${d.day}/${d.month} $t';
  }

  ChatThread _liveThread(int sid,
      {String title = '', String seller = '', bool anon = false}) {
    for (final t in _liveThreads) {
      if (t.serverId == sid) return t;
    }
    final t = ChatThread(
        id: 's$sid',
        listingTitle: title,
        listingPrice: 0,
        sellerName: seller,
        anonymousSeller: anon)
      ..serverId = sid;
    _liveThreads.add(t);
    return t;
  }

  /// GET /api/chats → the chat list (threads with at least one message).
  Future<void> refreshList() async {
    if (!live.active) return;
    final raw = await live.client.chats();
    final seen = <int>{};
    for (final j in raw.whereType<Map>()) {
      final sid = (j['id'] as num).toInt();
      seen.add(sid);
      final t = _liveThread(sid,
          title: '${j['listing_title'] ?? ''}', seller: '${j['other_name'] ?? ''}');
      t.listingAvailable = j['listing_status'] == 'approved';
      t.blocked = j['blocked'] == true;
      t.unread = ((j['unread'] as num?) ?? 0).toInt();
      final last = j['last'];
      if (last is Map && t.lastServerMsgId == null) {
        t.messages
          ..clear()
          ..add(ChatMessage('last$sid', '${last['body'] ?? ''}',
              mine: last['mine'] == true,
              time: _fmtTime((last['at'] as num).toInt()),
              remoteImage: last['image'] == true));
      }
      if (last is Map) t.lastTimeLive = _fmtTime((last['at'] as num).toInt());
      _threads.remove(t);
    }
    _liveThreads.removeWhere((t) => !seen.contains(t.serverId) && !t.hasMessages);
    notifyListeners();
  }

  /// Open (or create) the real thread for a live listing. Returns null and
  /// shows the server's message on failure (e.g. phone-only seller).
  Future<ChatThread?> openForListing(BuildContext context, MarketAd ad) async {
    if (!live.active || ad.listingId == null) return threadForListing(ad);
    try {
      final sid = await live.client.openListingChat(ad.listingId!);
      final t = _liveThread(sid,
          title: ad.title, seller: ad.seller ?? '', anon: ad.anonymous);
      return t;
    } on api.ApiError catch (e) {
      if (context.mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (context.mounted) showAppSnack(context, 'اتأكد من الاتصال وحاول تاني');
    }
    return null;
  }

  /// GET /api/chats/<id>?after=<last> → appends new messages, marks read.
  Future<void> loadThread(ChatThread t) async {
    final sid = t.serverId;
    if (sid == null || !live.active) return;
    final after = t.lastServerMsgId ?? 0;
    final r = await live.client.chatThread(sid, after: after);
    final th = r['thread'] as Map? ?? const {};
    if (after == 0 && t.messages.length == 1 && t.lastServerMsgId == null) {
      t.messages.clear(); // placeholder from the list
    }
    final msgs = (r['messages'] as List? ?? const []).whereType<Map>();
    for (final m in msgs) {
      final id = (m['id'] as num).toInt();
      t.messages.add(ChatMessage('s$id', '${m['body'] ?? ''}',
          mine: m['mine'] == true,
          time: _fmtTime((m['created_at'] as num).toInt()),
          serverId: id,
          remoteImage: m['image'] == true));
      t.lastServerMsgId = id;
    }
    t.blocked = th['blocked'] == true;
    t.blockedByMe = th['blocked_by_me'] == true;
    t.listingAvailable = th['listing_status'] == 'approved';
    t.listingStatus = th['listing_status'] == null ? null : '${th['listing_status']}';
    final lidv = th['listing_id'];
    if (lidv is num) t.listingId = lidv.toInt();
    final on = '${th['other_name'] ?? ''}';
    if (on.isNotEmpty) t.sellerNameLive = on;
    final lt = '${th['listing_title'] ?? ''}';
    if (lt.isNotEmpty) t.listingTitleLive = lt;
    t.unread = 0;
    notifyListeners();
    // السعر والصورة مش في payload الثريد: بنجيب الإعلان مرة واحدة (بدل ما نعرض 0)
    if (!t.listingFetched && t.listingId != null) {
      t.listingFetched = true;
      try {
        final d = await live.client.listingDetail(t.listingId!);
        t.listingPriceLive = ((d['price'] as num?) ?? 0).round();
        final imgs = (d['images'] as List?) ?? const [];
        if (imgs.isNotEmpty) t.listingPhotoLive = live.client.listingImageUrl(t.listingId!, (imgs.first as num).toInt());
        notifyListeners();
      } catch (_) {
        t.listingFetched = false;
      }
    }
  }

  /// Returns null on success, or the server's Arabic error message.
  Future<String?> send(ChatThread t, String text) async {
    final sid = t.serverId;
    if (sid == null || !live.active) {
      sendMessage(t, text);
      return null;
    }
    try {
      await live.client.sendChatMessage(sid, text);
      await loadThread(t);
      return null;
    } on api.ApiError catch (e) {
      return e.message;
    } catch (_) {
      return 'اتأكد من الاتصال وحاول تاني';
    }
  }

  Future<String?> sendImageLive(ChatThread t, String base64Data) async {
    final sid = t.serverId;
    if (sid == null) return 'غير متاح';
    try {
      await live.client.sendChatImage(sid, base64Data);
      await loadThread(t);
      return null;
    } on api.ApiError catch (e) {
      return e.message;
    } catch (_) {
      return 'اتأكد من الاتصال وحاول تاني';
    }
  }

  Future<String?> blockLive(ChatThread t, bool block) async {
    final sid = t.serverId;
    if (sid == null) {
      setBlocked(t, block);
      return null;
    }
    try {
      await live.client.blockChat(sid, block);
      await loadThread(t);
      return null;
    } on api.ApiError catch (e) {
      return e.message;
    } catch (_) {
      return 'اتأكد من الاتصال وحاول تاني';
    }
  }

  Future<String?> reportLive(ChatThread t, String reason) async {
    final sid = t.serverId;
    if (sid == null) {
      report(t, reason);
      return null;
    }
    try {
      await live.client.reportChat(sid, reason);
      t.reportedReason = reason;
      notifyListeners();
      return null;
    } on api.ApiError catch (e) {
      return e.message;
    } catch (_) {
      return 'اتأكد من الاتصال وحاول تاني';
    }
  }

  /// The thread for a listing — the existing one, or a new empty one
  /// (starts empty and stays out of the list until the first message
  /// is sent).
  ChatThread threadForListing(MarketAd ad) {
    for (final t in _threads) {
      if (t.id == ad.title) return t;
    }
    final t = ChatThread(
      id: ad.title,
      listingTitle: ad.title,
      listingPrice: ad.price,
      listingPhoto: ad.photo,
      // Demo ads carry no seller name (server field) — same fallback
      // the ProductPage shows: 'أحمد م.'.
      sellerName: ad.seller ?? 'أحمد م.',
      anonymousSeller: ad.anonymous,
      listingAvailable: ad.available,
    );
    _threads.add(t);
    notifyListeners();
    return t;
  }

  /// Opening a thread marks it read (unread → 0).
  void markRead(ChatThread t) {
    if (t.unread != 0) {
      t.unread = 0;
      notifyListeners();
    }
  }

  void sendMessage(ChatThread t, String text, {String? image}) {
    t.messages.add(ChatMessage(
        'm${t.messages.length}_${DateTime.now().millisecondsSinceEpoch}',
        text,
        image: image,
        mine: true,
        time: 'الآن'));
    // Most recent first.
    _threads.remove(t);
    _threads.insert(0, t);
    notifyListeners();
  }

  void setBlocked(ChatThread t, bool blocked) {
    t.blocked = blocked;
    notifyListeners();
  }

  void report(ChatThread t, String reason) {
    t.reportedReason = reason;
    notifyListeners();
  }

  static List<ChatThread> _demoThreads() => [
        ChatThread(
          id: 'هوندا سيتي 2016',
          listingTitle: 'هوندا سيتي 2016',
          listingPrice: 615000,
          listingPhoto: 'assets/img/ad-honda-city.jpg',
          sellerName: 'أحمد م.',
          unread: 2,
          messages: [
            const ChatMessage('h1', 'أهلًا، العربية لسه متاحة',
                mine: false, time: '10:02 ص'),
            const ChatMessage('h2', 'تمام، ممكن أشوفها النهاردة؟',
                mine: true, time: '10:05 ص'),
            const ChatMessage('h3', 'أيوه، المعاينة في مدينة نصر بعد العصر',
                mine: false, time: '10:20 ص'),
            const ChatMessage('h4', 'والسعر قابل للتفاوض البسيط',
                mine: false, time: '10:21 ص'),
          ],
        ),
        ChatThread(
          id: 'عباية بيتي',
          listingTitle: 'عباية بيتي',
          listingPrice: 1500,
          listingPhoto: 'assets/img/ad-abaya-home.jpg',
          sellerName: 'سارة ع.',
          unread: 1,
          messages: [
            const ChatMessage('a1', 'العباية لسه متاحة؟',
                mine: true, time: 'أمس 8:10 م'),
            const ChatMessage('a2', 'أيوه متاحة، المقاس M',
                mine: false, time: 'أمس 8:12 م'),
            const ChatMessage('a3', '',
                image: 'assets/img/ad-abaya-home.jpg',
                mine: false,
                time: 'أمس 8:13 م'),
          ],
        ),
        ChatThread(
          id: 'فستان سهرة',
          listingTitle: 'فستان سهرة',
          listingPrice: 350,
          listingPhoto: 'assets/img/ad-evening-dress.jpg',
          sellerName: 'محمد س.',
          blocked: true,
          messages: [
            const ChatMessage('f1', 'الفستان لسه موجود؟',
                mine: true, time: 'أمس 6:00 م'),
            const ChatMessage('f2', 'موجود، بس السعر نهائي',
                mine: false, time: 'أمس 6:05 م'),
            const ChatMessage('f3', 'تمام، هكلمك بكرة',
                mine: true, time: 'أمس 6:10 م'),
          ],
        ),
        ChatThread(
          id: 'عباية سوداء مطرزة',
          listingTitle: 'عباية سوداء مطرزة',
          listingPrice: 800,
          listingPhoto: 'assets/img/ad-abaya-black.jpg',
          sellerName: 'بائع',
          anonymousSeller: true,
          messages: [
            const ChatMessage('b1', 'أهلًا، العباية مقاس L',
                mine: false, time: 'أمس 2:30 م'),
            const ChatMessage('b2', 'ممكن صورة أوضح للتطريز؟',
                mine: true, time: 'أمس 2:35 م'),
            const ChatMessage('b3', 'حاضر، هبعتها دلوقتي',
                mine: false, time: 'أمس 2:40 م'),
          ],
        ),
        ChatThread(
          id: 'آيفون 13 - 128GB',
          listingTitle: 'آيفون 13 - 128GB',
          listingPrice: 18500,
          listingPhoto: 'assets/img/ad-iphone.jpg',
          sellerName: 'كريم ح.',
          listingAvailable: false,
          messages: [
            const ChatMessage('i1', 'الآيفون لسه متاح؟',
                mine: true, time: 'أول أمس 11:00 ص'),
            const ChatMessage('i2', 'أيوه، البطارية 92%',
                mine: false, time: 'أول أمس 11:05 ص'),
            const ChatMessage('i3', 'تمام، هتواصل معاك',
                mine: true, time: 'أول أمس 11:10 ص'),
          ],
        ),
      ];
}

/// a15 — the single in-memory chat store (demo only).
final chatStore = ChatStore();
