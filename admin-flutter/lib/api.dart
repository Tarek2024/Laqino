import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'models.dart';

class ApiException implements Exception {
  ApiException(this.status, this.message);

  final int status;
  final String message;

  /// 401 = الجلسة انتهت أو التوكن بايظ → التطبيق يرجّع شاشة دخول الأدمن.
  bool get isAuthError => status == 401;

  @override
  String toString() => message;
}

/// العقد اللي التطبيق بيستخدمه من السيرفر. منفصل عن HTTP عشان الاختبارات
/// تشتغل من غير شبكة.
abstract class AdminApi {
  String get baseUrl;

  String? get token;

  Future<String> login(String phone, String password);

  Future<Map<String, dynamic>> me();

  Future<List<DeliveryOrder>> orders();

  Future<List<RxItem>> prescriptions(String status);

  /// طلبات السلة (تعدد المحلات) — نفس مصدر لوحة الويب: /api/admin/cart-orders.
  Future<List<CartOrder>> cartOrders({String status = 'all'});

  /// المناديب المعتمدين لاختيار مندوب في التعيين اليدوي.
  Future<List<Courier>> cartCouriers({int? orderId});

  /// أرشفة الروشتة (soft) — `POST /api/admin/prescriptions/<id>/archive` بجسم `{reason}`.
  Future<void> archivePrescription(int id, String reason);

  /// استرجاع روشتة مؤرشفة — `POST /api/admin/prescriptions/<id>/unarchive`.
  Future<void> unarchivePrescription(int id);

  Future<void> cartCancel(int id, String reason);

  Future<void> cartAssign(int id, int courierId, {double? fee});

  Future<void> cartComplete(int id, String reason);

  Future<void> cartShopDelivery(int id, {String? reason});

  /// إكمال يدوي لطلب توصيل (awaiting_confirmation/disputed) — `POST /api/admin/orders/<id>/complete`.
  Future<void> completeOrder(int id, String reason);

  /// حسم اعتراض العميل — `POST /api/admin/orders/<id>/dispute-resolve` بـ`outcome` (customer/courier) و`reason`.
  Future<void> resolveDispute(int id, String outcome, String reason);

  /// مناديب طلب توصيل مع سبب المنع لو مش متاح للطلب ده.
  Future<List<OrderCourier>> orderCouriers(int id);

  /// تعيين مندوب لطلب في البحث، أو تحويله من مندوب لمندوب قبل الاستلام.
  Future<void> assignOrder(int id, int courierId, {required int expectedVersion, String? reason});

  /// إعادة الطلب للبحث من جديد.
  Future<void> reassignOrder(int id);

  /// إلغاء طلب توصيل بسبب.
  Future<void> cancelOrder(int id, String reason);

  Future<List<Pharmacy>> pharmacies();

  /// توجيه الروشتة لصيدلية معيّنة (بيشتغل في الوضع اليدوي والتلقائي).
  Future<RxTransfer> forwardPrescription(int rxId, int providerUserId);

  /// إغلاق/رفض الروشتة بسبب مكتوب.
  Future<void> rejectPrescription(int rxId, String reason);

  Future<Feed> notifications({int limit = 30, int offset = 0});

  Future<void> markNotificationsRead();

  Future<void> registerDevice(String fcmToken);

  Future<void> unregisterDevice(String fcmToken);

  Future<void> logout();

  Future<Uint8List> image(int fileId);
}

class HttpAdminApi implements AdminApi {
  HttpAdminApi({String? baseUrl, this.token, http.Client? client})
      : baseUrl = baseUrl ?? AppConfig.apiBase,
        _client = client ?? http.Client();

  @override
  final String baseUrl;

  @override
  String? token;

  final http.Client _client;

  Map<String, String> get _headers => {
        'Accept': 'application/json',
        if (token != null && token!.isNotEmpty) 'Authorization': 'Bearer $token',
      };

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl$path').replace(queryParameters: query);

  Never _fail(http.Response r) {
    var message = '';
    try {
      final body = jsonDecode(utf8.decode(r.bodyBytes));
      if (body is Map && body['error'] is String && (body['error'] as String).isNotEmpty) {
        message = body['error'] as String;
      }
    } catch (_) {
      // رد مش JSON (صفحة خطأ من بروكسي مثلًا) — بنكمّل للرسالة اللي تحت.
    }
    if (message.isEmpty) {
      // «السيرفر بيرجع خطأ» غير «الرد مش مفهوم»: كل واحدة ليها رسالة، وما ينفعش الاتنين يبقوا «مفيش نت».
      message = r.statusCode >= 500
          ? 'السيرفر بيرجع خطأ (${r.statusCode})، جرّب بعد شوية'
          : 'الطلب اترفض (${r.statusCode})';
    }
    throw ApiException(r.statusCode, message);
  }

