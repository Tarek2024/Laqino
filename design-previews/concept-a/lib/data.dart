import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;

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

/// Preview vs connected mode (single source of truth).
/// False = preview/mock mode (demo data, menu category tabs visible).
/// Ahmed's binding sets this true in connected mode (real server,
/// which has no menu categories) and the tabs hide.
abstract final class AppConfig {
  /// True when the app is built with an API base URL (--dart-define=API_BASE),
  /// i.e. Ahmed's connected binding; preview builds leave API_BASE empty.
  static const bool connectedMode =
      String.fromEnvironment('API_BASE', defaultValue: '') != '';
}

class MenuItem {
  final String name;
  final String description;
  final int price;
  final List<String> images;
  final IconData icon;
  final Color from;
  final Color to;
  final int id; // server item id (0 = demo)
  const MenuItem(this.name, this.description, this.price, this.icon,
      this.from, this.to, {this.images = const [], this.id = 0});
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
  const Restaurant(this.name, this.type, this.region, this.address,
      this.itemCount, this.icon, this.from, this.to,
      {this.open = true, this.coverImage, this.id = 0});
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
  final String? photo;
  const MarketAd(this.title, this.cat, this.price, this.area, this.icon,
      this.from, this.to, {this.badge, this.photo});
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
  MarketAd('هوندا سيتي 2016', 'سيارات', 615000, 'مدينة نصر',
      Icons.directions_car_outlined, Color(0xFF0C1A30), Color(0xFF1D3A6E),
      photo: 'assets/img/ad-honda-city.jpg'),
  MarketAd('عباية بيتي', 'ملابس', 1500, 'مصر الجديدة', Icons.checkroom_outlined,
      Color(0xFFEC4899), Color(0xFF9D174D),
      badge: 'جديد', photo: 'assets/img/ad-abaya-home.jpg'),
  MarketAd('فستان سهرة', 'ملابس', 350, 'المعادي', Icons.checkroom_outlined,
      Color(0xFF7C3AED), Color(0xFF4C1D95),
      photo: 'assets/img/ad-evening-dress.jpg'),
  MarketAd('عباية سوداء مطرزة', 'ملابس', 800, 'الدقي', Icons.checkroom_outlined,
      Color(0xFF0EA5E9), Color(0xFF0369A1),
      photo: 'assets/img/ad-abaya-black.jpg'),
  MarketAd('آيفون 13 - 128GB', 'موبايلات', 18500, 'مدينة نصر',
      Icons.smartphone_outlined, Color(0xFF1B2433), Color(0xFF475569),
      photo: 'assets/img/ad-iphone.jpg'),
  MarketAd('كنبة 3 مقاعد', 'أثاث', 4200, 'مصر الجديدة', Icons.weekend_outlined,
      Color(0xFFB45309), Color(0xFF78350F),
      photo: 'assets/img/ad-sofa.jpg'),
  MarketAd('شقة 90م - إيجار', 'عقارات', 8500, 'المعادي', Icons.apartment_outlined,
      Color(0xFF00B15E), Color(0xFF065F46),
      photo: 'assets/img/ad-apartment.jpg'),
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
