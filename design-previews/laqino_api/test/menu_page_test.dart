// منيو المحل: السيرفر بيرفض limit>60 بـ400 "معاملات تحميل المنيو غير صالحة"
// (shop_delivery.py: _query_int("limit", 40, 1, 60))، والرد فيه has_more/offset.
// التست ده بيمثّل السيرفر بنفس الشرط، فالعميل اللي بيبعت limit=200 بيرجع منه
// فاضي/خطأ، واللي بيقسّم على صفحات بيجيب الـ66 صنف كلهم.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:laqino_api/laqino_api.dart';
import 'package:test/test.dart';

void main() {
  // رقم السيرفر نفسه (shop_delivery.py: limit من 1 لـ60).
  const serverMaxLimit = 60;

  test('menuPage keeps every request inside the server limit and pages the rest',
      () async {
    final urls = <String>[];
    final all = [
      for (var i = 1; i <= 66; i++)
        {
          'id': i,
          'name_ar': 'صنف $i',
          'name_en': null,
          'description': '',
          'price': 10,
          'category_id': 13,
          'image_ids': <int>[],
          'options': <Map>[],
        }
    ];
    final client = MockClient((req) async {
      urls.add(req.url.toString());
      final limit =
          int.tryParse(req.url.queryParameters['limit'] ?? '') ?? 40;
      if (limit < 1 || limit > 60) {
        return http.Response(
            jsonEncode(
                {'error': 'معاملات تحميل المنيو غير صالحة', 'code': 'bad_request'}),
            400,
            headers: {'content-type': 'application/json'});
      }
      final off = int.parse(req.url.queryParameters['offset'] ?? '0');
      final slice = all.skip(off).take(limit).toList();
      return http.Response(
          jsonEncode({
            'enabled': true,
            'shop': {'id': 6, 'name': 'Pizza king'},
            'categories': [
              {'id': 13, 'name_ar': 'ركن البيتزا', 'name_en': null, 'sort': 1}
            ],
            'items': slice,
            'total_items': all.length,
            'limit': limit,
            'offset': off,
            'has_more': off + slice.length < all.length,
          }),
          200,
          headers: {'content-type': 'application/json'});
    });

    final api = LaqinoApi(base: 'http://127.0.0.1:9', client: client);
    final page = await api.menuPage(6);

    expect(page.items.length, 66, reason: 'كل أصناف المحل لازم تتحمّل');
    expect(page.total, 66);
    expect(page.categories.single.nameAr, 'ركن البيتزا');
    expect(page.hasMore, isFalse);

    final limits = [
      for (final u in urls) int.parse(Uri.parse(u).queryParameters['limit']!)
    ];
    expect(limits.every((l) => l <= serverMaxLimit), isTrue,
        reason: 'مفيش طلب يعدي حد السيرفر (60): $limits');
    final offsets = [
      for (final u in urls) int.parse(Uri.parse(u).queryParameters['offset']!)
    ];
    expect(offsets, [0, 60], reason: 'الصفحة التانية بتبدأ من 60');

    // limit أكبر من حد السيرفر بيتقص بدل ما يرجّع 400
    urls.clear();
    final wide = await api.menuPage(6, limit: 500);
    expect(wide.items.length, 66);
    expect(
        urls.every((u) =>
            int.parse(Uri.parse(u).queryParameters['limit']!) <=
            serverMaxLimit),
        isTrue);

    // البحث والأقسام بيتبعتوا على السيرفر مع نفس الحد
    urls.clear();
    final filtered = await api.menuPage(6, categoryId: 13, q: 'بيتزا');
    expect(filtered.items, isNotEmpty);
    for (final u in urls) {
      final qp = Uri.parse(u).queryParameters;
      expect(qp['category_id'], '13');
      expect(qp['q'], 'بيتزا');
      expect(int.parse(qp['limit']!), lessThanOrEqualTo(serverMaxLimit));
    }
  });
}
