import 'package:flutter/foundation.dart';

String u(String id) => 'https://images.unsplash.com/photo-$id?w=800&q=80';

// ---------------- Models ----------------

class Dish {
  final String name, desc, img;
  final double price;
  final int minutes;
  const Dish(this.name, this.desc, this.img, this.price, this.minutes);
}

class Restaurant {
  final String name, cuisine, img, badge;
  final double rating;
  final int minutes;
  final double deliveryFee;
  final List<Dish> menu;
  const Restaurant({
    required this.name,
    required this.cuisine,
    required this.img,
    required this.badge,
    required this.rating,
    required this.minutes,
    required this.deliveryFee,
    required this.menu,
  });
}

class Product {
  final String name, unit, img, store;
  final double price, oldPrice;
  const Product(this.name, this.unit, this.img, this.store,
      {required this.price, this.oldPrice = 0});
}

class Store {
  final String name, kind, img;
  final double rating;
  final int minutes;
  const Store(this.name, this.kind, this.img, this.rating, this.minutes);
}

class Doctor {
  final String name, spec, img;
  final double rating;
  final int price;
  final bool online;
  const Doctor(this.name, this.spec, this.img, this.rating, this.price,
      this.online);
}

class CartItem {
  final String name, img;
  final double price;
  int qty;
  CartItem(this.name, this.img, this.price, [this.qty = 1]);
}

/// Simple in-memory cart for the UI preview (no backend).
class Cart extends ChangeNotifier {
  Cart._();
  static final Cart instance = Cart._();
  final List<CartItem> items = [];

  int get count => items.fold(0, (s, e) => s + e.qty);
  double get subtotal =>
      items.fold(0, (s, e) => s + e.price * e.qty);
  double get deliveryFee => items.isEmpty ? 0 : 15;
  double get total => subtotal + deliveryFee;

  void add(String name, String img, double price) {
    final i = items.indexWhere((e) => e.name == name);
    if (i >= 0) {
      items[i].qty++;
    } else {
      items.add(CartItem(name, img, price));
    }
    notifyListeners();
  }

  void setQty(String name, int qty) {
    final i = items.indexWhere((e) => e.name == name);
    if (i < 0) return;
    if (qty <= 0) {
      items.removeAt(i);
    } else {
      items[i].qty = qty;
    }
    notifyListeners();
  }

  void clear() {
    items.clear();
    notifyListeners();
  }
}

// ---------------- Mock data ----------------

const userName = 'محمد أحمد';
const userPhone = '0100 123 4567';
const userCity = 'القاهرة — مدينة نصر';

final List<Map<String, String>> banners = [
  {
    'title': 'خصم 30% على أول طلب',
    'sub': 'من أي مطعم — كود: AHLA30',
    'img': u('1607083206968-13611e3d76db'),
  },
  {
    'title': 'توصيل مجاني للصيدلية',
    'sub': 'على طلبات فوق 200 ج.م اليوم',
    'img': u('1587854692152-cbe660dbde88'),
  },
  {
    'title': 'عروض الماركت الأسبوعية',
    'sub': 'خضار وفاكهة طازة كل يوم',
    'img': u('1542838132-92c53300491e'),
  },
];

final List<Map<String, String>> categories = [
  {'label': 'مطاعم', 'icon': 'restaurant'},
  {'label': 'ماركت', 'icon': 'store'},
  {'label': 'صيدلية', 'icon': 'pharmacy'},
  {'label': 'دكاترة', 'icon': 'doctor'},
  {'label': 'عروض', 'icon': 'offer'},
  {'label': 'تتبع طلب', 'icon': 'track'},
];

