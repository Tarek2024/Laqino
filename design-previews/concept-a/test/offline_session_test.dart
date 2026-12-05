import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// استرجاع الجلسة: 401 توكن غلط → خروج، وأي فشل تاني (شبكة) → نفضل جوه
/// الحساب مع حالة «مفيش نت».
class _FakeApi extends api.LaqinoApi {
  _FakeApi(this.mode);
  final String mode; // '401' | 'network'

  @override
  Future<Map> me() async {
    if (mode == '401') throw api.ApiError(401, 'unauthorized');
    throw Exception('network down');
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    live.active = false;
    live.sessionOffline = false;
    live.client.token = null;
  });

  test('401: التوكن بيتمسح والمستخدم بره الحساب', () async {
    live.client = _FakeApi('401');
    live.client.token = 'tok-401';
    live.active = true;

    await live.retrySession();

    expect(live.client.token, isNull);
    expect(live.active, isFalse);
    expect(live.sessionOffline, isFalse);
  });

  test('شبكة مقطوعة: التوكن بيفضل والمستخدم جوه حسابه', () async {
    live.client = _FakeApi('network');
    live.client.token = 'tok-net';

    await live.retrySession();

    expect(live.client.token, 'tok-net');
    expect(live.active, isTrue);
    expect(live.sessionOffline, isTrue);
  });

  test('من غير توكن: مفيش محاولة ومفيش تغيير', () async {
    live.client = _FakeApi('network');

    await live.retrySession();

    expect(live.sessionOffline, isFalse);
    expect(live.active, isFalse);
  });
}
