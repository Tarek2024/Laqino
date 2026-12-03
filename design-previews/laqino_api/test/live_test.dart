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
    expect(o.createdAt, greaterThan(0));
    expect(o.courierName, isNull); // no courier yet
    expect(LaqinoApi.cartReplyMinutesDefault, 30);
    await api.cancelOrder(o.id); // leave no open order behind (the server caps them)
    expect(() => LaqinoApi(base: url).login('01090001001', 'wrong'), throwsA(isA<ApiError>()));
  }, skip: skip);

  test('full trip: shops accept, courier proposes, customer approves fare, pick, deliver', () async {
    final cust = LaqinoApi(base: url); await cust.login('01090001001', 'test1234');
    final cour = LaqinoApi(base: url); await cour.login('01090002001', 'test1234');
    final shopTok = <int, LaqinoApi>{};
    for (final sid in [1, 2]) { shopTok[sid] = LaqinoApi(base: url); await shopTok[sid]!.login('0109000000$sid', 'test1234'); }
    await cust.clearCart();
    final m1 = await cust.menu(1), m2 = await cust.menu(2);
    await cust.addToCart(1, m1.first.id); await cust.addToCart(2, m2.first.id);
    final r = await cust.checkout('عمارة 5 شقة 3', 'trip-${DateTime.now().microsecondsSinceEpoch}');
    final oid = r['id'] as int;
    for (final sid in [1, 2]) {
      for (final s in await shopTok[sid]!.raw('GET', '/cart/shop/$sid/stops') as List) {
        if (s['order_id'] == oid && s['status'] == 'new') await shopTok[sid]!.raw('POST', '/cart/shop/$sid/stops/${s['stop_id']}/accept', {});
      }
    }
    await cour.raw('POST', '/courier/online', {'online': true}); await cour.raw('POST', '/courier/heartbeat', {});
    await cour.raw('POST', '/cart/courier/$oid/accept', {});
    await cour.raw('POST', '/cart/courier/$oid/fare', {'fee': 30});
    var o = await cust.cartOrder(oid);
    expect(o.fareStatus, 'proposed'); expect(o.fee, 30);
    expect(o.courierName, isNotNull); // assigned courier visible to the customer
    await cust.approveFare(oid);
    o = await cust.cartOrder(oid);
    expect(o.fareStatus, 'approved');
    for (final s in o.stops) { await cour.raw('POST', '/cart/courier/$oid/stops/${s.id}/picked', {}); }
    await cour.raw('POST', '/cart/courier/$oid/advance', {'to': 'heading_customer'});
    await cour.raw('POST', '/cart/courier/$oid/advance', {'to': 'arrived'});
    await cour.raw('POST', '/cart/courier/$oid/handover', {'code': o.deliveryCode});
    expect((await cust.cartOrder(oid)).status, 'completed');
  }, skip: skip);

  test('market: categories and approved listings with images', () async {
    final api = LaqinoApi(base: url);
    final cats = await api.categories();
    expect(cats.where((c) => c.section == 'souq' && c.parentId != null), isNotEmpty);
    final l = await api.listings();
    expect(l, isNotEmpty);
    expect(l.first.imageIds, isNotEmpty);
    expect(api.listingImageUrl(l.first.id, l.first.imageIds.first), contains('/api/listings/'));
  }, skip: skip);

  test('pharmacy: prescriptions with approved offers', () async {
    final api = LaqinoApi(base: url);
    await api.login('01090001001', 'test1234');
    final rx = await api.prescriptions();
    expect(rx, isNotEmpty);
    final first = rx.first;
    expect(first.offers.length, greaterThanOrEqualTo(2));
    expect(first.offers.first.pharmacy, isNotEmpty);
    expect(first.offers.first.price, greaterThan(0));
    expect(first.stage, isNotEmpty);
  }, skip: skip);

  test('profile: me fields and orders list', () async {
    final api = LaqinoApi(base: url);
    await api.login('01090001001', 'test1234');
    final me = await api.me();
    expect(me['name'], isNotEmpty);
    expect(me['phone'], '01090001001');
    expect(me['role'], 'customer');
    expect(await api.cartOrders(), isA<List<CartOrder>>());
    await api.logout();
    expect(api.token, isNull);
  }, skip: skip);
}
