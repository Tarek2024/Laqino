/// Thin client for the Laqino backend. Base URL comes from --dart-define=API_BASE=https://host
/// Auth: POST /api/login returns a Bearer token (30 days). No cookies, no CORS needed on native.
library laqino_api;

import 'dart:convert';
import 'package:http/http.dart' as http;

const String kApiBase = String.fromEnvironment('API_BASE', defaultValue: 'http://10.0.2.2:8000');

/// الاسم المترجَم من السيرفر: `name` (محلول: name_en وإلا name_ar) ثم name_en الخام ثم name_ar.
/// الكود بيستخدمه العميل عشان يترجم الاسم/الرسالة بنفسه بدل الاعتماد على نص واحد.
String apiName(Map j) {
  for (final k in const ['name', 'name_en', 'name_ar']) {
    final v = j[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return '';
}

class ApiError implements Exception {
  final int status;
  /// كود ثابت من السيرفر (bad_request, forbidden, ...) أو null لو مش موجود.
  final String? code;
  /// نص السيرفر العربي زي ما هو.
  final String serverMessage;
  /// جسم الرد كامل لما يكون Map (فيه حقول زيادة زي shop_region_name).
  final Map? data;
  ApiError(this.status, this.serverMessage, [this.code, this.data]);
  /// التطبيق بيحط هنا مترجم الأكواد: في الإنجليزي بنترجم بالـ code، وفي
  /// العربي (أو لو الكود مش معروف) بنرجّع نص السيرفر زي ما هو.
  static String Function(int status, String? code, String ar)? localizer;
  String get message => localizer?.call(status, code, serverMessage) ?? serverMessage;
  /// المحتوى (دكتور/معمل/صيدلية/إعلان) برّه نطاق الطالب: السيرفر بيرد 403 بكود OUT_OF_REGION.
  /// الشاشات بتعرض [message] زي ما هو («المحتوى ده مش في منطقتك») بدل خطأ خام.
  bool get isOutOfRegion => code == 'OUT_OF_REGION';
  @override
  String toString() => 'ApiError($status${code == null ? '' : '/$code'}): $serverMessage';
}

/// اسم الكيان: السيرفر بيرجّع name (متحلّل)، name_en و name_ar.
String _nm(Map j) {
  for (final k in const ['name', 'name_en', 'name_ar']) {
    final v = j[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return '';
}

/// الاسم المعروض وقت الرسم حسب لغة الواجهة الحالية ([LaqinoApi.lang]).
///
/// القاعدة (10 ديسمبر 2026): العربي هو الأصل، فأي اسم ناقص ترجمته يفضل عربي — مش إنجليزي.
/// في وضع الإنجليزي بنعرض الإنجليزي لو موجود، وإلا العربي. ولو الاتنين فاضيين بنرجع [fallback]
/// (اللي السيرفر بعته في name) عشان الردود القديمة تفضل شغالة زي ما هي.
String _pickName(String? ar, String? en, [String fallback = '']) {
  final a = (ar ?? '').trim(), e = (en ?? '').trim();
  if (LaqinoApi.lang == 'en') return e.isNotEmpty ? e : (a.isNotEmpty ? a : fallback);
  return a.isNotEmpty ? a : (e.isNotEmpty ? e : fallback);
}

/// يحوّل قيمة JSON لنص نضيف أو null (الفاضي = مفيش ترجمة).
String? _txt(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

class Shop {
  final int id;
  final String address;
  final bool isOpen;
  final int itemCount;
  final int? logoFileId, coverFileId;
  final int typeId;
  /// المحل جاي من محافظة تانية (out_of_region) واسمها — للشارة في الواجهة.
  final bool outOfRegion;
  final String? outOfRegionName;

  /// الاسم/النوع/المنطقة بلغتيهم زي ما السيرفر بعتهم (10 ديسمبر 2026).
  final String? nameAr, nameEn, typeNameAr, typeNameEn, regionNameAr, regionNameEn;
  final String _name, _typeName, _regionName;   // اللي السيرفر بعته في name (للتوافق مع الردود القديمة)

  Shop(this.id, String name, String typeName, String regionName, this.address, this.isOpen, this.itemCount, this.logoFileId, this.coverFileId,
      {this.typeId = 0, this.outOfRegion = false, this.outOfRegionName,
      this.nameAr, this.nameEn, this.typeNameAr, this.typeNameEn, this.regionNameAr, this.regionNameEn})
      : _name = name, _typeName = typeName, _regionName = regionName;

  /// الاسم المعروض: بيتحسب وقت الرسم من اللغتين، فتغيير اللغة يعيد رسم الشاشة من نفس البيانات
  /// من غير أي طلب سيرفر. الناقص ترجمته يفضل عربي.
  String get name => _pickName(nameAr, nameEn, _name);
  String get typeName => _pickName(typeNameAr, typeNameEn, _typeName);
  String get regionName => _pickName(regionNameAr, regionNameEn, _regionName);

  factory Shop.fromJson(Map j) => Shop(j['id'], _nm(j), j['type_name'] ?? '', j['region_name'] ?? '', j['address'] ?? '',
      j['is_open'] == true, j['item_count'] ?? 0, j['logo_file_id'], j['cover_file_id'], typeId: (j['type_id'] as num?)?.toInt() ?? 0,
      outOfRegion: j['out_of_region'] == true || j['out_of_region'] == 1,
      outOfRegionName: j['region_name'] == null ? null : '${j['region_name']}',
      nameAr: _txt(j['name_ar']), nameEn: _txt(j['name_en']),
      typeNameAr: _txt(j['type_name_ar']), typeNameEn: _txt(j['type_name_en']),
      regionNameAr: _txt(j['region_name_ar']), regionNameEn: _txt(j['region_name_en']));
}

/// مجموعة اختيارات صنف (main: shop_item_options): kind = variant (إلزامي: مقاس...) أو addon (إضافات).
class OptGroup {
  final String name, kind;
  final bool required;
  final List<OptValue> values;
  OptGroup(this.name, this.kind, this.required, this.values);
  factory OptGroup.fromJson(Map j) => OptGroup(_nm(j), j['kind'] ?? 'variant', j['required'] == true,
      [for (final v in (j['values'] ?? [])) OptValue(v['id'], _nm(v as Map), ((v['price_delta'] ?? 0) as num).toDouble())]);
}

class OptValue {
  final int id;
  final String name;
  final double delta;
  OptValue(this.id, this.name, this.delta);
}

/// قسم منيو داخل المحل (GET /shops/<id>/menu → categories).
class MenuCategory {
  final int id;
  final String nameAr;
  final String? nameEn;
  final int sort;
  MenuCategory(this.id, this.nameAr, this.nameEn, this.sort);
  factory MenuCategory.fromJson(Map j) => MenuCategory(
      (j['id'] as num).toInt(),
      '${j['name_ar'] ?? ''}',
      j['name_en'] as String?,
      (j['sort'] as num?)?.toInt() ?? 0);
  /// الاسم المعروض وقت الرسم من اللغتين (الناقص ترجمته يفضل عربي).
  String get name => _pickName(nameAr, nameEn);
}

/// رد المنيو كامل: الأقسام + الأصناف + الإجمالي.
class MenuPage {
  final List<MenuCategory> categories;
  final List<MenuItem> items;
  final int total;
  final bool hasMore;
  MenuPage(
      {required this.categories,
      required this.items,
      required this.total,
      required this.hasMore});
}

class MenuItem {
  final int id;
  final String description;
  final String _name;
  /// الاسم المعروض وقت الرسم من اللغتين (الإنجليزي في وضع الإنجليزي لو موجود، والناقص ترجمته يفضل عربي).
  String get name => _pickName(nameAr, nameEn, _name);
  final double price;
  final List<int> imageIds;
  final List<OptGroup> groups;
  /// قسم المنيو اللي الصنف تابع له (0 = السيرفر مبعتهوش).
  final int categoryId;
  /// الاسم الإنجليزي (ممكن يكون null) — البحث بيشتغل عربي وإنجليزي.
  final String? nameEn;
  /// الاسم العربي الخام زي ما السيرفر بعته (للبحث العربي).
  final String? nameAr;
  MenuItem(this.id, String name, this.description, this.price, this.imageIds,
      {this.groups = const [],
      this.categoryId = 0,
      this.nameEn,
      this.nameAr}) : _name = name;
  factory MenuItem.fromJson(Map j) => MenuItem(j['id'], _nm(j), j['description'] ?? '', (j['price'] as num).toDouble(),
      [for (final x in (j['image_ids'] ?? [])) x as int],
      groups: [for (final g in (j['options'] ?? [])) OptGroup.fromJson(g as Map)],
      categoryId: (j['category_id'] as num?)?.toInt() ?? 0,
      nameEn: (j['name_en'] as String?)?.trim().isEmpty == true
          ? null
          : j['name_en'] as String?,
      nameAr: (j['name_ar'] as String?)?.trim().isEmpty == true
          ? null
          : j['name_ar'] as String?);
}

class CartLine {
  final int id, qty;
  final String name;
  final double price;
  CartLine(this.id, this.name, this.price, this.qty);
}

class CartShop {
  final int shopId;
  final String name;
  final bool isOpen, orderable;
  final double subtotal;
  final List<CartLine> lines;
  CartShop(this.shopId, this.name, this.isOpen, this.orderable, this.subtotal, this.lines);
}

/// سطر منتج صيدلية في سلة السيرفر (cart_products): العرض وسعره الحالي.
class CartPharmacyLine {
  final int offerId;
  final String title;
  final int qty;
  final double price;
  final bool unavailable;
  final String? problem;
  CartPharmacyLine(this.offerId, this.title, this.qty, this.price,
      this.unavailable, this.problem);
  factory CartPharmacyLine.fromJson(Map j) => CartPharmacyLine(
      (j['offer_id'] as num?)?.toInt() ?? 0,
      '${j['title'] ?? ''}',
      (j['qty'] as num?)?.toInt() ?? 0,
      (j['price'] as num? ?? 0).toDouble(),
      j['unavailable'] == true,
      j['problem'] is String ? j['problem'] as String : null);
}

/// محطة صيدلية واحدة في سلة السيرفر: منتجاتها وحالتها.
class CartPharmacyGroup {
  final int providerId;
  final String name;
  final bool orderable;
  final List<CartPharmacyLine> lines;
  CartPharmacyGroup(this.providerId, this.name, this.orderable, this.lines);
  factory CartPharmacyGroup.fromJson(Map j) => CartPharmacyGroup(
      (j['provider_id'] as num?)?.toInt() ?? 0,
      '${j['pharmacy_name'] ?? ''}',
      j['orderable'] == true,
      [
        for (final l in (j['lines'] as List? ?? const []))
          if (l is Map) CartPharmacyLine.fromJson(l)
      ]);
}

class Cart {
  final bool enabled;
  final int maxStops;
  final double itemsTotal;
  final double? referenceFee; // reference only: the real fare is proposed by the courier
  final List<CartShop> shops;
  /// ردود الصيدليات في نفس السلة (cart_rx): كل رد = محطة صيدلية في نفس الطلب.
  final List<Map> rxReplies;
  /// سلة الروشتات مفتوحة على السيرفر؟ السيرفر بيبعت مفتاح rx_replies بس لما
  /// الميزة مفعّلة، فغياب المفتاح معناه إنها مقفولة — الشاشات بتخفي زراير
  /// الإضافة للسلة بدل ما تفشل بـ404 من غير سبب واضح.
  final bool rxEnabled;
  /// سطور منتجات الصيدليات المحفوظة على السيرفر (مفتاح pharmacy_products في
  /// GET /api/cart). التطبيق بيحفظ سطور الصيدلية محليًا كمان، فالسطور اللي
  /// بتوصل من الويب أو من جهاز تاني كانت بتتمسح بصمت مع clearCart قبل الطلب.
  final List<CartPharmacyGroup> pharmacyProducts;
  Cart(this.enabled, this.maxStops, this.itemsTotal, this.referenceFee, this.shops,
      [this.rxReplies = const [], this.rxEnabled = false, this.pharmacyProducts = const []]);
  factory Cart.fromJson(Map j) => Cart(j['enabled'] == true, j['max_stops'] ?? 3, (j['items_total'] as num? ?? 0).toDouble(),
      (j['reference_fee'] as num?)?.toDouble(), [
        for (final s in (j['shops'] ?? []))
          CartShop(s['shop_id'], s['shop_name'], s['is_open'] == true, s['orderable'] == true, (s['subtotal'] as num).toDouble(), [
            for (final l in s['lines']) CartLine(l['id'], l['name'], (l['price'] as num).toDouble(), l['qty'])
          ])
      ], [for (final r in (j['rx_replies'] ?? [])) (r as Map)], j.containsKey('rx_replies'),
      [for (final g in (j['pharmacy_products'] ?? [])) if (g is Map) CartPharmacyGroup.fromJson(g)]);
}

class CartStop {
  final int id, seq, shopId; // shopId = 0 على محطة الصيدلية (مفيش محل)
  final String shopName, stopStatus; // new, accepted, ready, picked, rejected
  final String? rejectReason;
  /// 'shop' أو 'pharmacy' — السيرفر بيضيف محطات الصيدليات في نفس الطلب.
  final String stopType;
  final double itemsTotal;
  final int? prescriptionId;
  CartStop(this.id, this.seq, this.shopId, this.shopName, this.stopStatus, this.rejectReason,
      {this.stopType = 'shop', this.itemsTotal = 0, this.prescriptionId});
  bool get isPharmacy => stopType == 'pharmacy';
  String get label => isPharmacy ? 'صيدلية $shopName' : shopName;
}

class CartOrder {
  final int id;
  final String status, fareStatus; // status: searching, ... ; fareStatus: none, proposed, approved
  final double? fee, referenceFee;
  final double itemsTotal;
  final String? dropoffText, deliveryCode;
  final int createdAt; // epoch seconds (stops are created with the order)
  final String? courierName, courierPhone; // set once a courier is assigned
  final List<CartStop> stops;
  // قرار المالك 6:18م: طلب السلة يتصرف زي الطلب العادي — رقم المندوب للتقييم/البروفايل،
  // rated (اتقيّم ولا لأ)، والإجمالي.
  final int? courierId;
  final bool rated;
  final double? grandTotal;
  /// قاومة العميل على أجرة المندوب — بتيجي في الطلب بس وهي معلّقة:
  /// counter {amount, expires_at}. بعد ما المندوب يرد بتروح من الردّ.
  final num? counterAmount;
  final int? counterExpiresAt;
  CartOrder(this.id, this.status, this.fareStatus, this.fee, this.referenceFee, this.itemsTotal, this.dropoffText, this.deliveryCode, this.createdAt, this.courierName, this.courierPhone, this.stops,
      {this.courierId, this.rated = false, this.grandTotal, this.counterAmount, this.counterExpiresAt});
  factory CartOrder.fromJson(Map j) => CartOrder(j['id'], j['status'], j['fare_status'] ?? 'none', (j['fee'] as num?)?.toDouble(),
      (j['reference_fee'] as num?)?.toDouble(), (j['items_total'] as num? ?? 0).toDouble(), j['dropoff_text'], j['delivery_code'],
      j['created_at'] ?? 0, j['courier']?['name'], j['courier']?['phone'], [
        for (final s in (j['stops'] ?? []))
          CartStop(s['id'], s['seq'], (s['shop_id'] as num?)?.toInt() ?? 0, s['shop_name'] ?? '',
              s['stop_status'], s['reject_reason'],
              stopType: '${s['stop_type'] ?? 'shop'}',
              itemsTotal: (s['items_total'] as num? ?? 0).toDouble(),
              prescriptionId: (s['prescription_id'] as num?)?.toInt())
      ],
      counterAmount: j['counter'] is Map ? (j['counter'] as Map)['amount'] as num? : null,
      counterExpiresAt: j['counter'] is Map ? ((j['counter'] as Map)['expires_at'] as num?)?.toInt() : null,
      courierId: (j['courier_id'] as num?)?.toInt(),
      // السيرفر بيرجع rated كـ true/false أو 0/1 حسب المسار.
      rated: j['rated'] == true || j['rated'] == 1,
      grandTotal: (j['grand_total'] as num?)?.toDouble());
}

class Category {
  final int id;
  final int? parentId;
  final String section, name;
  Category(this.id, this.parentId, this.section, this.name);
  factory Category.fromJson(Map j) => Category(j['id'], j['parent_id'], j['section'] ?? '', _nm(j));
}

class Listing {
  final int id, categoryId, regionId;
  final String title, description, seller;
  final double? price;
  final List<int> imageIds;
  // المرحلة 30: إعلان مميز (featured_until لسه ساري على السيرفر) —
  // يرجع في قائمة وتفاصيل /listings.
  final bool featured;
  /// العنصر جاي من محافظة تانية (منطقة الأب) مش من منطقة العميل، واسمها.
  /// نسخة سيرفر قديمة مش بتبعتهم → false / null والشارة ما تظهرش.
  final bool outOfRegion;
  final String? regionName;
  Listing(this.id, this.title, this.description, this.price, this.categoryId, this.regionId, this.seller, this.imageIds, {this.featured = false, this.outOfRegion = false, this.regionName});
  factory Listing.fromJson(Map j) => Listing(j['id'], j['title'] ?? '', j['description'] ?? '', (j['price'] as num?)?.toDouble(),
      j['category_id'], j['region_id'], j['seller'] ?? '', [for (final x in (j['images'] ?? [])) x as int],
      featured: j['featured'] == true || j['featured'] == 1,
      outOfRegion: j['out_of_region'] == true || j['out_of_region'] == 1,
      regionName: j['region_name'] == null ? null : '${j['region_name']}');
}

class RxOffer {
  final int providerId;
  final String pharmacy, status;
  final double? price;
  final String note;
  final int updatedAt;
  final int? deliveryOrderId;
  RxOffer(this.providerId, this.pharmacy, this.status, this.price, this.note, this.updatedAt, this.deliveryOrderId);
  factory RxOffer.fromJson(Map j) => RxOffer(j['provider_id'], j['pharmacy'] ?? '', j['status'] ?? '',
      (j['price'] as num?)?.toDouble(), j['note'] ?? '', j['updated_at'] ?? 0, j['delivery_order_id']);
}

class Prescription {
  final int id;
  final String kind, status, note, stage, aggregateStatus;
  final int createdAt;
  final List<int> imageIds;
  final List<RxOffer> offers; // admin-approved pharmacy replies only (what the customer may see)
  Prescription(this.id, this.kind, this.status, this.note, this.createdAt, this.stage, this.aggregateStatus, this.imageIds, this.offers);
  factory Prescription.fromJson(Map j) => Prescription(j['id'], j['kind'] ?? 'rx', j['status'] ?? '', j['note'] ?? '',
      j['created_at'] ?? 0, j['stage'] ?? '', j['aggregate_status'] ?? '',
      [for (final x in (j['images'] ?? [])) x as int],
      [for (final x in (j['responses'] ?? [])) RxOffer.fromJson(x)]);
}

/// فشل نداء واحد للسيرفر — بيتسجل في لوج الأسباب بتاع التطبيق
/// (code + endpoint + الحالة). status = 0 معناها مفيش رد خالص (شبكة/مهلة).
class ApiFailure {
  final String method;
  final String path;
  final int status;
  final String? code;
  final String message;
  const ApiFailure(
      {required this.method,
      required this.path,
      required this.status,
      this.code,
      required this.message});
  Map<String, dynamic> toJson() => {
        'method': method,
        'path': path,
        'status': status,
        if (code != null) 'code': code,
        'message': message,
      };
}

/// رد السيرفر مع هيدرز الرد (محتاجة للدليل: X-Total-Count/X-Has-More).
class _Res {
  final dynamic data;
  final Map<String, String> headers;
  const _Res(this.data, this.headers);
}

class LaqinoApi {
  /// لغة الواجهة الحالية ('ar' أو 'en')، بتتبعت هيدر X-Lang مع كل طلب.
  /// مصدرها الوحيد AppSettings في التطبيق (i18n.dart).
  static String? lang;

  /// المنطقة الحالية (اختيار الزائر أو منطقة الحساب) — بتتبعت هيدر X-Region-Id مع
  /// كل طلب. السيرفر بيستخدمها للزائر عشان يحدد نطاق المحلات/السوق/الصيدليات/الأطباء/
  /// المعامل؛ ولو مفيش منطقة بيرد 403 REGION_REQUIRED بدل ما يفتح محتوى كل مصر.
  /// مصدرها الوحيد LiveModel في التطبيق (live.dart:_syncRegionHeader).
  static int? regionId;
  final String base;
  final http.Client _c;
  String? token;
  /// بيتنده على كل فشل (رد غير 2xx أو انقطاع شبكة) قبل ما الاستثناء يطلع
  /// للشاشة. التطبيق بيوصّله بلوج الأسباب؛ وممنوع يرمي استثناء.
  void Function(ApiFailure)? onFailure;
  /// بيتنده لما السيرفر يرد 401 على نداء محمي: الجلسة اتلغت أو التوكن انتهى.
  /// التطبيق بيوصّله بمسار «خروج + رجوع لشاشة الدخول». قبل كده ماكانش فيه أي
  /// استقبال عام، فالمستخدم كان بيفضل على التابات بلا جلسة لحد ما يعمل حاجة
  /// بنفسه (3 شاشات بس كانت بتمسك 401 لوحدها). ممنوع يرمي استثناء.
  ///
  /// [failedToken] = التوكن اللي الطلب ده اتبنى بيه. المستمع لازم يتأكد إنه
  /// نفس التوكن الحالي قبل ما يعمل خروج: رد 401 متأخر من طلب بتوكن جلسة قديمة
  /// (أو من وضع الضيف بلا توكن) مش معناه إن الجلسة الحالية انتهت — من غيره طلب
  /// واحد قديم بيطرد المستخدم اللي لسه داخل ويصفّر سلته.
  void Function(String? failedToken)? onUnauthorized;
  LaqinoApi({String? base, http.Client? client, this.token})
      : base = (base ?? kApiBase).replaceFirst(RegExp(r'/+$'), ''),
        _c = client ?? http.Client();

  /// آخر رد من دليل الأطباء/المعامل: إجمالي العناصر، وفيه صفحة زيادة؟
  /// من هيدرز X-Total-Count و X-Has-More بتاعة السيرفر. الفيكات في التستات
  /// ما بتملاهاش، فالقيمة الافتراضية «مفيش صفحة زيادة» — وده المطلوب هناك.
  int? lastDirectoryTotal;
  bool lastDirectoryHasMore = false;

  void _readDirectoryHeaders(Map<String, String> h) {
    final t = h['x-total-count'];
    lastDirectoryTotal = t == null ? null : int.tryParse(t);
    final m = h['x-has-more'];
    lastDirectoryHasMore = m == '1' || m == 'true';
  }

  Future<dynamic> _call(String method, String path,
          [Map? body, Map<String, String>? headers]) async =>
      (await _callRes(method, path, body, headers)).data;

  Future<_Res> _callRes(String method, String path,
      [Map? body, Map<String, String>? headers]) async {
    final req = http.Request(method, Uri.parse('$base/api$path'));
    req.headers['Content-Type'] = 'application/json';
    if (headers != null) headers.forEach((k, v) => req.headers[k] = v);
    // التوكن اللي الطلب ده اتبنى بيه: لو الرد 401 بعد ما الجلسة اتغيرت،
    // المستمع بيعرف إن الـ401 من جلسة قديمة مش من الجلسة الحالية.
    final usedTok = token;
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    // لغة الواجهة مع كل طلب: السيرفر بيختار اسم التخصص/المنطقة على حسبها
    // (اختيار الاسم بس، مفيش تغيير في الداتا ولا في شكل الرد).
    if (lang != null) req.headers['X-Lang'] = lang!;
    // منطقة الطالب: بوابة النطاق على السيرفر (الزائر ما يشوفش غير منطقته)
    if (regionId != null) req.headers['X-Region-Id'] = '$regionId';
    if (body != null) req.body = jsonEncode(body);
    http.StreamedResponse streamed;
    try {
      streamed = await _c.send(req).timeout(const Duration(seconds: 20));
    } catch (e) {
      _reportFailure(ApiFailure(
          method: method,
          path: path,
          status: 0,
          code: 'NETWORK_UNREACHABLE',
          message: 'تعذّر الاتصال بالسيرفر'));
      // الاستثناء الأصلي (TimeoutException / ClientException / SocketException)
      // بيتحوّل لـApiError، زي قراءة الجسم تحت بالظبط. قبل كده كان بيطلع زي ما
      // هو، وكل مكان بيمسك `on api.ApiError` بس ما كانش بيعرض أي رسالة.
      throw ApiError(0, 'تعذّر الاتصال بالسيرفر', 'NETWORK_UNREACHABLE');
    }
    // قراءة الجسم كمان ليها timeout: الـtimeout اللي فوق بيغطي وصول الهيدرز
    // بس، ولو الاتصال وقف وسط الجسم الـFuture بيفضل معلّق للأبد (شاشة تحميل
    // أبدية، مفيش خطأ، مفيش إعادة محاولة). لوج 7 ديسمبر: Remote end closed.
    final http.Response res;
    try {
      res = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 20));
    } catch (e) {
      _reportFailure(ApiFailure(
          method: method,
          path: path,
          status: 0,
          code: 'NETWORK_UNREACHABLE',
          message: 'تعذّر الاتصال بالسيرفر'));
      throw ApiError(0, 'تعذّر الاتصال بالسيرفر', 'NETWORK_UNREACHABLE');
    }
    final text = utf8.decode(res.bodyBytes);
    final data = text.isEmpty ? null : jsonDecode(text);
    if (res.statusCode >= 300) {
      final code = data is Map && data['code'] is String ? data['code'] as String : null;
      final msg = data is Map && data['error'] != null ? '${data['error']}' : 'خطأ ${res.statusCode}';
      _reportFailure(ApiFailure(
          method: method, path: path, status: res.statusCode, code: code, message: msg));
      if (res.statusCode == 401) _reportUnauthorized(path, usedTok);
      throw ApiError(res.statusCode, msg, code, data is Map ? data : null);
    }
    return _Res(data, res.headers);
  }

  /// مسارات الدخول والتسجيل واستعادة كلمة السر: 401 منها معناه «البيانات غلط»
  /// مش «الجلسة انتهت»، فممنوع يشغّل خروج المستخدم اللي داخل.
  static const _kPublicPaths = <String>{
    '/login',
    '/register',
    '/verify/start',
    '/verify/status',
    '/password/reset',
  };

  void _reportUnauthorized(String path, String? failedToken) {
    if (_kPublicPaths.contains(path)) return;
    try {
      onUnauthorized?.call(failedToken);
    } catch (_) {}
  }

  /// اللوج ما يوقفش الطلب: أي استثناء من المستمع بيتاكل.
  void _reportFailure(ApiFailure f) {
    try {
      onFailure?.call(f);
    } catch (_) {}
  }

  /// Escape hatch for test tooling (play courier/shop on a test server). Not for app screens.
  Future<dynamic> raw(String method, String path,
          [Map? body, Map<String, String>? headers]) =>
      _call(method, path, body, headers);

  /// هيدر Idempotency-Key (8-96 حرف) لما العملية محتاجة منع تكرار.
  Map<String, String>? _idem(String? key) =>
      key == null || key.isEmpty ? null : {'Idempotency-Key': key};

  // ---- auth / profile
  Future<Map> login(String phone, String password) async {
    final r = await _call('POST', '/login', {'phone': phone, 'password': password});
    token = r['token'];
    return r;
  }
  Future<Map> register(String phone, String name, String password) => _call('POST', '/register', {'phone': phone, 'name': name, 'password': password}).then((r) => r as Map);
  // ---- WhatsApp verification + password reset (server.py: /verify/start, /verify/status, /password/reset)
  /// purpose: 'register' | 'reset'. Returns {code, wa_number, wa_link, expires_in}.
  Future<Map> verifyStart(String phone, String purpose) => _call('POST', '/verify/start', {'phone': phone, 'purpose': purpose}).then((r) => r as Map);
  Future<bool> verifyStatus(String phone, String purpose) async => ((await _call('POST', '/verify/status', {'phone': phone, 'purpose': purpose})) as Map)['verified'] == true;
  /// Self-service reset after WhatsApp proof (purpose 'reset' verified).
  Future<void> resetPasswordWa(String phone, String newPassword) => _call('POST', '/password/reset', {'phone': phone, 'wa': true, 'new_password': newPassword});
  /// Reset with the 8-digit one-time code issued by the admin.
  Future<void> resetPasswordCode(String phone, String code, String newPassword) => _call('POST', '/password/reset', {'phone': phone, 'code': code, 'new_password': newPassword});
  Future<Map> me() => _call('GET', '/me').then((r) => r as Map);
  // ---- directory (server.py): public GET lists, contact needs login
  String _directoryPath(String kind, String q, int? regionId, int? limit, int offset) =>
      '/$kind?q=${Uri.encodeQueryComponent(q)}'
      '${regionId != null ? '&region_id=$regionId' : ''}'
      '${limit != null ? '&limit=$limit' : ''}'
      '${offset > 0 ? '&offset=$offset' : ''}';

  Future<List> doctors({String q = '', int? regionId}) async {
    final r = await _callRes('GET', _directoryPath('doctors', q, regionId, null, 0));
    _readDirectoryHeaders(r.headers);
    return r.data as List;
  }

  Future<List> labs({String q = '', int? regionId}) async {
    final r = await _callRes('GET', _directoryPath('labs', q, regionId, null, 0));
    _readDirectoryHeaders(r.headers);
    return r.data as List;
  }

  /// الصفحة اللي بعدها من دليل (doctors|labs) لزرار «شوف المزيد»: offset صريح،
  /// وبيحدّث lastDirectoryHasMore/lastDirectoryTotal من هيدرز الرد.
  Future<List> directoryPage(String kind,
      {String q = '', int? regionId, int offset = 0, int limit = 100}) async {
    final r = await _callRes('GET', _directoryPath(kind, q, regionId, limit, offset));
    _readDirectoryHeaders(r.headers);
    return r.data as List;
  }
  /// kind: doctors | labs | services -> {phone, whatsapp, name_ar}
  Future<Map> directoryContact(String kind, int id) async => (await _call('GET', '/$kind/$id/contact')) as Map;
  /// تفاصيل طبيب/معمل/خدمة منشورة (main: GET /api/<kind>/<id>).
  Future<Map> directoryDetail(String kind, int id) async => (await _call('GET', '/$kind/$id')) as Map;
  /// صورة الطبيب/المعمل (public للكائن المنشور؛ v من السيرفر لكسر الكاش).
  String directoryPhotoUrl(String kind, int id, String photoUrl) =>
      photoUrl.startsWith('http') ? photoUrl : '$base$photoUrl';
  Future<void> changePassword(String oldPassword, String newPassword) => _call('POST', '/me/password', {'old_password': oldPassword, 'new_password': newPassword});
  Future<void> deleteAccount(String password) async { await _call('POST', '/me/delete', {'password': password}); token = null; }
  Future<void> rateDeliveryOrder(int id, int stars, {String comment = ''}) => _call('POST', '/delivery/orders/$id/rate', {'stars': stars, 'comment': comment});
  Future<void> retryDeliverySearch(int id) => _call('POST', '/delivery/orders/$id/retry', {});
  Future<void> listingFavorite(int id, bool on) => _call('POST', '/listings/$id/favorite', {'on': on});
  Future<List> myFavorites() async => (await _call('GET', '/my/favorites')) as List;
  /// reason: spam | scam | prohibited | wrong_info | sold | other
  Future<void> listingReport(int id, String reason, {String details = ''}) => _call('POST', '/listings/$id/report', {'reason': reason, 'details': details});
  /// البحث الشامل: {medicines, pharmacies, listings, specialties, service_types, products, needs_region}
  Future<Map> globalSearch(String q, {int? regionId}) async => (await _call('GET', '/search?q=${Uri.encodeQueryComponent(q)}${regionId != null ? '&region_id=$regionId' : ''}')) as Map;
  // ---- استفسار عن دوا (العميل): كل صيدلية في منطقتك ترد بالسعر
  /// بحث توافر دوا (main: GET /api/medical/search): الصيدليات اللي أكدت التوافر حديثًا فقط.
  Future<List> medicalSearch(String q, {int? regionId}) async =>
      (await _call('GET', '/medical/search?q=${Uri.encodeQueryComponent(q)}&region_id=${regionId ?? 0}')) as List;
  Future<Map> createMedicineInquiry(String medicineName, int regionId, {String note = ''}) async => (await _call('POST', '/medical/inquiries', {'medicine_name': medicineName, 'region_id': regionId, 'note': note})) as Map;
  Future<List> myMedicineInquiries() async => (await _call('GET', '/medical/inquiries')) as List;
  Future<void> cancelMedicineInquiry(int id) => _call('POST', '/medical/inquiries/$id/cancel', {});
  Future<void> fcmRegister(String token) async { await _call('POST', '/fcm/register', {'token': token}); }
  Future<void> fcmUnregister(String token) async { await _call('POST', '/fcm/unregister', {'token': token}); }
  Future<void> logout() async { await _call('POST', '/logout'); token = null; }

  // ---- join requests (role applications) — mirrors the main app's حسابي flows
  /// Upload one JPG/PNG image (base64, <= 4 MB after client-side shrink). Returns the file id.
  Future<int> uploadFileBase64(String dataB64) async {
    final r = await _call('POST', '/files', {'data': dataB64});
    final id = r is Map ? (r['id'] as num?)?.toInt() : null;
    // رد غير متوقع: رسالة واضحة بدل ما يطلع كأنه مشكلة اتصال.
    if (id == null) throw ApiError(500, 'رد السيرفر مش مفهوم بعد رفع الصورة — جرّب تاني');
    return id;
  }

  /// Courier application. id_front/id_back required; selfie optional.
  Future<Map> courierApply({required int regionId, required int idFrontFileId, required int idBackFileId, int? selfieFileId, String? vehicleType}) =>
      _call('POST', '/couriers/apply', {
        'region_id': regionId,
        'id_front_file_id': idFrontFileId,
        'id_back_file_id': idBackFileId,
        if (selfieFileId != null) 'selfie_file_id': selfieFileId,
        if (vehicleType != null) 'vehicle_type': vehicleType,
      }).then((r) => r as Map);

  /// Active vehicle types for the courier application dropdown (motorcycle default).
  Future<List> vehicleTypes() async => (await _call('GET', '/vehicle-types')) as List;

  // ---- سوق الصيدليات (الرواكد): بيع بخصم بين الصيدليات المعتمدة فقط ----
  /// السوق: {items, total}. بحث اختياري بـ q.
  Future<Map> exchangeBoard({String? q, int? regionId}) async => (await _call('GET',
      '/provider/exchange?limit=50${q != null && q.isNotEmpty ? '&q=${Uri.encodeQueryComponent(q)}' : ''}${regionId != null ? '&region_id=$regionId' : ''}')) as Map;

  /// إعلاناتي (أي حالة غير محذوفة؛ المشتري يظهر بعد الحجز في buyer).
  Future<List> exchangeMine() async => (await _call('GET', '/provider/exchange/mine')) as List;

  /// حجوزاتي (reserved/sold؛ بيانات البائع في seller).
  Future<List> exchangeReservations() async =>
      (await _call('GET', '/provider/exchange/reservations')) as List;

  /// نشر إعلان: title, details, qty, expiry_date (YYYY-MM-DD), orig_price, price, image_file_ids.
  Future<Map> exchangeCreate(Map<String, dynamic> body) async =>
      (await _call('POST', '/provider/exchange', body)) as Map;

  /// edit/delete/reserve/release/sold/report. report يحتاج reason.
  Future<Map> exchangeAct(int id, String action, {String? reason}) async =>
      (await _call('POST', '/provider/exchange/$id/$action',
          {if (reason != null) 'reason': reason})) as Map;

  /// رفع صورة لسوق الصيدليات/الإعلانات (تُحفظ في market_files — سقف مستقل عن /files).
  /// exchange._check_images يرفض أي صورة مش في market_files.
  Future<int> uploadMarketImageBase64(String dataB64) async =>
      (await _call('POST', '/listings/images', {'data': dataB64}) as Map)['id'] as int;

  /// a15-live — إنشاء إعلان سوق: POST /api/listings. الصور لازم تترفع
  /// الأول بـ uploadMarketImageBase64 (سوق/إعلانات) وإلا السيرفر يرفضها.
  /// contact_mode واحدة من chat/phone/both (chat.MODES). يرجع {id, status, images}.
  /// السعر حقل تصنيف إجباري (category_fields key=price type=price) —
  /// يروح جوه fields مش كبراميتر لوحده. تصنيفات فيها حقول إجبارية
  /// تانية (زي سيارات: الماركة/السنة) هيرفضها السيرفر برسالة واضحة
  /// لحد ما الفورم يعرض الحقول الديناميكية.
  Future<Map> createListing({
    required int categoryId,
    required int regionId,
    required String title,
    required int price,
    String? description,
    String contactMode = 'both',
    List<int> imageFileIds = const [],
    Map<String, dynamic> extraFields = const {},
  }) async =>
      (await _call('POST', '/listings', {
        'category_id': categoryId,
        'region_id': regionId,
        'title': title,
        'price': price,
        'fields': {...extraFields, 'price': price},
        if (description != null && description.isNotEmpty)
          'description': description,
        'contact_mode': contactMode,
        if (imageFileIds.isNotEmpty) 'image_file_ids': imageFileIds,
      })) as Map;

  /// صورة إعلان (تحتاج Authorization header — جلب بـ Image.network + token).
  String exchangeImageUrl(int dealId, int fileId) =>
      '$base/api/provider/exchange/$dealId/images/$fileId';

  /// Pharmacy application: display name + active region (+ optional address).
  /// a12: reveal a listing seller's phone (rate-limited on the server,
  /// 30 reveals/hour): returns {seller, phone}.
  /// main: GET /listings/<id> (تفاصيل: عام للمنشور، ولصاحبه بأي حالة غير محذوف).
  Future<Map> listingDetail(int id) async => (await _call('GET', '/listings/$id')) as Map;
  /// main: GET /my/listings — إعلاناتي بكل الحالات (pending/approved/rejected/hidden).
  Future<List> myListings() async => (await _call('GET', '/my/listings')) as List;
  /// main: POST /listings/<id>/edit — أي تعديل بيرجّع الإعلان للمراجعة.
  Future<Map> listingEdit(int id, Map<String, dynamic> body) async => (await _call('POST', '/listings/$id/edit', body)) as Map;
  /// main: POST /listings/<id>/delete.
  Future<void> listingDelete(int id) => _call('POST', '/listings/$id/delete', {});
  /// main: POST /listings/<id>/contact-mode — mode: chat | phone | both.
  Future<void> listingContactMode(int id, String mode) => _call('POST', '/listings/$id/contact-mode', {'mode': mode});
  Future<Map> listingContact(int id) => _call('GET', '/listings/$id/contact').then((r) => r as Map);

  /// تقديم صيدلية: name_en اختياري (السيرفر بيقبله)، وaddress_en اختياري
  /// (أقصى 200) وبيتبعت بس لو فيه قيمة.
  Future<Map> providerApply(
          {required String nameAr,
          required int regionId,
          String? address,
          String? nameEn,
          String? addressEn}) =>
      _call('POST', '/providers/apply', {
        'name_ar': nameAr,
        'region_id': regionId,
        if (address != null && address.isNotEmpty) 'address': address,
        if (nameEn != null && nameEn.trim().isNotEmpty) 'name_en': nameEn.trim(),
        if (addressEn != null && addressEn.trim().isNotEmpty)
          'address_en': addressEn.trim(),
      }).then((r) => r as Map);

  /// Shop application: type + name + address + active region; phone/geo optional.
  Future<Map> shopApply({required int typeId, required int regionId, required String nameAr, required String address, String? phone, double? lat, double? lng}) =>
      _call('POST', '/shops/apply', {
        'type_id': typeId,
        'region_id': regionId,
        'name_ar': nameAr,
        'address': address,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
      }).then((r) => r as Map);

  /// Status of the caller's courier/pharmacy applications: {courier: {...}|null, pharmacy: {...}|null}
  Future<Map> myApplications() => _call('GET', '/my/applications').then((r) => r as Map);

  /// The caller's shops with their review status. The endpoint wraps the
  /// list: {"enabled": bool, "items": [...]}.
  /// GET /api/community/status (public): {"enabled": bool}.
  Future<bool> communityEnabledOnServer() async {
    final r = await _call('GET', '/community/status');
    return r is Map && r['enabled'] == true;
  }

  // ---- الدايرة (community.py). كل المسارات 404 لو community_enabled مقفول
  // ما عدا /community/status. الأخطاء بتطلع ApiError برسالة عربي من السيرفر.
  Future<Map> circleJoin(String code, String nickname, {String? gender}) async =>
      (await _call('POST', '/community/join', {'code': code, 'nickname': nickname, if (gender != null) 'gender': gender})) as Map;
  Future<Map> circleMe() async => (await _call('GET', '/community/me')) as Map;
  Future<List> circleAreas() async => (await _call('GET', '/community/areas')) as List;
  Future<List> circleTemplates() async => (await _call('GET', '/community/templates')) as List;
  /// الصفحات في community.py بـlimit + before_id (id<before_id) — مفيش
  /// باراميتر page على السيرفر، فبعته كان بيرجّع نفس الصفحة الأولى كل مرة.
  /// [beforeId] = آخر id في الصفحة اللي قبلها.
  Future<List> circleRequests({bool mine = false, String? category, int? limit, int? beforeId}) async {
    final q = <String>[
      if (mine) 'mine=1',
      if (category != null) 'category=${Uri.encodeQueryComponent(category)}',
      if (limit != null) 'limit=$limit',
      if (beforeId != null) 'before_id=$beforeId',
    ];
    final r = await _call('GET', '/community/requests${q.isEmpty ? '' : '?${q.join('&')}'}');
    return r is List ? r : ((r as Map)['items'] as List? ?? const []);
  }
  Future<Map> circleRequest(int id) async => (await _call('GET', '/community/requests/$id')) as Map;
  Future<Map> circleCreateRequest(Map body) async => (await _call('POST', '/community/requests', body)) as Map;
  Future<void> circleAsk(int id, String text) => _call('POST', '/community/requests/$id/ask', {'body': text});
  Future<void> circleReply(int id, String text) => _call('POST', '/community/requests/$id/reply', {'body': text});
  Future<Map> circleAccept(int id) async => (await _call('POST', '/community/requests/$id/accept', {})) as Map;
  Future<Map> circleCode(int id) async => (await _call('POST', '/community/requests/$id/code', {})) as Map;
  Future<Map> circleRegenCode(int id) async => (await _call('POST', '/community/requests/$id/code/regenerate', {})) as Map;
  Future<Map> circleDeliver(int id, String code) async => (await _call('POST', '/community/requests/$id/deliver', {'code': code})) as Map;
  Future<Map> circleConfirm(int id) async => (await _call('POST', '/community/requests/$id/confirm', {})) as Map;
  Future<Map> circleCancel(int id) async => (await _call('POST', '/community/requests/$id/cancel', {})) as Map;
  /// بلاغ عن طلب؛ `imageToken` اختياري من [circleUploadReportImage].
  Future<Map> circleReport(int id, String reason, String body, {String? imageToken}) async =>
      (await _call('POST', '/community/requests/$id/report', {
        'reason': reason,
        'body': body,
        if (imageToken != null) 'image_token': imageToken,
      })) as Map;

  /// صور البلاغات: POST /community/report-upload {data} -> {token}
  /// (منفصل عن id-docs-upload اللي بيرد 409 للموثقين).
  Future<String> circleUploadReportImage(String base64Data) async =>
      '${((await _call('POST', '/community/report-upload', {'data': base64Data})) as Map)['token']}';

  /// إعدادات إشعارات الدايرة: GET بيرجّع المفاتيح العشرة بقيمها،
  /// وPOST بياخد أي مجموعة منها (0/1) وبيرجّع الحالة بعد الحفظ.
  Future<Map> circleNotifPrefs() async =>
      (await _call('GET', '/community/notif-prefs')) as Map;
  Future<Map> circleSetNotifPrefs(Map<String, int> prefs) async =>
      (await _call('POST', '/community/notif-prefs', prefs)) as Map;

  /// مستندات الهوية مربوطة بطلب معين (إعادة الرفع بعد retry):
  /// POST /community/requests/<id>/id-docs بنفس التوكِنات التلاتة.
  Future<Map> circleRequestIdDocs(int requestId,
          {required String front, required String back, required String selfie}) async =>
      (await _call('POST', '/community/requests/$requestId/id-docs',
          {'id_front_token': front, 'id_back_token': back, 'selfie_token': selfie})) as Map;
  Future<Map> circleTrust() async => (await _call('GET', '/community/trust')) as Map;
  Future<List> circlePenalties() async => (await _call('GET', '/community/penalties/mine')) as List;
  Future<Map> circleAppeal(int penaltyId, String body) async => (await _call('POST', '/community/penalties/$penaltyId/appeal', {'body': body})) as Map;
  Future<List> circleAppeals() async => (await _call('GET', '/community/appeals/mine')) as List;
  Future<List> circleReports() async => (await _call('GET', '/community/reports/mine')) as List;
  /// Uploads one ID image (base64) and returns the one-time token.
  Future<String> circleUploadIdImage(String base64Data) async =>
      '${((await _call('POST', '/community/id-docs-upload', {'data': base64Data})) as Map)['token']}';
  Future<Map> circleSubmitIdDocs(String front, String back, String selfie) async =>
      (await _call('POST', '/community/id-docs', {'id_front_token': front, 'id_back_token': back, 'selfie_token': selfie})) as Map;
  Future<List> circleInvites() async => (await _call('GET', '/community/invites')) as List;
  Future<Map> circleCreateInvite() async => (await _call('POST', '/community/invites', {})) as Map;

  // ---- طلب دليفري مستقل (POST /api/delivery/orders: المنطق الموجود في السيرفر كما هو)
  Future<Map> createDeliveryOrder({
    required int regionId,
    required String pickupText,
    required String dropoffText,
    String details = '',
    double? offerFee,
    double? dropoffLat,
    double? dropoffLng,
    String vehicleType = 'motorcycle',
    required String requestKey,
    bool confirmMismatch = false,
    String? idempotencyKey,
  }) async =>
      (await _call('POST', '/delivery/orders', {
        'region_id': regionId,
        'pickup_text': pickupText,
        'dropoff_text': dropoffText,
        'details': details,
        'vehicle_type': vehicleType,
        'request_key': requestKey,
        if (offerFee != null) 'offer_fee': offerFee,
        if (dropoffLat != null && dropoffLng != null) ...{'dropoff_lat': dropoffLat, 'dropoff_lng': dropoffLng},
        if (confirmMismatch) 'confirm_region_mismatch': true,
      }, _idem(idempotencyKey))) as Map;
  /// phase-40/75: طلب دليفري من صيدلية على رد روشتة/استفسار — 201 {id,status}
  Future<Map> createMedicalDelivery({required String sourceType, required int sourceId, required int providerId, required String dropoffText}) =>
      _call('POST', '/medical/delivery', {'source_type': sourceType, 'source_id': sourceId, 'provider_id': providerId, 'dropoff_text': dropoffText}).then((r) => r as Map);
  Future<List> deliveryOrders() async => (await _call('GET', '/delivery/orders')) as List;
  Future<void> cancelDeliveryOrder(int id) => _call('POST', '/delivery/orders/$id/cancel', {});
  Future<void> confirmDeliveryOrder(int id) => _call('POST', '/delivery/orders/$id/confirm', {});
  Future<void> disputeDeliveryOrder(int id, String reason) => _call('POST', '/delivery/orders/$id/dispute', {'reason': reason});
  /// ملف مندوب عام للعميل (نفس بيانات ملف الويب في main):
  /// {id,name,has_photo,available,member_since,rating_avg,rating_count,completed,completion_rate,comments[]}
  Future<Map> courierPublicProfile(int id) => _call('GET', '/couriers/$id/profile').then((r) => r as Map);
  Future<void> approveDeliveryFare(int id, num fee) => _call('POST', '/delivery/orders/$id/fare/approve', {'fee': fee});  // الخادم يتحقق أن الأجرة هي المعروضة فعلًا (حارس سباق)
  Future<void> rejectDeliveryFare(int id) => _call('POST', '/delivery/orders/$id/fare/reject', {});
  /// موقع المندوب لطلب توصيل (إضافة جديدة): {lat,lng,updated_at} أو lat=null لو مفيش موقع حديث.
  Future<Map> deliveryCourierLocation(int id) async =>
      (await _call('GET', '/delivery/orders/$id/courier-location')) as Map;
  /// المندوب بيبعت موقعه (إضافة جديدة).
  Future<void> courierPostLocation(double lat, double lng) =>
      _call('POST', '/courier/location', {'lat': lat, 'lng': lng});
  /// مخزون الصيدلية نفسها (إضافة جديدة): [{medicine_name,available,price,confirmed_at}]
  Future<List> providerStockList() async => (await _call('GET', '/provider/stock')) as List;
  /// حجز دوا لعميل على روشتة (إضافة جديدة).
  /// ساعات الحجز الافتراضية (نفس الافتراضي في السيرفر client_extras.py).
  static const int kRxReserveHours = 12;
  Future<Map> providerPrescriptionRelease(int id) async =>
      (await _call('POST', '/provider/prescriptions/$id/release', {})) as Map;
  Future<Map> providerPrescriptionReserve(int id, {int hours = kRxReserveHours}) async =>
      (await _call('POST', '/provider/prescriptions/$id/reserve', {'hours': hours})) as Map;
  /// اعتذار صيدلية حاملة حجز (D-05): بيحرر الحجز فورًا وبيحوّل الطلب للصيدلية اللي بعدها
  /// بنفس مسار انتهاء المهلة (rx.py: release_claim). بيرجع {ok, next_provider}.
  Future<Map> providerPrescriptionReleaseClaim(int id) async =>
      (await _call('POST', '/provider/prescriptions/$id/release-claim', {})) as Map;
  Future<Map> prescriptionReservation(int id) async =>
      (await _call('GET', '/medical/prescriptions/$id/reservations')) as Map;

  // ---- in-app buyer<->seller chat (chat.py). No WebSocket: poll GET /chats/<id>?after=
  Future<int> openListingChat(int listingId) async =>
      ((await _call('POST', '/listings/$listingId/chat', {})) as Map)['thread_id'] as int;
  Future<List> chats() async => (await _call('GET', '/chats')) as List;

  // ---- notifications (notif.py): GET /notifications -> {items, unread, latest_id}
  Future<Map> notifications({int limit = 50, int? before}) async =>
      (await _call('GET', '/notifications?limit=$limit${before != null ? '&before=$before' : ''}')) as Map;
  /// عدّاد خفيف للجرس (notif.py: GET /notifications/count -> {unread, latest_id}).
  Future<int> notificationsUnread() async =>
      (((await _call('GET', '/notifications/count')) as Map)['unread'] as num? ?? 0).toInt();
  Future<void> markNotificationsRead({List<int>? ids, bool all = false}) =>
      _call('POST', '/notifications/read', all ? {'all': true} : {'ids': ids ?? []});
  /// تعليم إشعار واحد مقروء (notif.py: POST /notifications/<id>/read).
  Future<void> notificationRead(int id) => _call('POST', '/notifications/$id/read', {});
  /// تعليم الكل مقروء (notif.py: POST /notifications/read-all).
  Future<void> notificationsReadAll() => _call('POST', '/notifications/read-all', {});
  Future<Map> chatThread(int id, {int after = 0}) async =>
      (await _call('GET', '/chats/$id?after=$after')) as Map;
  Future<void> sendChatMessage(int id, String text) => _call('POST', '/chats/$id/messages', {'text': text});
  Future<void> sendChatImage(int id, String base64Data, {String? text}) =>
      _call('POST', '/chats/$id/images', {'data': base64Data, if (text != null) 'text': text});
  Future<bool> blockChat(int id, bool block) async =>
      ((await _call('POST', '/chats/$id/block', {'block': block})) as Map)['blocked'] == true;
  Future<void> reportChat(int id, String reason) => _call('POST', '/chats/$id/report', {'reason': reason});
  String chatImageUrl(int threadId, int msgId) => '$base/api/chats/$threadId/images/$msgId';

  /// «صيدليات قريبة منك»: approved pharmacies, distance_km when
  /// lat/lng are passed (public endpoint, sorted by distance).
  /// آخر رد من الصيدليات قال needs_region؟ والسكوب اللي رجع.
  bool lastPharmaciesNeedsRegion = false;
  String? lastPharmaciesScope;
  Future<List> nearbyPharmacies({double? lat, double? lng, int? regionId}) async {
    final q = <String, String>{
      if (lat != null && lng != null) 'lat': '$lat',
      if (lat != null && lng != null) 'lng': '$lng',
      if (regionId != null) 'region_id': '$regionId',
      // with_meta=1: السيرفر بيرجّع {items, needs_region, scope} بدل ليستة.
      'with_meta': '1',
    };
    final qs = q.isEmpty ? '' : '?${Uri(queryParameters: q).query}';
    final r = await _call('GET', '/medical/pharmacies$qs');
    // توافق للخلف: ممكن يرجع ليستة زي الأول.
    if (r is Map) {
      lastPharmaciesNeedsRegion = r['needs_region'] == true;
      lastPharmaciesScope = r['scope']?.toString();
      return (r['items'] as List?) ?? const [];
    }
    lastPharmaciesNeedsRegion = false;
    lastPharmaciesScope = null;
    return r as List;
  }

  // ---- الصيدلية صاحبة الحساب (main: products.py / product_orders.py)
  Future<List> providerProducts() async => (await _call('GET', '/provider/products')) as List;
  Future<Map> providerAddProduct({required String title, required double price, String brand = '', int? categoryId, double? oldPrice, String description = '', List<int>? imageFileIds}) =>
      _call('POST', '/provider/products', {
        'title': title,
        'price': price,
        if (brand.isNotEmpty) 'brand': brand,
        if (categoryId != null) 'category_id': categoryId,
        if (oldPrice != null) 'old_price': oldPrice,
        if (description.isNotEmpty) 'description': description,
        if (imageFileIds != null && imageFileIds.isNotEmpty) 'image_file_ids': imageFileIds,
      }).then((r) => r as Map);
  /// main: POST /api/provider/products/<id>/edit. تغيير المحتوى (الاسم/الماركة/الوصف/التصنيف/الصور) يرجّعه للمراجعة،
  /// وتغيير السعر بس يفضل على حالته. image_file_ids لو اتبعتت بتستبدل الصور، ولو null الصور زي ما هي.
  Future<Map> providerEditProduct(int id, {required String title, required double price, String brand = '', required int categoryId, double? oldPrice, String description = '', List<int>? imageFileIds}) =>
      _call('POST', '/provider/products/$id/edit', {
        'title': title,
        'price': price,
        'brand': brand,
        'category_id': categoryId,
        'old_price': oldPrice,
        'description': description,
        if (imageFileIds != null) 'image_file_ids': imageFileIds,
      }).then((r) => r as Map);
  Future<void> providerConfirmProduct(int id, {double? price, bool available = true}) =>
      _call('POST', '/provider/products/$id/confirm', {if (price != null) 'price': price, 'available': available});
  Future<void> providerDeleteProduct(int id) => _call('POST', '/provider/products/$id/delete', {});
  Future<List> providerProductOrders() async => (await _call('GET', '/provider/product-orders')) as List;
  Future<void> providerProductOrderAct(int id, String action, {String? reason}) =>
      _call('POST', '/provider/product-orders/$id/$action', {if (reason != null && reason.isNotEmpty) 'reason': reason});

  // ---- الصيدلية للعميل (main: products.py / product_orders.py)
  /// صفحة صيدلية: بياناتها + عروضها المنشورة.
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async =>
      (await _call('GET',
          '/medical/pharmacies/$id?limit=$limit&offset=$offset${categoryId != null ? '&category_id=$categoryId' : ''}')) as Map;
  /// عدد المنتجات لكل قسم في صيدلية واحدة — على كل المنشور مش صفحة واحدة.
  Future<List> pharmacyCategoryCounts(int id) async =>
      (((await _call('GET', '/medical/pharmacies/$id/category-counts')) as Map)['items'] as List?) ?? const [];
  /// أقسام المنتجات الطبية مع عدد المنتجات.
  Future<List> productCategories({int? regionId}) async =>
      (await _call('GET', '/medical/product-categories${regionId != null ? '?region_id=$regionId' : ''}')) as List;
  /// بحث/تصفح المنتجات المنشورة (كل الصيدليات أو صيدلية واحدة).
  Future<Map> medicalProducts({String q = '', int? categoryId, int? regionId, int limit = 20, int offset = 0}) async {
    final qs = <String, String>{
      if (q.isNotEmpty) 'q': q,
      if (categoryId != null) 'category_id': '$categoryId',
      if (regionId != null) 'region_id': '$regionId',
      'limit': '$limit',
      'offset': '$offset',
    };
    return (await _call('GET', '/medical/products?${Uri(queryParameters: qs).query}')) as Map;
  }
  String productImageUrl(int offerId, int fileId) => '$base/api/medical/products/$offerId/images/$fileId';
  /// صورة قسم طبي (قرار المالك 8 ديسمبر 2026): القسم كيان إداري، وصورته تظهر في التطبيق.
  String categoryImageUrl(int categoryId, int fileId) =>
      '$base/api/medical/categories/$categoryId/image/$fileId';
  /// طلب منتجات من صيدلية (توصيل): [{offer_id, qty}] + عنوان التسليم.
  Future<Map> orderFromPharmacy(int providerId, {required List<Map<String, dynamic>> items, required String dropoffText, String? note, String? requestKey, int? regionId}) =>
      _call('POST', '/medical/pharmacies/$providerId/order', {
        'items': items,
        'dropoff_text': dropoffText,
        if (note != null && note.isNotEmpty) 'note': note,
        if (requestKey != null) 'request_key': requestKey,
        // منطقة العميل الحالية: السيرفر بيرد 403 برسالة عربية لو بره منطقة الصيدلية.
        if (regionId != null) 'region_id': regionId,
      }).then((r) => r as Map);
  Future<List> myProductOrders() async => (await _call('GET', '/my/product-orders')) as List;
  Future<void> cancelProductOrder(int id) => _call('POST', '/my/product-orders/$id/cancel', {});

  Future<List> ownerShops() async {
    final r = await _call('GET', '/owner/shops');
    return r is Map ? (r['items'] as List? ?? const []) : (r as List? ?? const []);
  }

  /// Active shop types for the shop application dropdown. Same wrapper:
  /// {"enabled": bool, "items": [...]}.
  Future<List> shopTypes() async {
    final r = await _call('GET', '/shop-types');
    return r is Map ? (r['items'] as List? ?? const []) : (r as List? ?? const []);
  }

  // ---- shops / menu. Image URL needs no login (browser/native cacheable).
  String shopImageUrl(int shopId, int fileId) => '$base/api/shops/$shopId/images/$fileId';
  // Pharmacy logo/cover (task/pharmacy-image): same public, cacheable pattern
  // as shops, but served from the medical namespace.
  String pharmacyImageUrl(int pharmacyId, int fileId) => '$base/api/medical/pharmacies/$pharmacyId/images/$fileId';
  /// معاينة اللوجو/الغلاف لصاحب الصيدلية نفسه: مسار المزوّد بيخدم قبل الاعتماد
  /// (products.py:331)، عكس المسار العام اللي بيتطلب status='approved'.
  String providerIdentityImageUrl(int fileId) =>
      '$base/api/provider/identity/images/$fileId';

  /// لوجو/غلاف الصيدلية: القراءة والكتابة من حساب الصيدلية نفسه.
  /// GET بيرجّع {id, logo_file_id, cover_file_id}، وPOST بيغيّر المفتاح اللي
  /// بيتبعت بس — والقيمة null بتمسح (نفس نمط هوية المحل في shops.py).
  Future<Map> providerIdentityInfo() async =>
      (await _call('GET', '/provider/identity')) as Map;

  /// تفضيلات الحساب (main: GET/POST /api/me/prefs): اللغة والوضع الداكن.
  /// GET بيرجّع {lang, theme} وأي حقل null = مش محفوظ للحساب ده.
  Future<Map> accountPrefs() async => (await _call('GET', '/me/prefs')) as Map;
  Future<Map> saveAccountPrefs({String? lang, String? theme}) async =>
      (await _call('POST', '/me/prefs', {
        if (lang != null) 'lang': lang,
        if (theme != null) 'theme': theme,
      })) as Map;

  /// فتح/قفل الصيدلية من لوحتها (main: POST /api/provider/open — نفس نمط
  /// صاحب المحل في shops.py). بيرجّع الحالة بعد الحفظ.
  Future<bool> providerSetOpen(bool open) async {
    final r = await _call('POST', '/provider/open', {'is_open': open}) as Map;
    return r['is_open'] == true;
  }

  /// حالة فتح/قفل الصيدلية. مفيش مسار في السيرفر بيرجّعها للصيدلية نفسها،
  /// فبنقراها من قايمة الصيدليات العامة (/medical/pharmacies بترجّع is_open)
  /// وبنطابق صيدليتنا بالـid. null = مش ظاهرة في القايمة (منطقة تانية مثلًا).
  Future<bool?> providerOpenState({required int providerId, int? regionId}) async {
    // المنطقة هي المعيار: بلا region_id مفيش قراءة (مش بنجيب «كل المناطق»).
    if (regionId == null) return null;
    try {
      final rows = await nearbyPharmacies(regionId: regionId);
      for (final r in rows) {
        if (r is! Map) continue;
        if ((r['id'] as num?)?.toInt() == providerId) return r['is_open'] == true;
      }
    } catch (_) {}
    return null;
  }
  Future<Map> providerIdentity(
      {int? logoFileId, int? coverFileId, bool clearLogo = false, bool clearCover = false}) async {
    final body = <String, dynamic>{
      if (logoFileId != null) 'logo_file_id': logoFileId,
      if (clearLogo) 'logo_file_id': null,
      if (coverFileId != null) 'cover_file_id': coverFileId,
      if (clearCover) 'cover_file_id': null,
    };
    return (await _call('POST', '/provider/identity', body)) as Map;
  }
  /// آخر رد من /api/shops كان فيه needs_region=true؟ (السيرفر بيرجع
  /// {"items":[],"needs_region":true,"scope":"none"} لما مفيش منطقة، ومش
  /// معنى إن مفيش محلات فعلًا). الواجهة بتستخدمها تعرض حالة «محتاجين منطقتك».
  bool lastShopsNeedsRegion = false;

  Future<List<Shop>> shops({int? typeId, String? q, int? regionId}) async {
    // region_id: السيرفر بيفلتر بيه على منطقة العميل الحالية (مش منطقة الحساب).
    final qs = <String, String>{if (typeId != null) 'type_id': '$typeId', if (q != null && q.isNotEmpty) 'q': q, if (regionId != null) 'region_id': '$regionId'};
    final r = await _call('GET', '/shops${qs.isEmpty ? '' : '?${Uri(queryParameters: qs).query}'}');
    lastShopsNeedsRegion = r is Map && r['needs_region'] == true;
    return [for (final j in (r['items'] as List)) Shop.fromJson(j)];
  }
  /// main: GET /shops/<id>/profile (public، المحل المعتمد فقط): الاسم/النوع/المنطقة/العنوان/مفتوح/لوجو/غلاف.
  Future<Map> shopProfile(int shopId) async => (await _call('GET', '/shops/$shopId/profile')) as Map;
  Future<List<MenuItem>> menu(int shopId) async => (await menuPage(shopId)).items;

  /// GET /shops/<id>/menu: الرد فيه الأقسام والأصناف مع بعض
  /// ({enabled, categories, items, total_items, limit, offset, has_more}).
  /// category_id و q بيتفلتروا على السيرفر زي js/shops.js بالظبط.
  /// حد الصفحة اللي السيرفر بيقبله: shop_delivery.py `_query_int("limit", 40, 1, 60)`.
  /// أي limit أكبر من 60 بيرجع 400 "معاملات تحميل المنيو غير صالحة" (المحل كله
  /// يبقى فاضي)، فبنقصّ عليه وبنكمّل باقي الأصناف بصفحات offset.
  static const int menuMaxLimit = 60;
  /// سقف صفحات الحماية: 20 صفحة x 60 = 1200 صنف.
  static const int menuMaxPages = 20;

  Future<MenuPage> menuPage(int shopId,
      {int? categoryId,
      String q = '',
      int limit = menuMaxLimit,
      int offset = 0,
      bool allPages = true}) async {
    final per = limit < 1 ? 1 : (limit > menuMaxLimit ? menuMaxLimit : limit);
    final items = <MenuItem>[];
    var categories = const <MenuCategory>[];
    var total = 0, more = false, off = offset;
    for (var page = 0; page < menuMaxPages; page++) {
      final qs = <String, String>{'limit': '$per', 'offset': '$off'};
      if (categoryId != null && categoryId > 0) qs['category_id'] = '$categoryId';
      if (q.trim().isNotEmpty) qs['q'] = q.trim();
      final m = await _call(
              'GET', '/shops/$shopId/menu?${Uri(queryParameters: qs).query}')
          as Map;
      if (page == 0) {
        categories = [
          for (final j in ((m['categories'] as List?) ?? const []))
            MenuCategory.fromJson(j as Map)
        ];
      }
      final batch = [
        for (final j in ((m['items'] as List?) ?? const [])) MenuItem.fromJson(j)
      ];
      items.addAll(batch);
      total = (m['total_items'] as num?)?.toInt() ?? items.length;
      more = m['has_more'] == true;
      if (!allPages || !more || batch.isEmpty) break;
      off += batch.length;
    }
    return MenuPage(
        categories: categories, items: items, total: total, hasMore: more);
  }

  // ---- market (souq): public, approved listings only
  String listingImageUrl(int listingId, int fileId) => '$base/api/listings/$listingId/images/$fileId';
  /// Category-specific ad fields: [{key,label_ar,type,required,options,...}].
  /// The server rejects a listing missing a required one.
  Future<List<Map>> categoryFields(int categoryId) async =>
      ((await _call('GET', '/categories/$categoryId/fields')) as List).cast<Map>();
  Future<List<Category>> categories() async => [for (final j in (await _call('GET', '/categories') as List)) Category.fromJson(j)];
  /// آخر رد من /listings قال needs_region؟ (السيرفر بيرجع كل الإعلانات ساعتها)
  bool lastListingsNeedsRegion = false;
  Future<List<Listing>> listings({int? categoryId, String? q, int limit = 50, bool featured = false, int? regionId}) async {
    final qs = <String, String>{'limit': '$limit', if (categoryId != null) 'category_id': '$categoryId', if (q != null && q.isNotEmpty) 'q': q, if (featured) 'featured': '1', if (regionId != null) 'region_id': '$regionId'};
    final r = await _call('GET', '/listings?${Uri(queryParameters: qs).query}');
    // العقد: ليستة، أو {items, needs_region} لما مفيش منطقة.
    final List items;
    if (r is Map) {
      lastListingsNeedsRegion = r['needs_region'] == true;
      items = (r['items'] as List?) ?? const [];
    } else {
      lastListingsNeedsRegion = false;
      items = r as List;
    }
    return [for (final j in items) Listing.fromJson(j as Map)];
  }

  // ---- prescriptions: full cycle (rx.py + server.py on main). Maps are returned as the server sends them.
  /// POST /files {data: base64} -> id (use uploadFileBase64). Delete: POST /files/<id>/delete (last image closes the prescription).
  Future<void> deleteFile(int id) => _call('POST', '/files/$id/delete', {});
  /// kind: 'rx' | 'item'. 1..5 images.
  Future<Map> createPrescription({required List<int> fileIds, required int regionId, String note = '', String kind = 'rx'}) async =>
      (await _call('POST', '/medical/prescriptions', {'file_ids': fileIds, 'region_id': regionId, 'note': note, 'kind': kind})) as Map;
  Future<Map> prescriptionQuotes(int id) async => (await _call('GET', '/medical/prescriptions/$id/quotes')) as Map;
  Future<Map> prescriptionAcceptPartial(int id, int providerId) async =>
      (await _call('POST', '/medical/prescriptions/$id/accept-partial', {'provider_id': providerId})) as Map;
  Future<Map> prescriptionRemaining(int id) async => (await _call('POST', '/medical/prescriptions/$id/remaining', {})) as Map;
  /// items: [{name, qty, item_status:'unavailable'}] and/or fileIds (one image).
  Future<Map> prescriptionMissingSearch(int id, {List<Map>? items, String? note, List<int>? fileIds}) async =>
      (await _call('POST', '/medical/prescriptions/$id/missing-search', {
        if (items != null && items.isNotEmpty) 'items': items,
        if (note != null && note.isNotEmpty) 'note': note,
        if (fileIds != null && fileIds.isNotEmpty) 'file_ids': fileIds,
      })) as Map;
  Future<Map> prescriptionClose(int id) async => (await _call('POST', '/medical/prescriptions/$id/close', {})) as Map;
  // pharmacy side
  Future<Map> providerRxAccept(int id) async => (await _call('POST', '/provider/prescriptions/$id/accept', {})) as Map;
  Future<Map> providerRxDecline(int id) async => (await _call('POST', '/provider/prescriptions/$id/decline', {})) as Map;
  Future<Map> providerRxQuote(int id) async => (await _call('GET', '/provider/prescriptions/$id/quote')) as Map;
  /// sendMode: 'full' | 'partial'. items: [{name, qty, unit_price, item_status?}]. Web also sends confirm_all for full.
  Future<Map> providerRxQuoteSend(int id, {required List<Map> items, required String sendMode, String note = ''}) async =>
      (await _call('POST', '/provider/prescriptions/$id/quote', {'items': items, 'send_mode': sendMode, 'confirm_all': sendMode == 'full', 'note': note})) as Map;

  // ---- pharmacy (prescriptions): the customer's own prescriptions + approved offers
  String prescriptionImageUrl(int fileId) => '$base/api/files/$fileId';
  Future<List<Prescription>> prescriptions() async => [for (final j in (await _call('GET', '/medical/prescriptions') as List)) Prescription.fromJson(j)];

  // ---- cart (needs feature/cart-multishop with cart_enabled=1)
  Future<Cart> cart() async => Cart.fromJson(await _call('GET', '/cart'));
  Future<void> addToCart(int shopId, int itemId,
          {int qty = 1, List<int> optionIds = const [], int? regionId}) =>
      _call('POST', '/cart/items', {
        'shop_id': shopId,
        'item_id': itemId,
        'qty': qty,
        if (optionIds.isNotEmpty) 'option_ids': optionIds,
        // المنطقة الحاكمة للطلب (docs/REGION-GOVERNANCE.md): التطبيق بيبعتها
        // مع الطلب، والسيرفر بيرجع 403 OUT_OF_REGION لو المحل برّاها.
        if (regionId != null) 'region_id': regionId,
      });
  /// منتج صيدلية في نفس السلة الموحّدة على السيرفر: بيتحوّل لمحطة صيدلية جوه
  /// الطلب الواحد. qty = 0 بيشيل السطر.
  Future<Map> cartPharmacyItem(int providerId, int offerId,
          {required int qty, int? regionId}) =>
      _call('POST', '/cart/pharmacy-items', {
        'provider_id': providerId,
        'offer_id': offerId,
        'qty': qty,
        if (regionId != null) 'region_id': regionId,
      }).then((r) => r as Map);
  Future<void> clearCart() => _call('POST', '/cart/clear', {});
  // طلب من محل واحد على مسار main نفسه (shop_delivery.py): POST /shops/<id>/order
  // items = [{'item_id': id, 'qty': n, 'option_ids': [...]}] — بيرجع {id, status, delivery_code, items_total}
  Future<Map> orderFromShop(int shopId,
          {required List<Map> items,
          required String dropoffText,
          String? note,
          String? requestKey,
          double? dropoffLat,
          double? dropoffLng,
          int? regionId,
          String vehicleType = 'motorcycle'}) =>
      _call('POST', '/shops/$shopId/order', {
        'items': items,
        'dropoff_text': dropoffText,
        if (note != null && note.isNotEmpty) 'note': note,
        if (requestKey != null) 'request_key': requestKey,
        if (dropoffLat != null) 'dropoff_lat': dropoffLat,
        if (dropoffLng != null) 'dropoff_lng': dropoffLng,
        if (regionId != null) 'region_id': regionId,
        'vehicle_type': vehicleType,
      }).then((r) => r as Map);

  Future<Map> checkout(String dropoffText, String requestKey,
          {String? note, int? regionId, String? idempotencyKey}) =>
      _call(
          'POST',
          '/cart/checkout',
          {
            'dropoff_text': dropoffText,
            'request_key': requestKey,
            if (note != null) 'note': note,
            if (regionId != null) 'region_id': regionId,
          },
          _idem(idempotencyKey)).then((r) => r as Map);
  /// Minutes a shop has to reply before its stop auto-rejects. The server
  /// setting (cart_stop_reply_minutes) is admin-only; the agreed default is
  /// 30 and the server is authoritative for the actual auto-reject.
  static const int cartReplyMinutesDefault = 30;
  Future<List<CartOrder>> cartOrders() async => [for (final j in (await _call('GET', '/cart/orders') as List)) CartOrder.fromJson(j)];
  Future<CartOrder> cartOrder(int id) async => CartOrder.fromJson(await _call('GET', '/cart/orders/$id'));
  /// The server needs the fare the customer saw ("fee") and answers 409 if it changed since.
  /// Pass [seenFee] with the number shown on screen; if null, the current proposed fare is read from the order.
  Future<void> approveFare(int orderId, {double? seenFee}) async {
    var fee = seenFee;
    if (fee == null) {
      final o = await cartOrder(orderId);
      if (o.fareStatus != 'proposed' || o.fee == null) throw ApiError(409, 'لا توجد أجرة مقترحة للموافقة عليها');
      fee = o.fee;
    }
    await _call('POST', '/cart/orders/$orderId/fare/approve', {'fee': fee});
  }
  Future<void> rejectFare(int orderId) => _call('POST', '/cart/orders/$orderId/fare/reject', {});
  /// العميل بيعدّل أجرة المندوب ويبعتها له (قاومة): 201 {"ok":true,"counter":{amount,expires_at}}،
  /// 409 لو فيه قاومة معلّقة أصلًا. الأجرة الأصلية تفضل ظاهرة لحد ما المندوب يرد.
  Future<Map> cartFareCounter(int orderId, num amount) =>
      _call('POST', '/cart/orders/$orderId/fare/counter', {'amount': amount}).then((r) => r as Map);
  /// تقييم طلب السلة بعد التسليم (قرار المالك 6:18م): نفس تقييم الطلب العادي — مرة واحدة، 1..5.
  Future<void> rateCartOrder(int orderId, int stars, {String comment = ''}) => _call('POST', '/cart/orders/$orderId/rate', {'stars': stars, 'comment': comment});
  Future<void> cancelOrder(int orderId) => _call('POST', '/cart/orders/$orderId/cancel', {});

  // ---- cart: shop side. A shop's own stop inside a cart order (one stop per
  // shop, several stops per order when the customer buys from more than one).
  Future<List> cartShopStops(int shopId) =>
      _call('GET', '/cart/shop/$shopId/stops').then((r) => (r as List).cast<Map>());
  /// act: accept | ready | reject (reject takes a reason).
  Future<Map> cartShopStopAct(int shopId, int stopId, String act, {String? reason}) =>
      _call('POST', '/cart/shop/$shopId/stops/$stopId/$act',
          {if (reason != null && reason.isNotEmpty) 'reason': reason}).then((r) => r as Map);

  // ---- cart: courier side. One order, several pickup stops, one fare.
  Future<List> cartCourierAvailable() =>
      _call('GET', '/cart/courier/available').then((r) => (r as List).cast<Map>());
  Future<List> cartCourierMine() =>
      _call('GET', '/cart/courier/mine').then((r) => (r as List).cast<Map>());
  Future<Map> cartCourierAccept(int id) =>
      _call('POST', '/cart/courier/$id/accept', {}).then((r) => r as Map);
  /// رفض طلب سلة: يسجّل rejected للمندوب بس — الطلب يفضل «بندوّر على مندوب» لباقي المناديب (نفس منطق رفض التوصيل).
  Future<Map> cartCourierReject(int id) =>
      _call('POST', '/cart/courier/$id/reject', {}).then((r) => r as Map);
  Future<Map> cartCourierFare(int id, double fee) =>
      _call('POST', '/cart/courier/$id/fare', {'fee': fee}).then((r) => r as Map);
  Future<Map> cartCourierRelease(int id) =>
      _call('POST', '/cart/courier/$id/release', {}).then((r) => r as Map);
  /// محطة صيدلية في طلب السلة (نفس الطلب، نفس المندوب).
  Future<Map> cartCourierRxPicked(int id, int stopId) =>
      _call('POST', '/cart/courier/$id/rx-stops/$stopId/picked', {}).then((r) => r as Map);
  /// محطة منتجات صيدلية (جدول cart_product_stops، endpoint منفصل).
  Future<Map> cartCourierProductPicked(int id, int stopId) =>
      _call('POST', '/cart/courier/$id/product-stops/$stopId/picked', {}).then((r) => r as Map);
  Future<Map> cartCourierPicked(int id, int stopId) =>
      _call('POST', '/cart/courier/$id/stops/$stopId/picked', {}).then((r) => r as Map);
  Future<Map> cartCourierAdvance(int id, String to) =>
      _call('POST', '/cart/courier/$id/advance', {'to': to}).then((r) => r as Map);
  Future<Map> cartCourierHandover(int id, String code) =>
      _call('POST', '/cart/courier/$id/handover', {'code': code}).then((r) => r as Map);
  // ---- cart: a pharmacy reply becomes a cart stop (prescription + food in
  // one order). The price always comes from the server (rx_quote_items).
  Future<Map> cartRxReply(int prescriptionId, int providerId) =>
      _call('POST', '/cart/rx-reply', {'prescription_id': prescriptionId, 'provider_id': providerId})
          .then((r) => r as Map);
  Future<void> cartRxReplyRemove(int prescriptionId, int providerId) =>
      _call('POST', '/cart/rx-reply/remove', {'prescription_id': prescriptionId, 'provider_id': providerId});
  Future<List> cartProviderStops() =>
      _call('GET', '/cart/provider/stops').then((r) => (r as List).cast<Map>());
  /// act: accept | ready | reject
  Future<Map> cartProviderStopAct(int stopId, String act, {String? reason}) =>
      _call('POST', '/cart/provider/stops/$stopId/$act',
          {if (reason != null && reason.isNotEmpty) 'reason': reason}).then((r) => r as Map);
  /// محطات منتجات الصيدلية في طلبات السلة (cart_products.py) — غير محطات الروشتة.
  Future<List> cartPharmacyStops() =>
      _call('GET', '/cart/pharmacy/stops').then((r) => (r as List).cast<Map>());
  /// act: accept | ready | reject
  Future<Map> cartPharmacyStopAct(int stopId, String act, {String? reason}) =>
      _call('POST', '/cart/pharmacy/stops/$stopId/$act',
          {if (reason != null && reason.isNotEmpty) 'reason': reason}).then((r) => r as Map);
  Future<Map> cartCourierCounterRespond(int id, bool accept) =>
      _call('POST', '/cart/courier/$id/${accept ? 'counter/accept' : 'counter/decline'}', {})
          .then((r) => r as Map);

  // ---- courier dashboard (a8 phase 2: the courier panel's real endpoints).
  // These CALL the existing server endpoints only — no server change, and
  // no change to the delivery/fare/wallet logic itself.
  /// حالة البوش + هل الحساب ده مندوب **معتمد** فعلًا (POST /api/push/state):
  /// {courier: true/false, pending: true/false, ...}. ده البوابة الصح لشاشات
  /// المندوب — الدور لوحده مش كفاية (customer/courier/medical_provider/admin/staff).
  Future<Map> pushState() => _call('POST', '/push/state', {}).then((r) => r as Map);
  Future<Map> courierStatus() => _call('GET', '/courier/status').then((r) => r as Map);
  Future<Map> courierSetOnline(bool online) => _call('POST', '/courier/online', {'online': online}).then((r) => r as Map);
  Future<Map> courierHeartbeat() => _call('POST', '/courier/heartbeat', {}).then((r) => r as Map);
  Future<List> courierAvailable() => _call('GET', '/courier/available').then((r) => r as List);
  Future<List> courierOrders() => _call('GET', '/courier/orders').then((r) => r as List);
  Future<Map> courierAcceptOrder(int id, {bool counter = false}) =>
      _call('POST', '/courier/orders/$id/accept', {'counter': counter}).then((r) => r as Map);
  Future<void> courierRejectOrder(int id) => _call('POST', '/courier/orders/$id/reject', {});
  Future<Map> courierProposeFare(int id, double fee) =>
      _call('POST', '/courier/orders/$id/fare', {'fee': fee}).then((r) => r as Map);
  Future<Map> courierAdvanceOrder(int id, String to) =>
      _call('POST', '/courier/orders/$id/status', {'to': to}).then((r) => r as Map);
  Future<Map> courierReleaseOrder(int id) =>
      _call('POST', '/courier/orders/$id/release', {}).then((r) => r as Map);
  Future<Map> courierHandover(int id, String code) =>
      _call('POST', '/courier/orders/$id/handover', {'code': code}).then((r) => r as Map);
  Future<Map> courierWallet() => _call('GET', '/courier/wallet').then((r) => r as Map);
  Future<Map> courierTopup({required double amount, required String transferRef, String? note, String? idempotencyKey}) =>
      _call('POST', '/courier/topups', {'amount': amount, 'transfer_ref': transferRef, if (note != null) 'note': note}, _idem(idempotencyKey)).then((r) => r as Map);
  Future<Map> courierStats() => _call('GET', '/courier/stats').then((r) => r as Map);
  Future<List> courierRatings() => _call('GET', '/courier/ratings').then((r) => r as List);
  /// صورة المندوب الشخصية: file_id من uploadFileBase64 (main: POST /courier/avatar).
  Future<void> courierSetAvatar(int fileId) => _call('POST', '/courier/avatar', {'file_id': fileId});
  /// بروفايل المندوب العلني للعميل صاحب الأجرة (main: GET /couriers/<id>/profile) — 404 لغير صاحب الطلب.
  Future<Map> courierProfile(int userId) => _call('GET', '/couriers/$userId/profile').then((r) => r as Map);
  /// رابط صورة المندوب (محتاج هيدر Authorization زي Image.network headers).
  String courierPhotoUrl(int userId) => '$base/api/couriers/$userId/photo';

  // ---- provider (pharmacy) dashboard (a8 phase 2). NOTE: the server has
  // NO list endpoint for a provider's own stock rows (only the upsert
  // below); the dashboard keeps the rows it added this session and says so.
  Future<void> providerStockSet({required String medicineName, required bool available, double? price}) =>
      _call('POST', '/provider/stock', {'medicine_name': medicineName, 'available': available, if (available) 'price': price});
  Future<List> providerInquiries() => _call('GET', '/provider/inquiries').then((r) => r as List);
  Future<void> providerInquiryRespond(int id, {required String status, double? price, String? note}) =>
      _call('POST', '/provider/inquiries/$id/respond', {'status': status, if (price != null) 'price': price, if (note != null) 'note': note});
  Future<List> providerPrescriptions() => _call('GET', '/provider/prescriptions').then((r) => r as List);
  Future<void> providerPrescriptionRespond(int id, {required String status, double? price, String? note}) =>
      _call('POST', '/provider/prescriptions/$id/respond', {'status': status, if (price != null) 'price': price, if (note != null) 'note': note});
  // متابعة طلبات «اطلب مندوب» بنفس مسار main: GET /provider/delivery-requests (بالجمع) + زر «تم التسليم» اليدوي.
  Future<Map> providerDeliveryRequests() =>
      _call('GET', '/provider/delivery-requests').then((r) => r as Map);
  Future<Map> providerDeliveryDelivered(int id) =>
      _call('POST', '/provider/delivery-requests/$id/delivered', {}).then((r) => r as Map);

  // زر «اطلب مندوب» للصيدلية على مسار main نفسه (provider_delivery.py): POST /provider/delivery-request
  // ضغطة واحدة: عنوان التسليم مطلوب، ورقم العميل/السعر/ملاحظة اختيارية.
  Future<Map> providerDeliveryRequest({
    required String dropoffText,
    String? customerPhone,
    num? price,
    String? note,
    String? requestKey,
    String vehicleType = 'motorcycle',
  }) =>
      _call('POST', '/provider/delivery-request', {
        'dropoff_text': dropoffText,
        if (customerPhone != null && customerPhone.isNotEmpty)
          'customer_phone': customerPhone,
        if (price != null) 'price': price,
        if (note != null && note.isNotEmpty) 'note': note,
        if (requestKey != null) 'request_key': requestKey,
        'vehicle_type': vehicleType,
      }).then((r) => r as Map);
  /// main: GET /provider/delivery-search — بحث برقم عميل (phone) أو بمندوب (courier)، واحد فقط.
  Future<Map> providerDeliverySearch({String? phone, String? courier}) async {
    final qs = <String, String>{if (phone != null && phone.isNotEmpty) 'phone': phone, if (courier != null && courier.isNotEmpty) 'courier': courier};
    return (await _call('GET', '/provider/delivery-search?${Uri(queryParameters: qs).query}')) as Map;
  }
  /// لوحة الدليفري (main). base = '/provider' للصيدلية أو '/owner/shops/<id>' للمحل.
  /// action: delivery-dashboard | delivery-search | delivery-order | delivery-export (كلها GET).
  Future<Map> deliveryDashGet(String base, String action, Map<String, String> qs) async {
    final q = Uri(queryParameters: {for (final e in qs.entries) if (e.value.isNotEmpty) e.key: e.value}).query;
    return (await _call('GET', '$base/$action${q.isEmpty ? '' : '?$q'}')) as Map;
  }
  Future<List> providerDeliveries() => _call('GET', '/provider/deliveries').then((r) => r as List);

  // ---- shop-owner dashboard (a13 phase 2). Mirrors the owner's لوحة المحل:
  // shops list above (ownerShops), open/close, menu categories + items,
  // menu ordering, identity (logo/cover via uploadFileBase64), orders cycle.
  Future<void> ownerShopSetOpen(int shopId, bool open) =>
      _call('POST', '/owner/shops/$shopId/${open ? 'open' : 'close'}', {});
  Future<List> ownerShopCategories(int shopId) async {
    final r = await _call('GET', '/owner/shops/$shopId/categories');
    return r is Map ? (r['items'] as List? ?? const []) : const [];
  }
  Future<Map> ownerShopAddCategory(int shopId, String nameAr) =>
      _call('POST', '/owner/shops/$shopId/categories', {'name_ar': nameAr}).then((r) => r as Map);
  /// خيارات صنف (main: shop_item_options) — قراءة وحفظ كامل للمجموعات.
  Future<List> ownerShopItemOptions(int shopId, int itemId) async {
    final r = await _call('GET', '/owner/shops/$shopId/items/$itemId/options');
    return (r is Map ? (r['groups'] as List? ?? const []) : const []);
  }
  Future<void> ownerShopSetItemOptions(int shopId, int itemId, List<Map<String, dynamic>> groups) =>
      _call('POST', '/owner/shops/$shopId/items/$itemId/options', {'groups': groups});
  // ---- الرئيسية اللي الإدارة بتديرها (main: server.py /api/home-campaigns و /api/home-sections)
  /// بنرات/حملات الرئيسية الفعّالة اليوم (حتى 8). فاضية = مفيش حاجة معروضة.
  Future<List> homeCampaigns() async => (await _call('GET', '/home-campaigns')) as List;
  String campaignImageUrl(int id) => '$base/api/home-campaigns/$id/image';
  /// أقسام الرئيسية اللي الإدارة ظبطتها. null = الإدارة ما ظبطتش (السيرفر بيرجع 503)
  /// فالتطبيق يفضل على تصميمه المعتمد.
  /// GET /features: {products, labs}. أي فشل = null (الواجهة تعتبرها مفعّلة).
  Future<Map?> features() async {
    try {
      return (await _call('GET', '/features')) as Map;
    } catch (_) {
      return null;
    }
  }
  Future<List?> homeSections() async {
    try {
      return (await _call('GET', '/home-sections')) as List;
    } catch (_) {
      return null;
    }
  }
  Future<List> ownerShopItems(int shopId) async {
    final r = await _call('GET', '/owner/shops/$shopId/items');
    return r is Map ? (r['items'] as List? ?? const []) : const [];
  }
  /// الرد الكامل: items + max_items + max_images + require_image (main shops.py)
  Future<Map> ownerShopItemsFull(int shopId) async {
    final r = await _call('GET', '/owner/shops/$shopId/items');
    return r is Map ? r : const {};
  }
  Future<Map> ownerShopAddItem(int shopId, {required String nameAr, required double price, int? categoryId, List<int>? imageIds, String? description, bool? isAvailable}) =>
      _call('POST', '/owner/shops/$shopId/items', {
        'name_ar': nameAr, 'price': price,
        if (description != null && description.isNotEmpty) 'description': description,
        if (isAvailable != null) 'is_available': isAvailable,
        if (categoryId != null) 'category_id': categoryId,
        if (imageIds != null && imageIds.isNotEmpty) 'image_ids': imageIds,
      }).then((r) => r as Map);
  Future<void> ownerShopEditItem(int shopId, int itemId, {String? nameAr, double? price, List<int>? imageIds, String? description, bool? isAvailable, bool sendCategory = false, int? categoryId}) =>
      _call('POST', '/owner/shops/$shopId/items/$itemId/edit', {
        if (sendCategory) 'category_id': categoryId,
        if (nameAr != null) 'name_ar': nameAr,
        if (description != null) 'description': description,
        if (isAvailable != null) 'is_available': isAvailable,
        if (price != null) 'price': price,
        if (imageIds != null) 'image_ids': imageIds,
      });
  Future<void> ownerShopDeleteItem(int shopId, int itemId) =>
      _call('POST', '/owner/shops/$shopId/items/$itemId/delete', {});
  Future<void> ownerShopMenuOrder(int shopId, List<int> categoryIds, List<int> itemIds, List<int> featuredIds) =>
      _call('POST', '/owner/shops/$shopId/menu-order', {'category_ids': categoryIds, 'item_ids': itemIds, 'featured_item_ids': featuredIds});
  Future<void> ownerShopIdentity(int shopId, {int? logoFileId, int? coverFileId}) =>
      _call('POST', '/owner/shops/$shopId/identity', {
        if (logoFileId != null) 'logo_file_id': logoFileId,
        if (coverFileId != null) 'cover_file_id': coverFileId,
      });
  // طلبات العملاء على المحل: نفس مسار main (shop_delivery.py) — GET /owner/shops/<id>/orders
  // والرد فيه id/status/shop_status/items/items_total/note/courier_name/can_reject زي ما هو.
  Future<Map> ownerShopOrders(int shopId) async =>
      (await _call('GET', '/owner/shops/$shopId/orders')) as Map;
  // قبول/تجهيز/رفض الطلب: نفس مسار main — POST /owner/shops/<id>/orders/<oid>/(accept|ready|reject)
  Future<void> ownerShopOrderAction(int shopId, int orderId, String action) =>
      _call('POST', '/owner/shops/$shopId/orders/$orderId/$action', {});
  Future<Map> ownerShopDeliveryRequests(int shopId) =>
      _call('GET', '/owner/shops/$shopId/delivery-requests').then((r) => r as Map);
  // «اطلب مندوب» للمحل — نفس مسار main (shop_delivery.py): POST /owner/shops/<id>/delivery-request
  // ضغطة واحدة: عنوان التسليم اختياري، ورقم العميل/السعر/الملاحظة اختيارية.
  Future<Map> ownerShopDeliveryRequest(int shopId,
          {String dropoffText = '',
          String? customerPhone,
          num? price,
          String? note,
          String? requestKey}) =>
      _call('POST', '/owner/shops/$shopId/delivery-request', {
        'dropoff_text': dropoffText,
        if (customerPhone != null && customerPhone.isNotEmpty)
          'customer_phone': customerPhone,
        if (price != null) 'price': price,
        if (note != null && note.isNotEmpty) 'note': note,
        if (requestKey != null) 'request_key': requestKey,
      }).then((r) => r as Map);
  // «تم التسليم» يدويًا من المحل (بعد الاستلام فقط) — POST /owner/shops/<id>/delivery-requests/<oid>/delivered
  Future<Map> ownerShopDeliveryDelivered(int shopId, int orderId) =>
      _call('POST', '/owner/shops/$shopId/delivery-requests/$orderId/delivered', {})
          .then((r) => r as Map);
}
