import 'package:flutter/material.dart';

/// Static demo data — real values from the Laqino app screenshots/briefs.
class MenuItem {
  final String name;
  final String desc;
  final int price;
  final IconData icon;
  final Color from;
  final Color to;
  final bool isOffer;
  final int? oldPrice;
  final String? photo;
  const MenuItem(this.name, this.desc, this.price, this.icon, this.from,
      this.to, {this.isOffer = false, this.oldPrice, this.photo});
}

class Restaurant {
  final String name;
  final String cat;
  final double rating;
  final int reviews;
  final String time;
  final int fee;
  final IconData icon;
  final Color from;
  final Color to;
  final bool open;
  final String? photo;
  const Restaurant(this.name, this.cat, this.rating, this.reviews, this.time,
      this.fee, this.icon, this.from, this.to, {this.open = true, this.photo});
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

class Shop {
  final String name;
  final String cat;
  final double rating;
  final String area;
  final String distance;
  final bool open;
  final IconData icon;
  final Color from;
  final Color to;
  const Shop(this.name, this.cat, this.rating, this.area, this.distance,
      this.open, this.icon, this.from, this.to);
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

const pizzaKing = Restaurant('بيتزا كينج', 'بيتزا • فطير • فراخ', 4.5, 120,
    '20-25 د', 10, Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
    photo: 'assets/img/pizza.jpg');

const restaurants = [
  pizzaKing,
  Restaurant('كبابجي الرياض', 'مشويات • كباب', 4.7, 86, '25-35 د', 12,
      Icons.restaurant_outlined, Color(0xFF7C3AED), Color(0xFF4C1D95),
      photo: 'assets/img/bbq.jpg'),
  Restaurant('برجر هاوس', 'برجر • بطاطس', 4.3, 210, '15-20 د', 8,
      Icons.fastfood_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      photo: 'assets/img/burger.jpg'),
  Restaurant('فطاطري النيل', 'فطير • حلويات', 4.6, 64, '20-30 د', 10,
      Icons.cake_outlined, Color(0xFFEC4899), Color(0xFF9D174D),
      photo: 'assets/img/dessert.jpg'),
  Restaurant('شاورما زمان', 'شاورما • سوري', 4.4, 152, '15-25 د', 9,
      Icons.kebab_dining_outlined, Color(0xFF00B15E), Color(0xFF065F46),
      photo: 'assets/img/sandwich.jpg'),
];

const pizzaMenu = [
  MenuItem('مارجريتا', 'صلصة طماطم • موزاريلا • ريحان', 105,
      Icons.local_pizza_outlined, Color(0xFFFF6B00), Color(0xFFC2410C),
      photo: 'assets/img/pizza.jpg'),
  MenuItem('سوبر سوبريم', 'بيبروني • فلفل • زيتون • مشروم', 140,
      Icons.local_pizza_outlined, Color(0xFF7C3AED), Color(0xFF4C1D95),
      isOffer: true, oldPrice: 160, photo: 'assets/img/pizza2.jpg'),
  MenuItem('تشيكن باربكيو', 'فراخ مشوية • صوص باربكيو • بصل', 120,
      Icons.local_pizza_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1),
      photo: 'assets/img/bbq.jpg'),
  MenuItem('فطير مشكل', 'جبنة • سجق • طماطم • فلفل', 40,
      Icons.cake_outlined, Color(0xFFEC4899), Color(0xFF9D174D),
      photo: 'assets/img/pizza3.jpg'),
  MenuItem('زنجر', 'فراخ مقرمشة • صوص حار • خس', 115,
      Icons.fastfood_outlined, Color(0xFFEAB308), Color(0xFF92400E),
      photo: 'assets/img/burger.jpg'),
  MenuItem('كريسبي', 'فراخ كريسبي • جبنة • مايونيز', 115,
      Icons.fastfood_outlined, Color(0xFF00B15E), Color(0xFF065F46),
      photo: 'assets/img/crispy.jpg'),
];

const marketAds = [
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
  Shop('سوبر ماركت أولاد رجب', 'سوبر ماركت', 4.6, 'مدينة نصر', '0.9 كم', true,
      Icons.shopping_basket_outlined, Color(0xFF00B15E), Color(0xFF065F46)),
  Shop('مخبز الفرن الذهبي', 'مخبوزات', 4.8, 'مصر الجديدة', '1.2 كم', true,
      Icons.bakery_dining_outlined, Color(0xFFB45309), Color(0xFF78350F)),
  Shop('صيدلية النور', 'صيدلية', 4.8, 'الدقي', '0.7 كم', true,
      Icons.local_pharmacy_outlined, Color(0xFF0EA5E9), Color(0xFF0369A1)),
  Shop('تك ستور للموبايلات', 'موبايلات', 4.5, 'المعادي', '2.3 كم', true,
      Icons.smartphone_outlined, Color(0xFF1B2433), Color(0xFF475569)),
  Shop('مطعم كبابجي الأصيل', 'مطاعم', 4.7, 'مدينة نصر', '1.5 كم', true,
      Icons.restaurant_outlined, Color(0xFF7C3AED), Color(0xFF4C1D95)),
  Shop('كافيه روسترو', 'مقاهي', 4.4, 'مصر الجديدة', '1.8 كم', false,
      Icons.local_cafe_outlined, Color(0xFFB45309), Color(0xFF78350F)),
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
  ('عرض جديد: خصم 50%', 'خصم 50% على أول طلب من بيتزا كينج. العرض ساري لحد آخر الأسبوع.', '5 س', Icons.local_offer_outlined, Color(0xFFFF6B00)),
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
