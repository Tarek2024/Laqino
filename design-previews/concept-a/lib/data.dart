import './ui.dart';
import 'i18n.dart';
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
  /// اسم الصنف بلغتين من السيرفر (name_ar/name_en). الاسم اللي بيتعرض وقت
  /// الرسم بييجي من displayName، و`name` بيفضل زي ما هو لأنه مستخدم كمفتاح
  /// في السلة (qtyOf/addItem) — تغييره كان هيغيّر سلوك السلة.
  String get displayName => pickName(
        {'name': name, 'name_ar': nameAr, 'name_en': nameEn}, 'name');
  final String description;
  final int price;
  final List<String> images;
  final IconData icon;
  final Color from;
  final Color to;
  final int id; // server item id (0 = demo)
  final List<api.OptGroup> groups; // خيارات الصنف من السيرفر (فاضية = بدون خيارات)
  final int categoryId; // قسم المنيو في المحل (0 = مش معروف)
  final String? nameEn; // الاسم الإنجليزي (لو السيرفر بعته)
  final String? nameAr; // الاسم العربي الخام (للبحث)
  const MenuItem(this.name, this.description, this.price, this.icon,
      this.from, this.to,
      {this.images = const [],
      this.id = 0,
      this.groups = const [],
      this.categoryId = 0,
      this.nameEn,
      this.nameAr});
}

/// Server fields only (laqino_api contract): name, type, region, address,
/// open/closed, itemCount, coverImage. No rating, no reviews, no delivery
/// time, no per-shop fee — the server does not return those.
class Restaurant {
  final String name;
  /// اسما المحل بلغتين من السيرفر. `name` هو النص المخزَّن، والعرض بياخد
  /// displayName اللي بيختار اللغة الحالية.
  final String? nameAr, nameEn;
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
  /// جاي من محافظة تانية (out_of_region) واسم منطقته.
  final bool outOfRegion;
  final String? outOfRegionName;
  const Restaurant(this.name, this.type, this.region, this.address,
      this.itemCount, this.icon, this.from, this.to,
      {this.open = true, this.coverImage, this.id = 0, this.typeId = 0, this.typeSlug = '',
      this.outOfRegion = false, this.outOfRegionName, this.nameAr, this.nameEn});

