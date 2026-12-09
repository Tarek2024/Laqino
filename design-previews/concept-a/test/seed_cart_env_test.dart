import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';

Future<dynamic> _raw(String url, String method, String path,
    {String? token, Map? body}) async {
  final c = HttpClient();
  final req = await c.openUrl(method, Uri.parse('$url/api$path'));
  req.headers.set('Content-Type', 'application/json');
  if (token != null) req.headers.set('Authorization', 'Bearer $token');
  if (body != null) {
    final b = utf8.encode(jsonEncode(body));
    req.contentLength = b.length;
    req.add(b);
  }
  final res = await req.close();
  final txt = await res.transform(utf8.decoder).join();
  c.close();
  if (res.statusCode >= 400) throw StateError('$method $path -> ${res.statusCode}: $txt');
  return jsonDecode(txt);
}

void main() {
  final hasUrl = Platform.environment['API_URL'] != null;
  // بدون API_URL (السويت العادية/CI بدون سيرفر) الملف ده بيتخطى — بيجهّز سيرفر تجريبي بس.
  test('seed cart', () async {
    final url = Platform.environment['API_URL']!;
    final adm = api.LaqinoApi(base: url);
    await adm.login('01000000001', 'adminpass1');
    // عقد 8 ديسمبر 2026: الحساب الجديد region_id NULL، فأي سلة/طلب بيرجع 403 REGION_REQUIRED.
    // بنجيب مركز حقيقي من شجرة المناطق بدل ما نفترض رقم ثابت.
    final rootId = ((await _raw(url, 'GET', '/regions') as List).first as Map)['id'] as int;
    final govs = (await _raw(url, 'GET', '/regions?parent_id=$rootId') as List).cast<Map>();
    final marks = govs.isEmpty
        ? <Map>[]
        : (await _raw(url, 'GET', '/regions?parent_id=${govs.first['id']}') as List).cast<Map>();
    final regId = marks.isNotEmpty
        ? marks.first['id'] as int
        : (govs.isNotEmpty ? govs.first['id'] as int : rootId);
    await _raw(url, 'POST', '/admin/shops-settings', token: adm.token, body: {'enabled': true});
    await _raw(url, 'POST', '/admin/region-fees', token: adm.token, body: {'region_id': regId, 'fee': 30});
    final st = (DateTime.now().millisecondsSinceEpoch % 10000000).toString().padLeft(7, '0');
    final custPhone = '0111$st';
    final cust = api.LaqinoApi(base: url);
    await cust.register(custPhone, 'عميل السلة', 'password1');
    await cust.login(custPhone, 'password1');
    await _raw(url, 'POST', '/me/region', token: cust.token, body: {'region_id': regId});
    final kPhone = '0112$st';
    final cour = api.LaqinoApi(base: url);
    await cour.register(kPhone, 'مندوب السلة', 'password1');
    await cour.login(kPhone, 'password1');
    final f1 = await cour.uploadFileBase64(_png);
    final f2 = await cour.uploadFileBase64(_png);
    await cour.courierApply(regionId: regId, idFrontFileId: f1, idBackFileId: f2);
    final cList = (await _raw(url, 'GET', '/admin/couriers', token: adm.token) as List).cast<Map>();
    final me = cList.firstWhere((x) => x['phone'] == kPhone);
    await _raw(url, 'POST', '/admin/couriers/${me['user_id']}/review', token: adm.token, body: {'status': 'approved'});
    await cour.courierTopup(amount: 200, transferRef: 'seed$st');
    for (final tp in ((await _raw(url, 'GET', '/admin/topups', token: adm.token)) as List).cast<Map>()) {
      if (tp['status'] != 'approved') {
        await _raw(url, 'POST', '/admin/topups/${tp['id']}/review', token: adm.token, body: {'status': 'approved'});
      }
    }
    final shops = <Map>[];
    for (var i = 0; i < 2; i++) {
      final sPhone = '0113${st.substring(0, 6)}$i';
      final s = api.LaqinoApi(base: url);
      await s.register(sPhone, 'صاحب محل $i', 'password1');
      await s.login(sPhone, 'password1');
      final ap = await s.shopApply(typeId: 1, nameAr: 'مطعم سلة $i', address: 'شارع النصر $i', phone: sPhone, regionId: regId);
      final sid = ap['id'] as int;
      await _raw(url, 'POST', '/admin/shops/$sid/review', token: adm.token, body: {'status': 'approved'});
      await s.ownerShopSetOpen(sid, true);
      final it = await s.ownerShopAddItem(sid, nameAr: 'بيتزا $i', price: 90);
      shops.add({'phone': sPhone, 'password': 'password1', 'shop_id': sid, 'item_id': it['id'] as int});
    }
    final seed = {
      'customer': {'phone': custPhone, 'password': 'password1'},
      'courier': {'phone': kPhone, 'password': 'password1'},
      'shops': shops,
    };
    final out = Platform.environment['CART_SEED'] ?? '/tmp/cartseed.json';
    File(out).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(seed));
    print('SEED OK ${jsonEncode(seed)}');
  }, skip: !hasUrl ? 'محتاج API_URL (سيرفر تجريبي)' : false);
}
