import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import './ui.dart';
import 'data.dart';
import 'theme.dart';

/// Badge color per order status (presentation only — the status itself,
/// its API value and its Arabic label live in data.dart: OrderStatus).
extension OrderStatusColor on OrderStatus {
  Color get color => switch (this) {
        OrderStatus.newOrder => AppColors.amber,
        OrderStatus.accepted => AppColors.green,
        OrderStatus.ready => AppColors.navy,
        OrderStatus.picked => AppColors.green,
        OrderStatus.rejected => AppColors.red,
      };
}

class CartLine {
  /// الاسم/السعر مش final: تعديل سطر موجود (كمية/أسماء من السيرفر بلغة تانية)
  /// بيحدّثهم في مكانهم بدل ما السطر يفضل بلغة لحظة الإضافة.
  String name;
  /// اسما الصنف بلغتين (من السيرفر). `name` بيفضل زي ما هو لأنه الاسم
  /// المخزَّن، والعرض بياخد displayName اللي بيختار اللغة الحالية.
  String? nameAr;
  String? nameEn;
  final String desc;
  int price;
  final IconData icon;
  final Color from;
  final Color to;
  final String? photo;
  final String shop;
  final int shopId; // server ids (0 = demo)
  final int itemId;
  /// اختيارات الصنف (ids من السيرفر) — بتتبعت مع السلة والطلب. السعر فيه فروق الاختيارات.
  final List<int> optionIds;
  /// نوع المزوّد: 'shop' (الافتراضي) أو 'pharmacy'. سطور المحلات زي ما هي.
  final String kind;
  /// سطور الصيدلية بس: عرض الصيدلية (offer) وصاحبها.
  final int offerId;
  final int providerId;
  final String providerName;
  int qty;
  // icon/colors are presentation fallbacks (used only when a line has no
  // photo); demo lines from DemoOrder rely on the defaults.
  CartLine(this.name, this.desc, this.price,
      {this.icon = Icons.fastfood_outlined,
      this.from = const Color(0xFFFF6B00),
      this.to = const Color(0xFFC2410C),
      this.qty = 1,
      this.photo,
      this.shopId = 0,
      this.itemId = 0,
      this.optionIds = const [],
      this.kind = 'shop',
      this.offerId = 0,
      this.providerId = 0,
      this.providerName = '',
      this.nameAr,
      this.nameEn,
      required this.shop});

  String get key => CartModel._k(shopId, name, optionIds, itemId);

  /// اسم السطر بلغة الواجهة الحالية، ولو الترجمة ناقصة يرجع الاسم المخزَّن.
  String get displayName => pickName(
      {'name': name, 'name_ar': nameAr, 'name_en': nameEn}, 'name');
}

/// سقف الكمية في السطر الواحد. السيرفر بيرفض أي كمية أكبر من كده (MAX_QTY=50
/// في cart.py)، فالتطبيق بيحصر عند نفس الرقم في كل مسار: الإضافة، +/- في السلة،
/// والسلة المحفوظة على القرص. قبل كده السقف كان في الاسترجاع بس، فزرار «+»
/// كان بيطلع السطر لـ51 والسيرفر يرفض الطلب كله.
const int kMaxLineQty = 50;

int _capQty(int q) => q < 1 ? 1 : (q > kMaxLineQty ? kMaxLineQty : q);

class CartModel extends ChangeNotifier {
  /// نفس السلة اللي التطبيق كله شغال عليها (main.dart بيستخدمها)، عشان شاشة
  /// رد الصيدلية تفتح السلة نفسها اللي فيها الأكل مش سلة جديدة.
  static final CartModel shared = CartModel();

  final Map<String, CartLine> _lines = {};
  final Map<String, OrderStatus> _shopStatus = {};
  final Map<String, int> _replyMinutes = {};

  /// The captain's suggested delivery fee for this journey (Cairo).
  /// It is NOT a fixed fee — the captain suggests it and the customer
  /// approves it once. Single source: DemoOrder.captainSuggestedFee.

  /// Per-shop reply deadline, in minutes. Single source:
  /// DemoOrder.replyDeadlineMinutes.
  static const int replyDeadlineMinutes = DemoOrder.replyDeadlineMinutes;

  /// The literal line the summary shows for the fee before the customer
  /// accepts the captain's suggestion.
  static const String feePendingLabel = 'تتحدد بعد قبول المندوب';

  /// Minutes each shop took to reply in the demo journey
  /// (0 = not replied yet).
  int replyMinutesOf(String shop) => _replyMinutes[shop] ?? 0;

