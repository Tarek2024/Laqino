// لغة الواجهة بتروح للسيرفر في هيدر X-Lang مع كل طلب (مكان واحد: LaqinoApi._callRes):
//   - LaqinoApi.lang = 'ar' أو 'en' → كل طلب بيحمل الهيدر بالقيمة دي.
//   - lang = null → مفيش هيدر خالص (مايتغيّرش سلوك أي عميل تاني).
//   flutter test test/api_lang_header_test.dart
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

void main() {
  test('كل طلب بيبعت X-Lang بلغة الواجهة، وبلا هيدر لما اللغة مش متظبطة', () async {
    final seen = <String?>[];
    final srv = await HttpServer.bind('127.0.0.1', 0);
    final done = srv.listen((r) async {
      seen.add(r.headers.value('X-Lang'));
      r.response.headers.contentType = ContentType.json;
      r.response.write('{"q":"x","medicines":[],"pharmacies":[]}');
      await r.response.close();
    });
    addTearDown(() async {
      api.LaqinoApi.lang = null;
      await done.cancel();
      await srv.close(force: true);
    });
    final c = api.LaqinoApi(base: 'http://127.0.0.1:${srv.port}/api');
    api.LaqinoApi.lang = 'ar';
    await c.globalSearch('زيرتك');
    api.LaqinoApi.lang = 'en';
    await c.globalSearch('zertec');
    api.LaqinoApi.lang = null;
    await c.globalSearch('x');
    expect(seen, ['ar', 'en', null],
        reason: 'الهيدر يتبع لغة الواجهة، وما يتبعتش لو اللغة مش متظبطة');
  });
}
