// 403 OUT_OF_REGION من السيرفر لازم يوصل للتطبيق كرسالة مفهومة، مش خطأ خام.
// تشغيل: dart test test/out_of_region_test.dart   (بلا سيرفر حقيقي: سيرفر HTTP محلي بيرد 403)
import 'dart:convert';
import 'dart:io';
import 'package:laqino_api/laqino_api.dart';
import 'package:test/test.dart';

void main() {
  late HttpServer srv;
  late String base;

  setUpAll(() async {
    srv = await HttpServer.bind('127.0.0.1', 0);
    base = 'http://127.0.0.1:${srv.port}';
    srv.listen((req) async {
      req.response.statusCode = 403;
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'error': 'المحتوى ده مش في منطقتك',
        'code': 'OUT_OF_REGION',
        'region_id': 7,
        'region_name': 'مركز تاني',
      }));
      await req.response.close();
    });
  });

  tearDownAll(() async => srv.close(force: true));

  test('403 OUT_OF_REGION بيوصل كـApiError بكود ورسالة عربية', () async {
    final a = LaqinoApi(base: base);
    await expectLater(
      a.pharmacyPage(5),
      throwsA(isA<ApiError>()
          .having((e) => e.status, 'status', 403)
          .having((e) => e.code, 'code', 'OUT_OF_REGION')
          .having((e) => e.isOutOfRegion, 'isOutOfRegion', true)
          .having((e) => e.message, 'message', 'المحتوى ده مش في منطقتك')
          .having((e) => e.data?['region_name'], 'region_name', 'مركز تاني')),
    );
  });

  test('مع مترجم الأكواد (وضع الإنجليزي) الرسالة تتحول لإنجليزي مفهوم', () async {
    ApiError.localizer = (status, code, ar) =>
        code == 'OUT_OF_REGION' ? "This item isn't in your area" : ar;
    final a = LaqinoApi(base: base);
    await expectLater(
      a.pharmacyPage(5),
      throwsA(isA<ApiError>().having((e) => e.message, 'message', "This item isn't in your area")),
    );
    ApiError.localizer = null;
  });
}