  /// مفتاح إرسال لكل صيدلية، بيفضل ثابت طول ما محاولتها لسه ما اتحلّتش.
  /// تغيير محتوى السلة لوحده مش بيغيّره: لو الرد ضاع والطلب اتعمل فعلًا على
  /// السيرفر، مفتاح جديد = طلب مكرر وأجرة توصيل تانية. السيرفر مش قادر يفرّق
  /// بين إعادة المحاولة والطلب الجديد غير بالمفتاح، فالمفتاح هو اللي بيفضل ثابت
  /// لحد ما النتيجة تبان. بيتشال بعد نجاح مؤكد أو بعد 409 بس.
  final Map<int, String> _pharmacyKeys = {};

  String pharmacyRequestKey(int providerId) => _pharmacyKeys.putIfAbsent(
      providerId,
      () => 'ph-$providerId-${DateTime.now().microsecondsSinceEpoch}');

  void clearPharmacyRequestKey(int providerId) =>
      _pharmacyKeys.remove(providerId);

  void resetPharmacyRequestKeys() => _pharmacyKeys.clear();

  // ---- حفظ السلة محليًا (F-01) -------------------------------------------
  // نفس سلوك الويب في static/cart-store.js: السلة بتعيش مع غلق التطبيق،
  // ومجموعة بلا تعديل 12 ساعة بتتشال، والسطور اللي مش من السيرفر (itemId = 0،
  // أصناف الديمو) ما بتتحفظش أصلًا عشان ما ترجعش بعد الدخول.
  static const String _kPersist = 'flutter_cart_v1';
  /// معرّف الحساب اللي السلة بتاعته. السلة محفوظة على الجهاز، فلازم نعرف
  /// مين صاحبها وإلا حساب تاني يلاقيها ويبعت طلب باسمه (بند عمرو المانع).
  String? _owner;
  static const int _persistTtlMs = 12 * 60 * 60 * 1000;
  /// بيتفعّل بس لما التطبيق يستدعي load() (main.dart). في التستات اللي
  /// بتستخدم CartModel من غير تحميل مفيش أي كتابة على SharedPreferences.
  bool _persistEnabled = false;

  Map<String, dynamic> _lineToJson(CartLine l) => {
        'name': l.name,
        'desc': l.desc,
        'price': l.price,
        'qty': l.qty,
        'photo': l.photo,
        'shop': l.shop,
        'shop_id': l.shopId,
        'item_id': l.itemId,
        'option_ids': l.optionIds,
        'kind': l.kind,
        'offer_id': l.offerId,
        'provider_id': l.providerId,
        'provider_name': l.providerName,
        'name_ar': l.nameAr,
        'name_en': l.nameEn,
      };

