import 'package:flutter/material.dart';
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
      required this.shop});
}

class CartModel extends ChangeNotifier {
  final Map<String, CartLine> _lines = {};
  final Map<String, OrderStatus> _shopStatus = {};
  final Map<String, int> _replyMinutes = {};

  /// The captain's suggested delivery fee for this journey (Cairo).
  /// It is NOT a fixed fee — the captain suggests it and the customer
  /// approves it once. Single source: DemoOrder.captainSuggestedFee.
  static const int suggestedFee = DemoOrder.captainSuggestedFee;

  /// Per-shop reply deadline, in minutes. Single source:
  /// DemoOrder.replyDeadlineMinutes.
  static const int replyDeadlineMinutes = DemoOrder.replyDeadlineMinutes;

  /// The literal line the summary shows for the fee before the customer
  /// accepts the captain's suggestion.
  static const String feePendingLabel = 'تتحدد بعد قبول المندوب';

  /// Minutes each shop took to reply in the demo journey
  /// (0 = not replied yet).
  int replyMinutesOf(String shop) => _replyMinutes[shop] ?? 0;

  /// True once the customer has accepted the captain's suggested fee.
  /// The order cannot be confirmed before this.
  bool feeAccepted = false;

  List<CartLine> get lines => _lines.values.toList();

  /// Shop names in the cart, in first-added order.
  List<String> get shops {
    final seen = <String>[];
    for (final l in _lines.values) {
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

  /// Cash on delivery = the captain's delivery fee ONLY.
  /// Product prices are paid to the shops directly, outside the app.
  int get codAmount => suggestedFee;

  bool get canConfirm => feeAccepted && _lines.isNotEmpty;

  /// Lines are keyed by shop + item (two shops may sell an item with the same name).
  static String _k(int shopId, String name) => '$shopId|$name';

  int qtyOf(String name, {int shopId = 0}) => _lines[_k(shopId, name)]?.qty ?? 0;

  void acceptFee() {
    feeAccepted = true;
    notifyListeners();
  }

  void add(MenuItem item, {String shop = 'بيتزا كينج', int shopId = 0}) {
    final line = _lines[_k(shopId, item.name)];
    if (line == null) {
      _lines[_k(shopId, item.name)] = CartLine(item.name, item.description, item.price,
          icon: item.icon, from: item.from, to: item.to,
          photo: item.images.isEmpty ? null : item.images.first,
          shop: shop, shopId: shopId, itemId: item.id);
    } else {
      line.qty++;
    }
    notifyListeners();
  }

  void addAd(MarketAd ad) {
    final line = _lines[_k(0, ad.title)];
    if (line == null) {
      _lines[_k(0, ad.title)] = CartLine(ad.title, ad.cat, ad.price,
          icon: ad.icon, from: ad.from, to: ad.to,
          photo: ad.photo, shop: 'السوق');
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

  /// Drop demo lines (itemId 0: market ads + demo menu items) on live login,
  /// so the live checkout never sends a line the server does not know.
  void dropDemoLines() {
    _lines.removeWhere((_, l) => l.itemId == 0);
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    _shopStatus.clear();
    _replyMinutes.clear();
    feeAccepted = false;
    notifyListeners();
  }
}
