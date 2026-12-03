import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'data.dart';

/// Live connection to a Laqino test server (Ahmed). The URL comes from
/// --dart-define=API_BASE and can be changed inside the app (long-press the
/// logo on the login screen), so the APK does not need a rebuild when the
/// test server address changes.
class Live extends ChangeNotifier {
  api.LaqinoApi client = api.LaqinoApi();
  bool active = false; // true after a successful real login
  String? userName;
  String? userPhone;
  String? userRole;
  int? userRegionId;
  String baseUrl = api.kApiBase;
  static const _kUrl = 'api_base_override';

  Future<void> init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = p.getString(_kUrl);
      if (saved != null && saved.isNotEmpty) baseUrl = saved;
    } catch (_) {}
    client = api.LaqinoApi(base: baseUrl);
  }

  Future<void> setBase(String url) async {
    var u = url.trim();
    if (u.isEmpty) return;
    if (!u.startsWith('http')) u = 'https://$u';
    baseUrl = u.replaceFirst(RegExp(r'/+$'), '');
    client = api.LaqinoApi(base: baseUrl);
    active = false;
    try {
      (await SharedPreferences.getInstance()).setString(_kUrl, baseUrl);
    } catch (_) {}
    notifyListeners();
  }

  String _err(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

  /// Returns null on success, else an Arabic message to show.
  Future<String?> login(String phone, String password) async {
    try {
      await client.login(phone.trim(), password);
      active = true;
      try {
        final me = await client.me();
        userName = me['name'] as String?;
        userPhone = me['phone'] as String?;
        userRole = me['role'] as String?;
        userRegionId = me['region_id'] as int?;
      } catch (_) {}
      await loadShops();
      try {
        await loadMarket();
      } catch (_) {}
      try {
        await loadPharmacy();
      } catch (_) {}
      try {
        await loadProfile();
      } catch (_) {}
      notifyListeners();
      return null;
    } catch (e) {
      return _err(e);
    }
  }

  Future<String?> register(String phone, String name, String password) async {
    try {
      await client.register(phone.trim(), name.trim(), password);
      return await login(phone, password);
    } catch (e) {
      return _err(e);
    }
  }

  static const _palette = [
    (Color(0xFFFF6B00), Color(0xFFC2410C)),
    (Color(0xFF7C3AED), Color(0xFF4C1D95)),
    (Color(0xFF0EA5E9), Color(0xFF0369A1)),
    (Color(0xFFEC4899), Color(0xFF9D174D)),
    (Color(0xFF00B15E), Color(0xFF065F46)),
  ];

  Future<void> loadShops() async {
    final shops = await client.shops();
    var i = 0;
    restaurants = [
      for (final s in shops)
        () {
          final c = _palette[i++ % _palette.length];
          return Restaurant(s.name, s.typeName, s.regionName, s.address,
              s.itemCount, Icons.restaurant_outlined, c.$1, c.$2,
              id: s.id,
              open: s.isOpen,
              coverImage: s.coverFileId == null
                  ? null
                  : client.shopImageUrl(s.id, s.coverFileId!));
        }()
    ];
    notifyListeners();
  }

  static const _adColors = [
    (Color(0xFF0C1A30), Color(0xFF1D3A6E)),
    (Color(0xFFEC4899), Color(0xFF9D174D)),
    (Color(0xFF7C3AED), Color(0xFF4C1D95)),
    (Color(0xFF0EA5E9), Color(0xFF0369A1)),
    (Color(0xFFB45309), Color(0xFF78350F)),
  ];

  /// Souq listings (approved only) + the server's souq categories as chips.
  Future<void> loadMarket() async {
    final cats = await client.categories();
    final souq = cats.where((c) => c.section == 'souq' && c.parentId != null).toList();
    final names = {for (final c in souq) c.id: c.name};
    final ls = await client.listings();
    var i = 0;
    marketChips = ['الكل', for (final c in souq) c.name];
    marketAds = [
      for (final l in ls)
        () {
          final c = _adColors[i++ % _adColors.length];
          // Server fields only: title, category, price, seller,
          // description, images. No area/region name comes back, so
          // `area` stays empty and the UI shows the seller instead.
          return MarketAd(l.title, names[l.categoryId] ?? 'أخرى', (l.price ?? 0).round(),
              '', Icons.sell_outlined, c.$1, c.$2,
              seller: l.seller,
              desc: l.description.isEmpty ? null : l.description,
              photo: l.imageIds.isEmpty ? null : client.listingImageUrl(l.id, l.imageIds.first));
        }()
    ];
    notifyListeners();
  }

  /// The customer's own prescriptions with admin-approved pharmacy offers.
  List<api.Prescription> prescriptions = [];

  Future<void> loadPharmacy() async {
    prescriptions = await client.prescriptions();
    notifyListeners();
  }

  /// Real order count for the profile stats row.
  int? orderCount;

  Future<void> loadProfile() async {
    orderCount = (await client.cartOrders()).length;
    notifyListeners();
  }

  /// Server logout + back to demo mode.
  Future<void> signOut() async {
    try {
      await client.logout();
    } catch (_) {}
    active = false;
    userName = null;
    userPhone = null;
    userRole = null;
    userRegionId = null;
    orderCount = null;
    prescriptions = [];
    notifyListeners();
  }

  Future<List<MenuItem>> menu(int shopId) async {
    final items = await client.menu(shopId);
    return [
      for (final m in items)
        MenuItem(m.name, m.description, m.price.round(),
            Icons.restaurant_outlined, const Color(0xFFFF6B00),
            const Color(0xFFC2410C),
            id: m.id,
            images: [for (final f in m.imageIds) client.shopImageUrl(shopId, f)])
    ];
  }
}

final live = Live();
