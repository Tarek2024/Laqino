import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/config.dart';
import 'package:admin/labels.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const Map<String, String> _jsonHeaders = {'content-type': 'application/json; charset=utf-8'};

/// رد JSON بترميز UTF-8 (الافتراضي في http هو latin1، والعربي مش هيمشي عليه).
http.Response _res(Object body, int status) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: _jsonHeaders);

void main() {
  group('HttpAdminApi — نفس عقد السيرفر', () {
    test('الدخول بيرجع التوكن وبيتبعت بعده في Authorization', () async {
      final calls = <http.Request>[];
      final client = MockClient((req) async {
        calls.add(req);
        if (req.url.path == '/api/login') {
          return _res({'token': 'tok-123'}, 200);
        }
        if (req.url.path == '/api/me') {
          return _res({'id': 7, 'name': 'لاقينو', 'phone': '201000000000', 'role': 'admin'}, 200);
        }
        return _res({'error': 'غير موجود'}, 404);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', client: client);

      final token = await api.login('201000000000', 'secret123');
      expect(token, 'tok-123');
      expect(api.token, 'tok-123');
      expect(jsonDecode(calls.first.body)['phone'], '201000000000');

      final me = await api.me();
      expect(me['role'], 'admin');
      expect(calls.last.headers['Authorization'], 'Bearer tok-123');
    });

    test('401 بترجع ApiException والجلسة منتهية', () async {
      final client = MockClient((req) async => _res({'error': 'سجّل الدخول أولًا'}, 401));
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 'old', client: client);

      await expectLater(
        api.orders(),
        throwsA(isA<ApiException>()
            .having((e) => e.status, 'status', 401)
            .having((e) => e.isAuthError, 'isAuthError', true)),
      );
    });

    test('رسالة خطأ السيرفر بتوصل للمستخدم زي ما هي (كلمة مرور غلط)', () async {
      final client = MockClient((req) async => _res({'error': 'بيانات الدخول غير صحيحة'}, 401));
      final api = HttpAdminApi(baseUrl: 'https://example.test', client: client);

      await expectLater(
        api.login('201000000000', 'wrong'),
        throwsA(isA<ApiException>()
            .having((e) => e.message, 'message', 'بيانات الدخول غير صحيحة')
            .having((e) => e.isAuthError, 'isAuthError', true)),
      );
    });

    test('طلبات الدليفري بتتقرأ من /api/admin/orders', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/admin/orders');
        return _res([
          {
            'id': 51,
            'status': 'searching',
            'fee': 25,
            'commission': 5,
            'origin_type': 'shop_order',
            'pickup_text': 'صيدلية النور',
            'dropoff_text': 'شارع الجيش',
            'customer': 'أحمد',
            'courier': null,
            'created_at': 1790000000,
            'dispute': null,
          }
        ], 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      final orders = await api.orders();
      expect(orders, hasLength(1));
      expect(orders.first.id, 51);
      expect(orders.first.status, 'searching');
      expect(orders.first.customer, 'أحمد');
      expect(orders.first.courier, isNull);
    });

    test('الروشتات بتتبعت بالحالة المطلوبة وبتقرأ الصور', () async {
      late Uri seen;
      final client = MockClient((req) async {
        seen = req.url;
        return _res([
          {'id': 9, 'status': 'pending', 'note': 'روشتة', 'customer': 'منى', 'created_at': 1790000000, 'images': [4, 5]}
        ], 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      final rx = await api.prescriptions('pending');
      expect(seen.path, '/api/admin/prescriptions');
      expect(seen.queryParameters['status'], 'pending');
      expect(rx.first.images, [4, 5]);
    });

    test('توجيه الروشتة بيبعت provider_id لحساب الصيدلية', () async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return _res({'ok': true}, 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      await api.forwardPrescription(12, 33);
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/admin/prescriptions/12/forward');
      expect(jsonDecode(seen.body), {'provider_id': 33});
    });

    test('إغلاق الروشتة بيبعت السبب', () async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return _res({'ok': true, 'status': 'closed'}, 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      await api.rejectPrescription(12, 'الصورة مش واضحة');
      expect(seen.url.path, '/api/admin/prescriptions/12/reject');
      expect(jsonDecode(seen.body), {'reason': 'الصورة مش واضحة'});
    });

    test('قايمة الصيدليات المعتمدة', () async {
      late Uri seen;
      final client = MockClient((req) async {
        seen = req.url;
        return _res([
          {'id': 3, 'user_id': 33, 'name_ar': 'صيدلية النور', 'region_name': 'الرياض', 'is_open': 1, 'distribution_enabled': 1}
        ], 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      final list = await api.pharmacies();
      expect(seen.path, '/api/admin/providers');
      expect(seen.queryParameters['status'], 'approved');
      expect(list.single.userId, 33);
      expect(list.single.name, 'صيدلية النور');
      expect(list.single.isOpen, isTrue);
    });

    test('جرس اللوحة بيرجع عدد غير المقروء', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/admin/notifications');
        return _res({
          'unread': 3,
          'needs': 1,
          'items': [
            {'kind': 'rx', 'id': 12, 'title': 'روشتة #12', 'status': 'pending', 'customer': 'سارة', 'at': 1790000000}
          ],
          'total': 1,
          'at': 1790000000,
        }, 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      final feed = await api.notifications();
      expect(feed.unread, 3);
      expect(feed.needs, 1);
      expect(feed.items.single.isRx, isTrue);
    });

    test('تسجيل التوكن بنفس عقد السيرفر بالحرف', () async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return _res({'ok': true}, 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      await api.registerDevice('fcm-token-abc');
      expect(seen.method, 'POST');
      expect(seen.url.path, '/api/fcm/register');
      expect(seen.headers['Authorization'], 'Bearer t');
      expect(jsonDecode(seen.body), {'token': 'fcm-token-abc', 'platform': 'android'});
    });

    test('إلغاء التسجيل عند الخروج بنفس العقد', () async {
      late http.Request seen;
      final client = MockClient((req) async {
        seen = req;
        return _res({'ok': true}, 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      await api.unregisterDevice('fcm-token-abc');
      expect(seen.url.path, '/api/fcm/unregister');
      expect(jsonDecode(seen.body), {'token': 'fcm-token-abc', 'platform': 'android'});
    });

    test('صور الروشتات بتتحمل بالتوكن كبايتس', () async {
      final client = MockClient((req) async {
        expect(req.url.path, '/api/files/44');
        expect(req.headers['Authorization'], 'Bearer t');
        return http.Response.bytes(Uint8List.fromList([1, 2, 3]), 200);
      });
      final api = HttpAdminApi(baseUrl: 'https://example.test', token: 't', client: client);

      expect(await api.image(44), [1, 2, 3]);
    });
  });

  group('قواعد العرض', () {
    test('أدوار الإدارة بس', () {
      expect(AppConfig.isAdminRole('admin'), isTrue);
      expect(AppConfig.isAdminRole('staff'), isTrue);
      expect(AppConfig.isAdminRole('customer'), isFalse);
      expect(AppConfig.isAdminRole('courier'), isFalse);
      expect(AppConfig.isAdminRole('provider'), isFalse);
      expect(AppConfig.isAdminRole(null), isFalse);
    });

    test('الحالات بنصوص اللوحة', () {
      expect(statusLabel('searching'), 'بحث عن مندوب');
      expect(statusLabel('awaiting_confirmation'), 'بانتظار تأكيد');
      expect(statusLabel('pending'), 'بانتظار التوزيع');
      expect(statusLabel('شيء غريب'), 'شيء غريب');
    });
  });
}