  /// الاسم بلغة الواجهة الحالية (وقت الرسم، فتبديل اللغة بيعيد بناء الشاشة
  /// من نفس البيانات)، وإلا النص المخزَّن.
  String get displayName {
    final n = pickName({'name_ar': nameAr, 'name_en': nameEn}, 'name');
    return n.isEmpty ? name : n;
  }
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
  /// جاي من محافظة تانية (out_of_region من السيرفر) + اسم منطقته.
  final bool outOfRegion;
  final String? regionName;
  const MarketAd(this.title, this.cat, this.price, this.area, this.icon,
      this.from, this.to,
      {this.badge,
      this.outOfRegion = false,
      this.regionName,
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

const pharmacyProductSections = <String>[];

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

const approvedPharmacies = <Pharmacy>[];

/// a6 — Storefront category taxonomy (fixed, Egyptian, no Gulf
/// category). Each category is (name, icon).
const pharmacyStoreCategories = <(String, IconData)>[];

const pharmacyProducts = <PharmacyProduct>[];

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

const drugAvailability = <DrugAvailability>[];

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

const labs = <Lab>[];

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
/// مراكز الخريطة بالـslug (مفتاح ثابت مش بيتغير مع اللغة) — بيتقرا الأول،
/// وبعده الاسم العربي كـfallback للبيانات القديمة.
const regionCenterSlugs = <String, (double, double)>{};

(double, double)? regionCenterFor(String name, {String? slug}) {
  if (slug != null && slug.isNotEmpty) {
    final bySlug = regionCenterSlugs[slug];
    if (bySlug != null) return bySlug;
  }
  return regionCenters[name];
}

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
  /// هل السيرفر قال بنفسه إن للمنطقة أبناء (`has_children` في الرد)؟
  /// null = الرد مفيهوش الحقل، يعني مجهول — وساعتها الأبناء بيتأكدوا من نداء
  /// السيرفر نفسه، مش من `level`.
  final bool? serverHasChildren;
  final String? slug;
  final bool isActive;
  final double? lat;
  final double? lng;
  final String? pathOverride;
  /// اسم المنطقة بالعربي والإنجليزي زي ما السيرفر بعتهم — بنحتفظ بالاتنين
  /// عشان اسم المنطقة يتبدّل مع اللغة من غير رجوع للسيرفر.
  final String? nameAr;
  final String? nameEn;
  /// أسلاف المنطقة [{id, name_ar, name_en, level, slug}] من الجذر للفرع.
  /// بنخزنهم كأسلاف مش كنص جاهز، والمسار بيتبني وقت العرض بـentityName.
  final List<Map<String, dynamic>> ancestors;
  const Region(this.id, this.name,
      {this.parentId,
      required this.level,
      this.levelName,
      this.hasChildren = false,
      this.serverHasChildren,
      this.slug,
      this.isActive = true,
      this.lat,
      this.lng,
      this.pathOverride,
      this.nameAr,
      this.nameEn,
      this.ancestors = const []});

  /// اسم المنطقة باللغة الحالية: الإنجليزي لو موجود، وإلا العربي (fallback
  /// مقصود — مفيش اسم فاضي على الشاشة).
  String get localizedName {
    final ar = (nameAr ?? name).trim();
    if (AppSettings.instance.isArabic) return ar.isEmpty ? name : ar;
    final en = (nameEn ?? '').trim();
    if (en.isNotEmpty) return en;
    return ar.isEmpty ? name : ar;
  }

  /// صف السلف بتاع المنطقة دي — بنستخدمه لما نبني مسار الأبناء.
  Map<String, dynamic> get ancestorMap => {
        'id': id,
        'name_ar': nameAr ?? name,
        'name_en': nameEn,
        'level': levelName,
        'slug': slug,
      };

  /// Full path built from the tree, e.g. «القاهرة — مدينة نصر».
  /// Live regions carry their ancestors ([ancestors]) so the path is built at
  /// display time in the current language — switching the app language
  /// changes the header immediately without a network call. [pathOverride] is
  /// the older localized string, kept as a fallback for saved data written
  /// before ancestors existed; demo regions walk the demo tree via parentId.
  String get path {
    if (ancestors.isNotEmpty) {
      final names = <String>[
        for (final a in ancestors)
          if (entityName(a).isNotEmpty) entityName(a),
        if (localizedName.isNotEmpty) localizedName,
      ];
      if (names.isNotEmpty) return names.join(' — ');
    }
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

  Region copyWith(
          {String? pathOverride, List<Map<String, dynamic>>? ancestors}) =>
      Region(id, name,
          parentId: parentId,
          level: level,
          levelName: levelName,
          hasChildren: hasChildren,
          serverHasChildren: serverHasChildren,
          slug: slug,
          isActive: isActive,
          lat: lat,
          lng: lng,
          pathOverride: pathOverride ?? this.pathOverride,
          nameAr: nameAr,
          nameEn: nameEn,
          ancestors: ancestors ?? this.ancestors);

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
        else if (e is Map && entityName(e).isNotEmpty)
          entityName(e),
    ];
    if (parts.isEmpty) return null;
    return parts.join(' — ');
  }

  /// أسلاف المنطقة من رد السيرفر: `path` ممكن ييجي كائنات
  /// [{id, name_ar, name_en, level}] (العقد الجديد) أو نصوص جاهزة (القديم).
  static List<Map<String, dynamic>> _ancestorsFromJson(Object? v, int selfId) {
    if (v is! List) return const [];
    final out = <Map<String, dynamic>>[];
    for (final e in v) {
      if (e is! Map) continue;
      final id = e['id'];
      if (id is int && id == selfId) continue;
      out.add({
        'id': id,
        'name_ar': e['name_ar'] ?? e['name'],
        'name_en': e['name_en'],
        'level': e['level'],
        'slug': e['slug'],
      });
    }
    return out;
  }

  factory Region.fromJson(Map j) => Region(
        j['id'] as int,
        entityName(j),
        parentId: j['parent_id'] as int?,
        level: _levelInt(j['level']),
        levelName: j['level'] is String ? j['level'] as String : null,
        hasChildren: j['has_children'] is bool
            ? j['has_children'] as bool
            : _levelHasChildren(j['level']),
        serverHasChildren: j['has_children'] is bool
            ? j['has_children'] as bool
            : null,
        slug: j['slug'] as String?,
        isActive: j['is_active'] != false,
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        // المسار الكائنات الجديد أولًا؛ النص القديم fallback.
        pathOverride: _ancestorsFromJson(j['path'], j['id'] as int).isEmpty
            ? _pathFromJson(j['path'])
            : null,
        nameAr: j['name_ar'] as String?,
        nameEn: j['name_en'] as String?,
        ancestors: _ancestorsFromJson(j['path'], j['id'] as int).isNotEmpty
            ? _ancestorsFromJson(j['path'], j['id'] as int)
            : _ancestorsFromJson(j['ancestors'], j['id'] as int),
      );
}

/// a7 — Demo region tree (same shape as the API: id / name /
/// parent_id / level). Level-2 children exist only under مدينة نصر,
/// to demonstrate the third level; every other level-1 node is a leaf.
const demoRegions = <Region>[];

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
  static const demoLines = <(String, String, int, int, String, String)>[];

  /// Per-shop statuses for the demo journey — the cart model and the
  /// tracking page both read this map.
  static const demoShopStatuses = <String, OrderStatus>{};

  /// Minutes each demo shop took to reply.
  static const demoReplyMinutes = <String, int>{};

  /// Per-shop product totals for the static tracking summary.
  static const demoShopTotals = <String, int>{};
}

List<Restaurant> restaurants = <Restaurant>[];

/// Market chips (live mode replaces them with the server's souq categories).
List<String> marketChips = ['الكل', 'سيارات', 'ملابس', 'موبايلات', 'أثاث', 'عقارات'];

List<MarketAd> marketAds = <MarketAd>[];

const marketShops = <Shop>[];

const pharmacyOffers = <PharmacyOffer>[];

const doctors = <Doctor>[];

const notifications = <(String, String, String, IconData, Color)>[];

const categories = <(String, IconData, Color)>[];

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
    if (epoch <= 0) return ''; // مفيش وقت معروف: مبنطبعش 1970
    final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
    final n = DateTime.now();
    var h = d.hour % 12;
    if (h == 0) h = 12;
    final m = d.minute.toString().padLeft(2, '0');
    final t = '$h:$m ${tr(d.hour < 12 ? 'ص' : 'م')}';
    if (d.year == n.year && d.month == n.month && d.day == n.day) return t;
    return '${d.day}/${d.month} $t';
  }

  /// محادثة برقمها — بنعملها لو مش موجودة (إشعار شات لموضوع لسه مش في القايمة).
  ChatThread threadById(int sid, {String title = 'محادثة'}) =>
      _liveThread(sid, title: title);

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
      // Demo ads carry no seller name (server field): a neutral «بائع»
      // instead of an invented person.
      sellerName: ad.seller ?? 'بائع',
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

  static List<ChatThread> _demoThreads() => <ChatThread>[];
}

/// a15 — the single in-memory chat store (demo only).
final chatStore = ChatStore();
