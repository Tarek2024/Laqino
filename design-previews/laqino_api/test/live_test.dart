// Live test against a seeded TEST instance (never production):  API_URL=http://127.0.0.1:8700 dart test
import 'dart:io';
import 'package:laqino_api/laqino_api.dart';
import 'package:test/test.dart';

void main() {
  final url = Platform.environment['API_URL'];
  final skip = url == null ? 'set API_URL to a seeded test instance' : null;
  test('login, shops, menu, cart, checkout, order', () async {
    final api = LaqinoApi(base: url);
    await api.login('01090001001', 'test1234');
    expect((await api.me())['role'], 'customer');
    final shops = await api.shops();
    expect(shops.length, greaterThanOrEqualTo(4));
    final m1 = await api.menu(shops[0].id), m2 = await api.menu(shops[1].id);
    expect(m1, isNotEmpty);
    await api.clearCart();
    await api.addToCart(shops[0].id, m1.first.id, qty: 2);
    await api.addToCart(shops[1].id, m2.first.id);
    final cart = await api.cart();
    expect(cart.shops.length, 2);
    expect(cart.itemsTotal, m1.first.price * 2 + m2.first.price);
    final r = await api.checkout('عمارة 5 شقة 3', 'k-${DateTime.now().microsecondsSinceEpoch}');
    final o = await api.cartOrder(r['id']);
    expect(o.status, 'searching');
    expect(o.stops.length, 2);
    expect(o.deliveryCode, isNotNull);
    expect(() => LaqinoApi(base: url).login('01090001001', 'wrong'), throwsA(isA<ApiError>()));
  }, skip: skip);
}
