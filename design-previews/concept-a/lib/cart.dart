import 'package:flutter/material.dart';
import 'data.dart';

class CartLine {
  final String name;
  final String desc;
  final int price;
  final IconData icon;
  final Color from;
  final Color to;
  final String? photo;
  int qty;
  CartLine(this.name, this.desc, this.price, this.icon, this.from, this.to,
      {this.qty = 1, this.photo});
}

class CartModel extends ChangeNotifier {
  final Map<String, CartLine> _lines = {};
  bool promoApplied = false;

  List<CartLine> get lines => _lines.values.toList();
  int get count => _lines.values.fold(0, (s, l) => s + l.qty);
  int get subtotal =>
      _lines.values.fold(0, (s, l) => s + l.price * l.qty);
  int get deliveryFee => _lines.isEmpty ? 0 : 10;
  int get discount => promoApplied ? 95 : 0;
  int get total => (subtotal + deliveryFee - discount).clamp(0, 1 << 30);

  int qtyOf(String name) => _lines[name]?.qty ?? 0;

  void add(MenuItem item) {
    final line = _lines[item.name];
    if (line == null) {
      _lines[item.name] = CartLine(item.name, item.desc, item.price,
          item.icon, item.from, item.to, photo: item.photo);
    } else {
      line.qty++;
    }
    notifyListeners();
  }

  void addAd(MarketAd ad) {
    final line = _lines[ad.title];
    if (line == null) {
      _lines[ad.title] = CartLine(ad.title, ad.cat, ad.price, ad.icon,
          ad.from, ad.to, photo: ad.photo);
    } else {
      line.qty++;
    }
    notifyListeners();
  }

  void setQty(String name, int qty) {
    if (qty <= 0) {
      _lines.remove(name);
    } else {
      _lines[name]!.qty = qty;
    }
    notifyListeners();
  }

  void applyPromo(String code) {
    promoApplied = code.trim().toUpperCase() == 'PIZZA50';
    notifyListeners();
  }

  /// Fills the exact demo order from the brief:
  /// margherita (medium + extra cheese) 110 + ftira x2 80 = 190.
  void fillDemoOrder() {
    _lines.clear();
    _lines['مارجريتا (وسط + جبنة زيادة)'] = CartLine(
        'مارجريتا (وسط + جبنة زيادة)',
        'بيتزا كينج • وسط 30 سم',
        110,
        Icons.local_pizza_outlined,
        const Color(0xFFFF6B00),
        const Color(0xFFC2410C),
        photo: 'assets/img/pizza.jpg');
    _lines['فطير مشكل'] = CartLine('فطير مشكل', 'بيتزا كينج • فطير',
        40, Icons.cake_outlined, const Color(0xFFEC4899), const Color(0xFF9D174D),
        qty: 2, photo: 'assets/img/pizza3.jpg');
    promoApplied = true;
    notifyListeners();
  }

  void clear() {
    _lines.clear();
    promoApplied = false;
    notifyListeners();
  }
}