  Future<dynamic> _send(Future<http.Response> Function() run) async {
    http.Response r;
    try {
      r = await run().timeout(const Duration(seconds: 25));
    } on ApiException {
      rethrow;
    } on TimeoutException {
      // السيرفر بطيء — مش «مفيش نت»
      throw ApiException(0, 'السيرفر اتأخر في الرد، جرّب تاني');
    } on http.ClientException {
      // اتصال اتقطع في النص (بروكسي قطع الرد) — مش نفس «مفيش نت»
      throw ApiException(0, 'الاتصال بالسيرفر اتقطع قبل ما الرد يوصل كامل، جرّب تاني');
    } catch (_) {
      throw ApiException(0, 'مفيش اتصال بالسيرفر، اتأكد من النت وحاول تاني');
    }
    if (r.statusCode >= 400) _fail(r);
    if (r.bodyBytes.isEmpty) return null;
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw ApiException(r.statusCode, 'رد غير متوقع من السيرفر');
    }
  }

  Future<dynamic> _get(String path, [Map<String, String>? query]) =>
      _send(() => _client.get(_uri(path, query), headers: _headers));

  Future<dynamic> _post(String path, [Map<String, dynamic>? body]) => _send(
        () => _client.post(
          _uri(path),
          headers: {..._headers, 'Content-Type': 'application/json'},
          body: jsonEncode(body ?? const <String, dynamic>{}),
        ),
      );

  @override
  Future<String> login(String phone, String password) async {
    final body = await _post('/api/login', {'phone': phone, 'password': password});
    final t = body is Map ? body['token'] : null;
    if (t is! String || t.isEmpty) throw ApiException(500, 'رد غير متوقع من السيرفر');
    token = t;
    return t;
  }

  @override
  Future<Map<String, dynamic>> me() async {
    final body = await _get('/api/me');
    if (body is! Map) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return Map<String, dynamic>.from(body);
  }

  @override
  Future<List<DeliveryOrder>> orders() async {
    final body = await _get('/api/admin/orders', {'status': 'all'});
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body
        .whereType<Map>()
        .map((e) => DeliveryOrder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<List<RxItem>> prescriptions(String status) async {
    final body = await _get('/api/admin/prescriptions', {'status': status});
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body
        .whereType<Map>()
        .map((e) => RxItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<void> archivePrescription(int id, String reason) =>
      _post('/api/admin/prescriptions/$id/archive', {'reason': reason});

  @override
  Future<void> unarchivePrescription(int id) => _post('/api/admin/prescriptions/$id/unarchive', {});

  @override
  Future<List<CartOrder>> cartOrders({String status = 'all'}) async {
    final body = await _get('/api/admin/cart-orders', {'status': status});
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body.whereType<Map>().map((e) => CartOrder.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<Courier>> cartCouriers({int? orderId}) async {
    final body = await _get('/api/admin/cart-couriers', orderId == null ? null : {'order_id': '$orderId'});
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body.whereType<Map>().map((e) => Courier.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<void> cartCancel(int id, String reason) => _post('/api/admin/cart/orders/$id/cancel', {'reason': reason});

  @override
  Future<void> cartAssign(int id, int courierId, {double? fee}) => _post(
        '/api/admin/cart/orders/$id/assign',
        {'courier_id': courierId, if (fee != null) 'fee': fee},
      );

  @override
  Future<void> cartComplete(int id, String reason) => _post('/api/admin/cart/orders/$id/complete', {'reason': reason});

  @override
  Future<List<OrderCourier>> orderCouriers(int id) async {
    final body = await _get('/api/admin/orders/$id/couriers');
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body.whereType<Map>().map((e) => OrderCourier.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<void> assignOrder(int id, int courierId, {required int expectedVersion, String? reason}) => _post(
        '/api/admin/orders/$id/assign',
        {'courier_id': courierId, 'expected_version': expectedVersion, if (reason != null && reason.isNotEmpty) 'reason': reason},
      );

  @override
  Future<void> reassignOrder(int id) => _post('/api/admin/orders/$id/reassign', const <String, dynamic>{});

  @override
  Future<void> cancelOrder(int id, String reason) => _post('/api/admin/orders/$id/cancel', {'reason': reason});

  @override
  Future<void> completeOrder(int id, String reason) => _post('/api/admin/orders/$id/complete', {'reason': reason});

  @override
  Future<void> resolveDispute(int id, String outcome, String reason) =>
      _post('/api/admin/orders/$id/dispute-resolve', {'outcome': outcome, 'reason': reason});

  @override
  Future<void> cartShopDelivery(int id, {String? reason}) => _post(
        '/api/admin/cart/orders/$id/shop-delivery',
        {if (reason != null && reason.isNotEmpty) 'reason': reason},
      );

  @override
  Future<List<Pharmacy>> pharmacies() async {
    final body = await _get('/api/admin/providers', {'status': 'approved'});
    if (body is! List) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return body
        .whereType<Map>()
        .map((e) => Pharmacy.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  @override
  Future<RxTransfer> forwardPrescription(int rxId, int providerUserId) async {
    final body = await _post('/api/admin/prescriptions/$rxId/forward', {'provider_id': providerUserId});
    return RxTransfer.fromJson(body is Map ? Map<String, dynamic>.from(body) : const <String, dynamic>{});
  }

  @override
  Future<void> rejectPrescription(int rxId, String reason) async {
    await _post('/api/admin/prescriptions/$rxId/reject', {'reason': reason});
  }

  @override
  Future<Feed> notifications({int limit = 30, int offset = 0}) async {
    final body = await _get('/api/admin/notifications', {'limit': '$limit', 'offset': '$offset'});
    if (body is! Map) throw ApiException(500, 'رد غير متوقع من السيرفر');
    return Feed.fromJson(Map<String, dynamic>.from(body));
  }

  @override
  Future<void> markNotificationsRead() async {
    await _post('/api/admin/notifications');
  }

  @override
  Future<void> registerDevice(String fcmToken) async {
    await _post('/api/fcm/register', {'token': fcmToken, 'platform': 'android'});
  }

  @override
  Future<void> unregisterDevice(String fcmToken) async {
    await _post('/api/fcm/unregister', {'token': fcmToken, 'platform': 'android'});
  }

  @override
  Future<void> logout() async {
    await _post('/api/logout');
  }

  @override
  Future<Uint8List> image(int fileId) async {
    final http.Response r;
    try {
      r = await _client
          .get(_uri('/api/files/$fileId'), headers: _headers)
          .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw ApiException(0, 'مفيش اتصال بالسيرفر');
    }
    if (r.statusCode >= 400) _fail(r);
    return r.bodyBytes;
  }
}