  /// استرجاع السلة المحفوظة قبل أول فريم. أي خطأ (ملف تالف/إعدادات مش
  /// متاحة) معناه سلة فاضية — مش تطبيق واقع.
  Future<void> load() async {
    _persistEnabled = true;
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_kPersist);
      if (raw == null || raw.isEmpty) return;
      final data = jsonDecode(raw);
      if (data is! Map || data['v'] != 1) {
        await p.remove(_kPersist);
        return;
      }
      final at = (data['at'] as num?)?.toInt() ?? 0;
      final age = DateTime.now().millisecondsSinceEpoch - at;
      if (age < 0 || age > _persistTtlMs) {
        await p.remove(_kPersist);
        return;
      }
      // الملكية: setOwner هو الكاتب الوحيد. هنا بنقرر بس نستعيد ولا نمسح،
      // وما بنكتبش فوق قرار setOwner اللي اتاخد قبل التحميل.
      final saved = data['owner'];
      // سلة من نسخة قديمة مفيهاش مفتاح مالك بتتعامل كسلة ضيف (قرار 10
      // ديسمبر 2026): بتتبنّى لأول حساب يدخل الجهاز بنفس قاعدة سلة الضيف،
      // مش بتتمسح — وإلا أي مستخدم عنده سلة من النسخة اللي في السوق كان
      // هيلاقيها اختفت أول ما يفتح التحديث.
      final savedOwner =
          (saved is String && saved.isNotEmpty) ? saved : 'guest';
      if (_owner == null) {
        // الجلسة لسه ما عرّفتش مالكها (فشل شبكة عند الإقلاع): نحترم المالك
        // المحفوظ، وأول setOwner بعد كده هو اللي يقرر يكمّل أو يمسح.
        _owner = savedOwner;
      } else if (_owner != savedOwner && savedOwner != 'guest') {
        // سلة حساب تاني: تمسح. سلة الضيف بتتبنّى للحساب اللي دخل.
        await p.remove(_kPersist);
        return;
      }
      final restored = <String, CartLine>{};
      for (final x in ((data['lines'] as List?) ?? const []).whereType<Map>()) {
        final itemId = (x['item_id'] as num?)?.toInt() ?? 0;
        final rawQty = (x['qty'] as num?)?.toInt() ?? 0;
        final rawPrice = (x['price'] as num?)?.toInt() ?? 0;
        // سطر مكسور بيتصلّح مش بيترمي: صنف بكمية غلط أو سعر 0 كان بيختفي
        // بصمت من سلة محفوظة. الكمية بتتحصر في 1..50 والسالب بيبقى 0.
        if (itemId <= 0) continue;
        final qty = rawQty < 1 ? 1 : (rawQty > 50 ? 50 : rawQty);
        final price = rawPrice < 0 ? 0 : rawPrice;
        final kind = '${x['kind'] ?? 'shop'}';
        final line = CartLine(
          '${x['name'] ?? ''}',
          '${x['desc'] ?? ''}',
          price,
          qty: qty,
          photo: x['photo'] is String ? x['photo'] as String : null,
          shop: '${x['shop'] ?? ''}',
          shopId: (x['shop_id'] as num?)?.toInt() ?? 0,
          itemId: itemId,
          optionIds: [
            for (final o in ((x['option_ids'] as List?) ?? const []))
              if (o is num) o.toInt()
          ],
          kind: kind,
          offerId: (x['offer_id'] as num?)?.toInt() ?? 0,
          providerId: (x['provider_id'] as num?)?.toInt() ?? 0,
          providerName: '${x['provider_name'] ?? ''}',
          nameAr: x['name_ar'] is String ? x['name_ar'] as String : null,
          nameEn: x['name_en'] is String ? x['name_en'] as String : null,
        );
        final key = kind == 'pharmacy'
            ? _phK(line.providerId, line.offerId)
            : _k(line.shopId, line.name, line.optionIds, line.itemId);
        // سلة قديمة ممكن يكون فيها سطرين لنفس الصنف بأسماء مختلفة (قبل ما
        // المفتاح يبقى بالـid). بنجمع الكميات بدل ما نستبدل، وإلا كمية سطر بتضيع.
        final prev = restored[key];
        if (prev == null) {
          restored[key] = line;
        } else {
          // السقف 50 زي باقي المسارات: الدمج ما يعدّيش الحد اللي السيرفر بيرفضه.
          prev.qty = (prev.qty + line.qty).clamp(1, 50);
        }
      }
      if (restored.isEmpty) return;
      _lines
        ..clear()
        ..addAll(restored);
      notifyListeners();
    } catch (_) {/* سلة قديمة/تالفة: نبدأ من جديد */}
  }

  /// آخر محتوى اتكتب (من غير الطابع الزمني): تغيير عرضي زي ردود الصيدلية
  /// مش بيعيد كتابة السلة ولا بيطوّل عمرها.
  String? _lastSaved;
  /// طابور الكتابة: كل كتابة بتستنى اللي قبلها، فآخر كتابة هي اللي تكسب
  /// (من غير ترتيب، رد متأخر كان بيكتب نسخة قديمة فوق الجديدة).
  Future<void> _writeQueue = Future<void>.value();

  /// كتابة السلة الحالية. بتتنادى من notifyListeners فمفيش مسار تعديل بيفوتها.
  void _persist() {
    if (!_persistEnabled) return;
    final lines = [
      for (final l in _lines.values)
        if (l.itemId > 0) _lineToJson(l)
    ];
    final sig = jsonEncode({'owner': _owner, 'lines': lines});
    if (sig == _lastSaved) return; // نفس المحتوى: مفيش داعي لكتابة
    final body = jsonEncode({
      'v': 1,
      'at': DateTime.now().millisecondsSinceEpoch,
      'owner': _owner,
      'lines': lines,
    });
    final empty = lines.isEmpty;
    _writeQueue = _writeQueue.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        if (empty) {
          await p.remove(_kPersist);
        } else {
          await p.setString(_kPersist, body);
        }
        // بعد نجاح الكتابة بس: كتابة فاشلة بنفس المحتوى لازم تتعاد تاني.
        _lastSaved = sig;
      } catch (_) {
        // فشل الحفظ: الذاكرة لسه صح، والمحاولة الجاية بتكتب من جديد.
      }
    });
  }

  @override
  void notifyListeners() {
    super.notifyListeners();
    _persist();
  }

  /// True once the customer has accepted the captain's suggested fee.
  /// The order cannot be confirmed before this.
  bool feeAccepted = false;

  List<CartLine> get lines => _lines.values.toList();

  /// Shop names in the cart, in first-added order.
  List<String> get shops {
    final seen = <String>[];
    for (final l in _lines.values) {
      if (l.kind != 'shop') continue;
      if (!seen.contains(l.shop)) seen.add(l.shop);
    }
    return seen;
  }

  List<CartLine> linesFor(String shop) =>
      _lines.values.where((l) => l.shop == shop).toList();

  OrderStatus statusOf(String shop) =>
      _shopStatus[shop] ?? OrderStatus.newOrder;

  int shopSubtotal(String shop) =>
      linesFor(shop).fold(0, (s, l) => s + l.price * l.qty);

  bool get hasRejected =>
      shops.any((s) => statusOf(s) == OrderStatus.rejected);

  List<String> get rejectedShops =>
      shops.where((s) => statusOf(s) == OrderStatus.rejected).toList();

  /// Products payable to the shops directly — rejected shops excluded.
  int get payableProductsTotal => shops
      .where((s) => statusOf(s) != OrderStatus.rejected)
      .fold(0, (s, shop) => s + shopSubtotal(shop));

  int get count => _lines.values.fold(0, (s, l) => s + l.qty);

  /// إجمالي اللي في السلة للبادج: سطور المحلات + محطات الروشتات.
  /// مصدر واحد للشريط السفلي وهيدر الرئيسية والشريط العايم — عشان ما ينحرفوش
  /// تاني (عيب 8 ديسمبر 2026: الأيقونة كانت بتعدّ السطور بس والروشتة ما بتحسبش).
  int get totalCount => count + rxCount;

  // ---- محطات الروشتات: بتيجي من سلة السيرفر (cart_rx_items) وبتتخزن هنا
  // كمرآة بس، عشان شريط السلة العايم يعدّها ويجمعها. الإضافة/الإزالة نفسها
  // لسه على السيرفر ومتقفلة بفلاج rxEnabled.
  List<Map> _rxReplies = const [];
  List<Map> get rxReplies => _rxReplies;

  void setRxReplies(List<Map> r) {
    _rxReplies = List<Map>.from(r);
    notifyListeners();
  }

  /// عدد محطات الروشتات في السلة (سطر لكل محطة).
  int get rxCount => _rxReplies.length;

  /// قيمة محطة روشتة: الإجمالي لو السيرفر بعته، وإلا مجموع سطورها.
  static double rxStationValue(Map r) {
    final t = r['total'] ?? r['items_total'] ?? r['lines_total'];
    if (t is num) return t.toDouble();
    var s = 0.0;
    for (final l in ((r['lines'] as List?) ?? const [])) {
      if (l is Map) {
        final v = l['line_total'] ?? l['total'];
        if (v is num) s += v.toDouble();
      }
    }
    return s;
  }

  int get rxTotal =>
      _rxReplies.fold(0.0, (s, r) => s + rxStationValue(r)).round();

  /// إجمالي المنتجات اللي بيتعرض على شريط السلة: المحلات (بدون المرفوض) +
  /// سطور الصيدلية. الأجرة مش داخلة — دي بتتحدد بعد الطلب.
  int get payableAllTotal =>
      payableProductsTotal +
      pharmacyLines.fold(0, (s, l) => s + l.price * l.qty);

  /// Cash on delivery = the captain's delivery fee ONLY.
  /// Product prices are paid to the shops directly, outside the app.

  bool get canConfirm => feeAccepted && _lines.isNotEmpty;

  /// Lines are keyed by shop + item (two shops may sell an item with the same name).
  /// المفتاح بالـid مش بالاسم (بند هالة ٢): الاسم بيتغير مع اللغة، فالـid هو
  /// الهوية الثابتة. أصناف الديمو اللي مالهاش id (0) بتفضل بالاسم.
  static String _k(int shopId, String name, [List<int> opts = const [], int itemId = 0]) {
    final o = [...opts]..sort();
    final who = itemId > 0 ? '#$itemId' : name;
    return o.isEmpty ? '$shopId|$who' : '$shopId|$who|${o.join(',')}';
  }

  /// تفريغ السلة بالكامل: السطور + رسم التوصيل + ردود الصيدلية وحالة المحل
  /// ومهل الرد. لازم كلهم مع بعض — تفريغ السطور لوحده بينقل حالة محل أو ردود
  /// صيدلية من حساب لحساب. ملكية السلة بتتحدد في setOwner.
  void clear() {
    final empty = _lines.isEmpty &&
        _rxReplies.isEmpty &&
        _shopStatus.isEmpty &&
        _replyMinutes.isEmpty &&
        !feeAccepted &&
        _pharmacyKeys.isEmpty;
    if (empty) return;
    _rxReplies = const [];
    _lines.clear();
    _shopStatus.clear();
    _replyMinutes.clear();
    feeAccepted = false;
    // مفاتيح إرسال الصيدلية (idempotency) بتتمسح مع الحالة: مفتاح قديم رجع
    // مع حساب تاني = نفس المفتاح بجسم مختلف، والسيرفر بيرد 422 والشاشة ماسكة
    // 409 بس، فالعميل يتقفل عليه الطلب من الصيدلية دي.
    _pharmacyKeys.clear();
    notifyListeners();
  }

  /// ربط السلة بالحساب الحالي. القاعدة:
  /// - null (خروج): السلة بتتمسح.
  /// - 'guest': وضع الضيف. ضيف بعد حساب A ما يشوفش سلة A، وضيف بعد ضيف بيكمّل.
  /// - حساب: لو المالك السابق 'guest' بتتبنّى (سلة الضيف تكمّل معاه)،
  ///   ولو حساب تاني بتتمسح.
  /// سلة من نسخة قديمة مفيهاش مفتاح مالك ما بتوصلش هنا كسلة مجهولة: load()
  /// بيحطها 'guest' فبتتبنّى لأول حساب يدخل (قرار 10 ديسمبر 2026).
  void setOwner(String? owner) {
    if (owner == null) {
      _owner = null;
      clear();
      return;
    }
    final prev = _owner;
    final bool keep;
    if (prev == null) {
      keep = false; // مجهولة/قديمة
    } else if (prev == owner) {
      keep = true;
    } else if (prev == 'guest') {
      keep = owner != 'guest';
    } else {
      keep = false;
    }
    if (!keep) clear();
    _owner = owner;
    _persist();
  }

  /// كمية الصنف في السلة (مجموع كل اختياراته).
  int qtyOf(String name, {int shopId = 0, int itemId = 0}) => _lines.values
      .where((l) =>
          l.kind == 'shop' &&
          l.shopId == shopId &&
          (itemId > 0 ? l.itemId == itemId : l.name == name))
      .fold(0, (s, l) => s + l.qty);

  /// ينقص واحد من آخر سطر اتضاف للصنف ده (لما الصنف له اختيارات متعددة).
  void decItem(String name, {int shopId = 0, int itemId = 0}) {
    final ls = _lines.values
        .where((l) =>
            l.kind == 'shop' &&
            l.shopId == shopId &&
            (itemId > 0 ? l.itemId == itemId : l.name == name))
        .toList();
    if (ls.isEmpty) return;
    setQtyLine(ls.last, ls.last.qty - 1);
  }

  void setQtyLine(CartLine l, int qty) {
    if (qty <= 0) {
      _lines.remove(l.key);
    } else {
      _lines[l.key]?.qty = _capQty(qty);
    }
    notifyListeners();
  }

  void acceptFee() {
    feeAccepted = true;
    notifyListeners();
  }

  void add(MenuItem item,
      {String shop = 'بيتزا كينج', int shopId = 0, List<int> optionIds = const [], int extra = 0, String optionsLabel = ''}) {
    final k = _k(shopId, item.name, optionIds, item.id);
    final line = _lines[k];
    if (line == null) {
      _lines[k] = CartLine(item.name, optionsLabel.isEmpty ? item.description : optionsLabel, item.price + extra,
          optionIds: optionIds,
          icon: item.icon, from: item.from, to: item.to,
          photo: item.images.isEmpty ? null : item.images.first,
          shop: shop, shopId: shopId, itemId: item.id,
          nameAr: item.nameAr, nameEn: item.nameEn);
    } else {
      line.qty = _capQty(line.qty + 1);
    }
    notifyListeners();
  }

  void setQty(String name, int qty, {int shopId = 0, int itemId = 0}) {
    final k = _k(shopId, name, const [], itemId);
    if (qty <= 0) {
      _lines.remove(k);
    } else {
      _lines[k]?.qty = _capQty(qty);
    }
    notifyListeners();
  }

  /// Demo journey from the brief: Pizza King accepted (margherita 110 +
  /// ftira x2 80 = 190) and كبابجي الحاتي rejected (كباب مشكل 160,
  /// excluded from the payable total). The captain suggests a 25 ج fee,
  /// not yet accepted. All values come from DemoOrder (data.dart) —
  /// nothing is hardcoded here.
  void fillDemoOrder() {
    _lines.clear();
    _shopStatus.clear();
    _replyMinutes.clear();
    for (final l in DemoOrder.demoLines) {
      _lines[_k(0, l.$1)] = CartLine(l.$1, l.$2, l.$3,
          qty: l.$4, photo: l.$6, shop: l.$5);
    }
    _shopStatus.addAll(DemoOrder.demoShopStatuses);
    _replyMinutes.addAll(DemoOrder.demoReplyMinutes);
    feeAccepted = false;
    notifyListeners();
  }

  /// Drop demo lines (itemId 0: demo menu items) on live login,
  /// so the live checkout never sends a line the server does not know.
  void dropDemoLines() {
    _lines.removeWhere((_, l) => l.itemId == 0);
    notifyListeners();
  }

  // ---- سطور الصيدلية: نفس السلة المشتركة، نوع المزوّد بيفرّقها عن المحلات.
  static String _phK(int providerId, int offerId) => 'ph|$providerId|$offerId';

  List<CartLine> get shopLines =>
      _lines.values.where((l) => l.kind == 'shop').toList();

  List<CartLine> get pharmacyLines =>
      _lines.values.where((l) => l.kind == 'pharmacy').toList();

  /// الصيدليات اللي ليها سطور، بترتيب أول إضافة.
  List<int> get pharmacyProviderIds {
    final seen = <int>[];
    for (final l in _lines.values) {
      if (l.kind == 'pharmacy' && !seen.contains(l.providerId)) {
        seen.add(l.providerId);
      }
    }
    return seen;
  }

  List<CartLine> pharmacyLinesFor(int providerId) => _lines.values
      .where((l) => l.kind == 'pharmacy' && l.providerId == providerId)
      .toList();

  int pharmacyQtyOf(int providerId, int offerId) =>
      _lines[_phK(providerId, offerId)]?.qty ?? 0;

  int pharmacySubtotalById(int providerId) =>
      pharmacyLinesFor(providerId).fold(0, (s, l) => s + l.price * l.qty);

  /// إضافة/تعديل كمية منتج صيدلية في نفس سلة التطبيق. qty <= 0 بيشيل السطر.
  void setPharmacyQty(
      {required int providerId,
      required String providerName,
      required int offerId,
      required String name,
      required int price,
      String? photo,
      String desc = '',
      int qty = 1,
      String? nameAr,
      String? nameEn}) {
    final k = _phK(providerId, offerId);
    if (qty <= 0) {
      _lines.remove(k);
    } else {
      final line = _lines[k];
      if (line == null) {
        _lines[k] = CartLine(name, desc, price,
            kind: 'pharmacy',
            offerId: offerId,
            providerId: providerId,
            providerName: providerName,
            photo: photo,
            qty: _capQty(qty),
            icon: Icons.medication_outlined,
            from: const Color(0xFF0E9F6E),
            to: const Color(0xFF047857),
            shop: providerName.trim().startsWith('صيدلية')
                ? providerName.trim()
                : trArgs('صيدلية {0}', [providerName.trim()]),
            shopId: providerId,
            itemId: offerId,
            nameAr: nameAr,
            nameEn: nameEn);
      } else {
        line.qty = _capQty(qty);
        // سطر موجود بيتحدّث اسمه كمان، وإلا سطر قديم يفضل عربي في الإنجليزي.
        line.name = name;
        line.nameAr = nameAr;
        line.nameEn = nameEn;
        line.price = price;
      }
    }
    notifyListeners();
  }

  void clearPharmacy(int providerId) {
    for (final l in pharmacyLinesFor(providerId)) {
      _lines.remove(_phK(providerId, l.offerId));
    }
    notifyListeners();
  }

  /// تفريغ سطور المحلات بس (بعد ما طلب المحل ينجح) — سطور الصيدلية بتفضل
  /// في السلة لحد ما طلبها هو يتبعت.
  void clearShopLines() {
    _lines.removeWhere((_, l) => l.kind == 'shop');
    _rxReplies = const [];
    _shopStatus.clear();
    _replyMinutes.clear();
    feeAccepted = false;
    notifyListeners();
  }
}
