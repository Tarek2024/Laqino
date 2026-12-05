// Directory / category fields / FCM register against a LOCAL backend:
//   API_URL=http://127.0.0.1:8099 dart test test/directory_test.dart
import 'dart:io';
import 'package:laqino_api/laqino_api.dart';
import 'package:test/test.dart';

void main() {
  final url = Platform.environment['API_URL'];
  final skip = url == null ? 'set API_URL to a local test instance' : null;
  late LaqinoApi a;
  setUpAll(() async {
    if (skip != null) return;
    a = LaqinoApi(base: url);
    final phone = '0114${(DateTime.now().millisecondsSinceEpoch % 10000000).toString().padLeft(7, '0')}';
    await a.register(phone, 'مستخدم دليل', 'password1');
    await a.login(phone, 'password1');
  });
  test('doctors, labs, services return lists', () async {
    expect(await a.doctors(), isA<List>());
    expect(await a.labs(q: 'x'), isA<List>());
    expect(await a.services(), isA<List>());
  }, skip: skip);
  test('contact of a missing doctor is a clean 404', () async {
    await expectLater(a.directoryContact('doctors', 999999), throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)));
  }, skip: skip);
  test('fcm register: 503 when server FCM is off (local), bad token 400', () async {
    await expectLater(a.fcmRegister('short'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 400)));
    await expectLater(a.fcmRegister('x' * 120), throwsA(isA<ApiError>().having((e) => e.status, 'status', 503)));
  }, skip: skip);
  test('category fields: list for a real category, or clean 404 when none are seeded', () async {
    final cats = await a.categories();
    try {
      final f = await a.categoryFields(cats.isEmpty ? 1 : cats.first.id);
      expect(f, isA<List>());
    } on ApiError catch (e) {
      expect(e.status, 404);
    }
  }, skip: skip);
  test('change password then login with the new one; wrong old password is 403', () async {
    final phone = '0115${(DateTime.now().millisecondsSinceEpoch % 10000000).toString().padLeft(7, '0')}';
    final b = LaqinoApi(base: url);
    await b.register(phone, 'مستخدم كلمة', 'password1');
    await b.login(phone, 'password1');
    await expectLater(b.changePassword('wrongwrong', 'newpassword9'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)));
    await b.changePassword('password1', 'newpassword9');
    final c = LaqinoApi(base: url);
    await c.login(phone, 'newpassword9');
    expect(c.token, isNotNull);
    await expectLater(c.deleteAccount('bad-password'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 403)));
    await c.deleteAccount('newpassword9');
    await expectLater(LaqinoApi(base: url).login(phone, 'newpassword9'), throwsA(isA<ApiError>()));
  }, skip: skip);
  test('rate and retry on a missing order are clean 404', () async {
    await expectLater(a.rateDeliveryOrder(999999, 5), throwsA(isA<ApiError>().having((e) => e.status, 'status', 404)));
    await expectLater(a.retryDeliverySearch(999999), throwsA(isA<ApiError>()));
  }, skip: skip);
  test('global search shape, empty favorites, favorite/report on a missing listing', () async {
    final r = await a.globalSearch('باراسيتامول');
    expect(r.keys, containsAll(['medicines', 'pharmacies', 'listings', 'specialties', 'service_types']));
    await expectLater(a.globalSearch('ا'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 400)));
    expect(await a.myFavorites(), isEmpty);
    await expectLater(a.listingFavorite(999999, true), throwsA(isA<ApiError>()));
    await expectLater(a.listingReport(999999, 'spam'), throwsA(isA<ApiError>()));
  }, skip: skip);
  test('service requests: lists, validation, provider jobs for a non-provider', () async {
    expect(await a.serviceTypes(), isA<List>());
    expect(await a.myServiceRequests(), isEmpty);
    await expectLater(a.createServiceRequest(typeId: 999999, regionId: 999999, description: 'وصف طويل كفاية للطلب'), throwsA(isA<ApiError>().having((e) => e.status, 'status', 400)));
    final j = await a.myServiceJobs();
    expect(j['jobs'], isEmpty);
    await expectLater(a.serviceRequest(999999), throwsA(isA<ApiError>()));
  }, skip: skip);
}