final List<Restaurant> restaurants = [
  Restaurant(
    name: 'بيت المشويات',
    cuisine: 'مشويات • شرقي',
    img: u('1544025162-d76694265947'),
    badge: 'الأكثر مبيعًا',
    rating: 4.8,
    minutes: 35,
    deliveryFee: 15,
    menu: [
      Dish('مشاوي مشكلة', 'كفتة وشيش طاووق وريش مع أرز', u('1544025162-d76694265947'), 185, 30),
      Dish('شيش طاووق', 'صدور دجاج متبلة مع ثومية', u('1504674900247-0877df9cc836'), 120, 25),
      Dish('كفتة بلدي', 'كفتة على الفحم مع سلطة', u('1546069901-ba9599a7e63c'), 95, 25),
    ],
  ),
  Restaurant(
    name: 'بيتزا روما',
    cuisine: 'بيتزا • إيطالي',
    img: u('1565299624946-b28f40a0ae38'),
    badge: 'خصم 20%',
    rating: 4.6,
    minutes: 30,
    deliveryFee: 10,
    menu: [
      Dish('بيتزا مارجريتا', 'صلصة طماطم وموزاريلا طازة', u('1565299624946-b28f40a0ae38'), 140, 25),
      Dish('بيتزا خضار', 'فلفل وزيتون ومشروم', u('1513104890138-7c749659a591'), 130, 25),
      Dish('بيتزا فراخ', 'فراخ متبلة مع جبنة', u('1504674900247-0877df9cc836'), 155, 30),
    ],
  ),
  Restaurant(
    name: 'برجر هاوس',
    cuisine: 'برجر • أمريكي',
    img: u('1550547660-d9450f859349'),
    badge: 'جديد',
    rating: 4.7,
    minutes: 25,
    deliveryFee: 12,
    menu: [
      Dish('كلاسيك برجر', 'لحم بقري مع جبنة شيدر', u('1550547660-d9450f859349'), 110, 20),
      Dish('تشيكن برجر', 'دجاج مقرمش مع صوص خاص', u('1567620905732-2d1ec7ab7445'), 95, 20),
      Dish('دبل تشيز', 'طبقتين لحم وجبنة مضاعفة', u('1550547660-d9450f859349'), 145, 25),
    ],
  ),
  Restaurant(
    name: 'صحي ولايت',
    cuisine: 'صحي • سلطات',
    img: u('1546069901-ba9599a7e63c'),
    badge: 'صحي',
    rating: 4.9,
    minutes: 20,
    deliveryFee: 8,
    menu: [
      Dish('سلطة سيزار', 'خس وبارميزان وصوص سيزار', u('1546069901-ba9599a7e63c'), 85, 15),
      Dish('بول البروتين', 'كينوا ودجاج وخضار', u('1504674900247-0877df9cc836'), 110, 20),
      Dish('آيس كريم لايت', 'آيس كريم فانيليا طبيعي', u('1563805042-7684c019e1cb'), 45, 10),
    ],
  ),
];

final List<Store> stores = [
  Store('ماركت النور', 'سوبر ماركت', u('1542838132-92c53300491e'), 4.8, 30),
  Store('خضار وفاكهة', 'خضار طازة', u('1542838132-92c53300491e'), 4.7, 25),
  Store('مخبز التنور', 'مخبوزات', u('1567620905732-2d1ec7ab7445'), 4.9, 20),
];

final List<Product> products = [
  Product('طماطم بلدي', '1 كجم', u('1542838132-92c53300491e'), 'ماركت النور', price: 18, oldPrice: 25),
  Product('بيض بلدي', '30 بيضة', u('1504674900247-0877df9cc836'), 'ماركت النور', price: 95, oldPrice: 110),
  Product('جبنة قريش', '500 جم', u('1546069901-ba9599a7e63c'), 'ماركت النور', price: 42),
  Product('عيش بلدي', '5 أرغفة', u('1567620905732-2d1ec7ab7445'), 'مخبز التنور', price: 10),
  Product('آيس كريم فانيليا', '1 لتر', u('1563805042-7684c019e1cb'), 'ماركت النور', price: 65, oldPrice: 80),
  Product('فراخ طازة', '1 كجم', u('1544025162-d76694265947'), 'ماركت النور', price: 120),
];

final List<Doctor> doctors = [
  Doctor('د. أحمد سامي', 'باطنة — استشاري', u('1576091160399-112ba8d25d1d'), 4.9, 200, true),
  Doctor('د. سارة علي', 'أطفال — أخصائية', u('1559757148-5c350d0d3c56'), 4.8, 150, true),
  Doctor('د. عمر خالد', 'جلدية — استشاري', u('1576091160399-112ba8d25d1d'), 4.7, 180, false),
];

final List<Map<String, String>> notifications = [
  {'title': 'طلبك في الطريق', 'body': 'الدليفري استلم طلبك من بيت المشويات وهيوصلك خلال 15 دقيقة.', 'time': 'الآن', 'kind': 'track'},
  {'title': 'خصم 30% ينتهي اليوم', 'body': 'استخدم كود AHLA30 على أول طلب من أي مطعم.', 'time': 'منذ ساعة', 'kind': 'offer'},
  {'title': 'الروشتة جاهزة', 'body': 'صيدلية الشفاء جهزت أدويتك — تقدر تستلمها أو تطلب توصيل.', 'time': 'أمس', 'kind': 'pharmacy'},
  {'title': 'تقييم طلبك', 'body': 'قولنا رأيك في طلبك الأخير من بيتزا روما.', 'time': 'أمس', 'kind': 'rate'},
];

const String whatsappNumber = '201001234567';
