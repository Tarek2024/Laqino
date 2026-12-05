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
  final String name;
  final String desc;
  final int price;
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
      required this.shop});

  String get key => CartModel._k(shopId, name, optionIds);
}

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

  /// مفاتيح إرسال طلبات الصيدليات: مفتاح لكل صيدلية على حدة، مبني على
  /// (الصيدلية + بصمة محتوى سلتها). بيفضل نفسه على إعادة المحاولة بعد رد ضايع
  /// (فمفيش طلب مكرر ولا أجرة توصيل تانية)، وبيتجدد أول ما المحتوى يتغير،
  /// وبيتشال بعد نجاح الطلب عشان الطلب الجاي يبقى طلب جديد.
  final Map<String, String> _pharmacyKeys = {};

  String pharmacyRequestKeyFor(int providerId, String fingerprint) {
    final k = '$providerId|$fingerprint';
    return _pharmacyKeys.putIfAbsent(
        k, () => 'ph-$providerId-${DateTime.now().microsecondsSinceEpoch}');
  }

  void clearPharmacyRequestKey(int providerId, String fingerprint) =>
      _pharmacyKeys.remove('$providerId|$fingerprint');

  void resetPharmacyRequestKeys() => _pharmacyKeys.clear();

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
  static String _k(int shopId, String name, [List<int> opts = const []]) {
    final o = [...opts]..sort();
    return o.isEmpty ? '$shopId|$name' : '$shopId|$name|${o.join(',')}';
  }

  /// كمية الصنف في السلة (مجموع كل اختياراته).
  int qtyOf(String name, {int shopId = 0}) => _lines.values
      .where((l) => l.kind == 'shop' && l.shopId == shopId && l.name == name)
      .fold(0, (s, l) => s + l.qty);

  /// ينقص واحد من آخر سطر اتضاف للصنف ده (لما الصنف له اختيارات متعددة).
  void decItem(String name, {int shopId = 0}) {
    final ls = _lines.values
        .where((l) => l.kind == 'shop' && l.shopId == shopId && l.name == name)
        .toList();
    if (ls.isEmpty) return;
    setQtyLine(ls.last, ls.last.qty - 1);
  }

  void setQtyLine(CartLine l, int qty) {
    if (qty <= 0) {
      _lines.remove(l.key);
    } else {
      _lines[l.key]?.qty = qty;
    }
    notifyListeners();
  }

  void acceptFee() {
    feeAccepted = true;
    notifyListeners();
  }

  void add(MenuItem item,
      {String shop = 'بيتزا كينج', int shopId = 0, List<int> optionIds = const [], int extra = 0, String optionsLabel = ''}) {
    final k = _k(shopId, item.name, optionIds);
    final line = _lines[k];
    if (line == null) {
      _lines[k] = CartLine(item.name, optionsLabel.isEmpty ? item.description : optionsLabel, item.price + extra,
          optionIds: optionIds,
          icon: item.icon, from: item.from, to: item.to,
          photo: item.images.isEmpty ? null : item.images.first,
          shop: shop, shopId: shopId, itemId: item.id);
    } else {
      line.qty++;
    }
    notifyListeners();
  }

  void setQty(String name, int qty, {int shopId = 0}) {
    if (qty <= 0) {
      _lines.remove(_k(shopId, name));
    } else {
      _lines[_k(shopId, name)]!.qty = qty;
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
      int qty = 1}) {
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
            qty: qty,
            icon: Icons.medication_outlined,
            from: const Color(0xFF0E9F6E),
            to: const Color(0xFF047857),
            shop: providerName.trim().startsWith('صيدلية')
                ? providerName.trim()
                : trArgs('صيدلية {0}', [providerName.trim()]),
            shopId: providerId,
            itemId: offerId);
      } else {
        line.qty = qty;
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

  void clear() {
    _rxReplies = const [];
    _lines.clear();
    _shopStatus.clear();
    _replyMinutes.clear();
    feeAccepted = false;
    notifyListeners();
  }
}
