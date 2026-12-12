// canPharmacy fallback: فشل تحميل /my/applications مش زي الرفض.
// لو النداء فشل بشبكة أو 5xx، الحالة «مش معروفة» — لازم pharmacyAppsLoadFailed
// يتفعّل، والواجهة تعرض إعادة محاولة بدل شاشة العميل. و4xx إجابة حقيقية من
// السيرفر (مش صيدلية) فمايتفعّلش.
//   flutter test test/pharmacy_apps_fallback_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';

/// عميل وهمي: كل النداءات ناجحة فاضية، و/myApplications بيرمي اللي بنحدده.
class _AppsApi extends api.LaqinoApi {
  _AppsApi(this._apps) : super(base: 'http://127.0.0.1:9');
  final Future<Map> Function() _apps;

  @override
  Future<Map> login(String phone, String password) async {
    token = 'tok';
    return {'id': 5, 'name': 'تست', 'role': 'customer', 'region_id': 7};
  }

  @override
  Future<Map> me() async =>
      {'id': 5, 'name': 'تست', 'role': 'customer', 'region_id': 7};

  @override
  Future<Map> myApplications() => _apps();

  @override
  Future<Map> courierStatus() async => {'status': 'none'};

  @override
  Future<List> ownerShops() async => const [];

  @override
  Future<bool> communityEnabledOnServer() async => false;

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async =>
      const [];

  @override
  Future<List> shopTypes() async => const [];
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 120));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CartModel.shared.clear();
    live.active = false;
    live.activeRegion = const Region(7, 'الجيزة', level: 1);
    live.gpsRegionTried = true; // مفيش plugin لـGeolocator في التست
    live.canPharmacy = false;
    live.pharmacyAppsLoadFailed = false;
  });

  Future<_AppsApi> loginAs(Future<Map> Function() apps) async {
    final f = _AppsApi(apps);
    live.client = f;
    expect(await live.login('01000000000', 'pass'), isNull);
    expect(live.active, isTrue);
    return f;
  }

  test('فشل شبكة في /my/applications = حالة مش معروفة (fallback)', () async {
    await loginAs(() async => throw const SocketishFailure());
    await live.refreshAccount();
    await _settle();
    expect(live.pharmacyAppsLoadFailed, isTrue,
        reason: 'فشل النداء لازم يتعلّم كحالة مش معروفة');
    expect(live.canPharmacy, isFalse);
  });

  test('5xx في /my/applications = حالة مش معروفة كمان', () async {
    await loginAs(() async => throw api.ApiError(503, 'السيرفر مشغول'));
    await live.refreshAccount();
    await _settle();
    expect(live.pharmacyAppsLoadFailed, isTrue);
    expect(live.canPharmacy, isFalse);
  });

  test('4xx = إجابة حقيقية: مش صيدلية، ومش حالة مش معروفة', () async {
    await loginAs(() async => throw api.ApiError(403, 'مش صيدلية'));
    await live.refreshAccount();
    await _settle();
    expect(live.pharmacyAppsLoadFailed, isFalse,
        reason: '4xx إجابة من السيرفر مش فشل اتصال');
    expect(live.canPharmacy, isFalse);
  });

  test('نجاح: صيدلية معتمدة → canPharmacy والفلاج متصفّر', () async {
    await loginAs(() async => {
          'pharmacy': {'status': 'approved'}
        });
    await live.refreshAccount();
    await _settle();
    expect(live.canPharmacy, isTrue);
    expect(live.pharmacyAppsLoadFailed, isFalse);
  });

  test('نجاح: مش صيدلية → canPharmacy false والفلاج متصفّر', () async {
    await loginAs(() async => <String, dynamic>{});
    await live.refreshAccount();
    await _settle();
    expect(live.canPharmacy, isFalse);
    expect(live.pharmacyAppsLoadFailed, isFalse);
  });

  test('بعد فشل ثم نجاح: الفلاج بيتصفّر لما النداء يرجع', () async {
    await loginAs(() async => throw const SocketishFailure());
    await live.refreshAccount();
    await _settle();
    expect(live.pharmacyAppsLoadFailed, isTrue);

    // إعادة المحاولة (زر «إعادة المحاولة» بينادي refreshAccount) بتنجح دلوقتي.
    live.client = _AppsApi(() async => {
          'pharmacy': {'status': 'approved'}
        });
    await live.refreshAccount();
    await _settle();
    expect(live.pharmacyAppsLoadFailed, isFalse);
    expect(live.canPharmacy, isTrue);
  });
}

/// فشل شبكة خام (زي SocketException) من غير status.
class SocketishFailure implements Exception {
  const SocketishFailure();
  @override
  String toString() => 'network down';
}
