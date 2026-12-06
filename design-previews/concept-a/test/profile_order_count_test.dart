// عدّاد «طلب» في البروفايل لازم يعدّ طلبات السلة كمان، مش طلبات التوصيل بس.
//   flutter test test/profile_order_count_test.dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';

http.Response _j(String b) => http.Response.bytes(utf8.encode(b), 200,
    headers: {'content-type': 'application/json; charset=utf-8'});

const _cartOrder = '{"id":9,"status":"searching","items_total":90,"stops":[]}';

void main() {
  tearDown(() {
    live.active = false;
    live.client = api.LaqinoApi(base: 'http://127.0.0.1:9');
  });

  Future<int?> countWith({required String delivery, String? cart}) async {
    live.active = true;
    live.client = api.LaqinoApi(
        base: 'http://127.0.0.1:9',
        client: MockClient((req) async {
          if (req.url.path.endsWith('/delivery/orders')) return _j(delivery);
          if (req.url.path.endsWith('/cart/orders')) {
            return cart == null ? http.Response('{"error":"off"}', 404) : _j(cart);
          }
          return _j('[]');
        }));
    await live.loadProfile();
    return live.orderCount;
  }

  test('عميل طلبه الوحيد من السلة: العدد 1 مش 0', () async {
    expect(await countWith(delivery: '[]', cart: '[$_cartOrder]'), 1);
  });
  test('طلبات توصيل + طلبات سلة: بيتجمعوا', () async {
    expect(await countWith(delivery: '[{"id":1},{"id":2}]', cart: '[$_cartOrder]'), 3);
  });
  test('السلة مقفولة (404): طلبات التوصيل زي ما هي', () async {
    expect(await countWith(delivery: '[{"id":1}]'), 1);
  });
}
