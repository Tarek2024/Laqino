// مراجعة رابعة مستقلة (12 ديسمبر 2026): مسح شامل لتبديل اللغة.
//
// لكل شاشة: تتفتح وهي عربي، تبدّل للإنجليزي وهي مفتوحة، نجمع كل النصوص
// المرسومة من شجرة الودجت، ونفشل لو فضل أي حرف عربي — ما عدا:
//   (أ) نص جاي من السيرفر كبيانات (أسماء محلات/أصناف/ناس/مناطق) — بيتجمع
//       آليًا من نفس الفيكسات اللي الفحص بيرجعها.
//   (ب) اسم العلامة «لاقينو» — قرار المالك إنه يفضل عربي في اللغتين.
//
// كل شاشة بتطبع سطر SWEEP|<الاسم>|PASS/FAIL/BUILD_FAIL|<json> عشان النتيجة
// تتحول لتقرير من غير ما حد يقرا التست نفسه.
//
//   flutter test test/zz_lang_sweep_test.dart --reporter expanded
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart' as m;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:concept_a/app_nav_bar.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/main.dart' as app_main;
import 'package:concept_a/theme.dart';

import 'package:concept_a/screens/about_page.dart';
import 'package:concept_a/screens/add_listing.dart';
import 'package:concept_a/screens/cart_page.dart';
import 'package:concept_a/screens/cart_panels.dart';
import 'package:concept_a/screens/chat_list.dart';
import 'package:concept_a/screens/chat_thread.dart';
import 'package:concept_a/screens/circle/circle_home.dart';
import 'package:concept_a/screens/circle/circle_live.dart';
import 'package:concept_a/screens/circle/delivery_code.dart';
import 'package:concept_a/screens/circle/delivery_code_live.dart';
import 'package:concept_a/screens/circle/invite.dart';
import 'package:concept_a/screens/circle/my_requests.dart';
import 'package:concept_a/screens/circle/new_request.dart';
import 'package:concept_a/screens/circle/new_request_live.dart';
import 'package:concept_a/screens/circle/notif_prefs.dart';
import 'package:concept_a/screens/circle/penalties.dart';
import 'package:concept_a/screens/circle/request_detail.dart';
import 'package:concept_a/screens/circle/request_detail_live.dart';
import 'package:concept_a/screens/circle/trust_points.dart';
import 'package:concept_a/screens/circle/verification.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/courier_request_widgets.dart';
import 'package:concept_a/screens/crash_report.dart';
import 'package:concept_a/screens/delivery.dart';
import 'package:concept_a/screens/delivery_dashboard_live.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/directory_detail_live.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/drug_search.dart';
import 'package:concept_a/screens/edit_listing.dart';
import 'package:concept_a/screens/favorites.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/inquiries_live.dart';
import 'package:concept_a/screens/item_options_sheet_v2.dart';
import 'package:concept_a/screens/join.dart';
import 'package:concept_a/screens/legal_web_page.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/login.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/screens/market_hub.dart';
import 'package:concept_a/screens/med_sections.dart';
import 'package:concept_a/screens/medical_products_live.dart';
import 'package:concept_a/screens/my_delivery_orders.dart';
import 'package:concept_a/screens/my_listings_live.dart';
import 'package:concept_a/screens/navy_hero.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/screens/pharmacy_products_live.dart';
import 'package:concept_a/screens/pharmacy_storefront.dart';
import 'package:concept_a/screens/product_details_page.dart';
import 'package:concept_a/screens/profile.dart';
import 'package:concept_a/screens/region.dart';
import 'package:concept_a/screens/reset_password.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/rx_pharmacy.dart';
import 'package:concept_a/screens/search_live.dart';
import 'package:concept_a/screens/shop_dashboard.dart';
import 'package:concept_a/screens/shop_item_options_editor.dart';
import 'package:concept_a/screens/tracking.dart';
import 'package:concept_a/screens/verify_phone.dart';

/// حروف عربي/عبري: أي واحد منها بعد التبديل = فشل.
final RegExp _arRe = RegExp(
    r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');

/// اسم العلامة: قرار المالك إنه يفضل عربي في اللغتين.
const String _brand = 'لاقينو';

// ---------------------------------------------------------------------------
// فيكستات السيرفر: كل نص عربي جوّاها = بيانات (مش واجهة) وبيتستثنى آليًا.
// ---------------------------------------------------------------------------
final Map<String, dynamic> _fixtures = <String, dynamic>{
  '/me': {
    'id': 5,
    'name': 'سيد العميل',
    'phone': '01000000005',
    'role': 'customer',
    'region_id': 7,
    'wallet': 250,
    'can_courier': true,
    'can_pharmacy': true,
    'can_shop': true,
  },
  '/features': {
    'products': true,
    'community': true,
    'prescriptions': true,
    'cart': true,
    'market': true,
  },
  '/home-campaigns': [
    {
      'id': 1,
      'title': 'عرض الصيف',
      'description': 'خصم على المطاعم',
      'destination_type': 'market',
      'sort_order': 1,
      'is_active': true,
    }
  ],
  '/home-sections': [
    {
      'key': 'dlv',
      'name': 'التوصيل السريع',
      'description': 'وصّل أي حاجة',
      'visible': true,
      'order': 1,
    },
    {
      'key': 'med',
      'name': 'صحة',
      'description': 'روشتتك وصيدلياتك',
      'visible': true,
      'order': 2,
    },
  ],
  '/shop-types': [
    {'id': 1, 'name': 'مطاعم', 'slug': 'restaurants'},
    {'id': 2, 'name': 'سوبر ماركت', 'slug': 'grocery'},
  ],
  '/vehicle-types': [
    {'key': 'motorcycle', 'name': 'موتوسيكل'},
    {'key': 'car', 'name': 'عربية'},
  ],
  '/shops': {
    'items': [
      {
        'id': 11,
        'name': 'مطعم الشرق',
        'type': 'مطاعم',
        'region': 'الدقي',
        'address': 'شارع 9',
        'item_count': 12,
        'open': true,
      }
    ],
    'needs_region': false,
  },
  '/medical/pharmacies': {
    'items': [
      {
        'id': 246,
        'name': 'صيدلية النور',
        'address': 'الدقي',
        'open': true,
        'region': 'الدقي',
      }
    ],
    'needs_region': false,
    'scope': 'region',
  },
  '/doctors': [
    {
      'id': 3,
      'name': 'د. سارة',
      'specialty': 'باطنة',
      'clinic': 'عيادة النور',
      'fee': 150,
      'available': true,
    }
  ],
  '/labs': [
    {
      'id': 4,
      'name': 'معمل التحاليل',
      'tests': 'صورة دم كاملة',
      'home_sampling': true,
      'from_price': 90,
      'region': 'الدقي',
    }
  ],
  '/notifications': {
    'items': [
      {
        'id': 1,
        'title': 'طلب جديد',
        'body': 'طلبك في الطريق',
        'kind': 'order',
        'unread': true,
        'created_at': '2026-12-12T10:00:00',
      }
    ],
  },
  '/notifications/count': {'unread': 1, 'latest_id': 1},
  '/cart': {
    'enabled': true,
    'max_stops': 3,
    'items_total': 0,
    'reference_fee': 20,
    'shops': <dynamic>[],
    'rx_replies': <dynamic>[],
  },
  '/cart/orders': <dynamic>[],
  '/cart/courier/mine': <dynamic>[],
  '/cart/courier/available': [
    {
      'id': 701,
      'order_id': 701,
      'status': 'searching',
      'customer_name': 'سيد العميل',
      'address': 'شارع 9، الدقي',
      'items_total': 60,
      'fee': 20,
      'reference_fee': 20,
      'stops': [
        {
          'id': 1,
          'seq': 1,
          'shop_name': 'مطعم الشرق',
          'shop_phone': '01000000011',
          'stop_status': 'new',
          'stop_type': 'shop',
          'items_total': 60,
        }
      ],
    }
  ],
  '/cart/pharmacy/stops': [
    {
      'stop_id': 2,
      'order_id': 502,
      'status': 'new',
      'items_total': 90,
      'multi': false,
      'items': [
        {'name': 'بانادول', 'qty': 2, 'price': 45}
      ],
    }
  ],
  '/cart/provider/stops': [
    {
      'stop_id': 1,
      'order_id': 501,
      'prescription_id': 9,
      'status': 'new',
      'items_total': 120,
      'multi': false,
      'items': [
        {'name': 'أموكسيل', 'qty': 1, 'price': 120}
      ],
    }
  ],
  '/cart/shop/11/stops': [
    {
      'stop_id': 3,
      'order_id': 503,
      'shop_name': 'مطعم الشرق',
      'status': 'new',
      'items_total': 60,
      'multi': false,
      'items': [
        {'name': 'كشري', 'qty': 1, 'price': 60}
      ],
    }
  ],
  '/cart/courier/mine': [
    {
      'id': 1,
      'seq': 1,
      'shop_name': 'مطعم الشرق',
      'shop_phone': '01000000011',
      'stop_status': 'new',
      'stop_type': 'shop',
      'items_total': 60,
      'stops': [
        {
          'id': 1,
          'seq': 1,
          'shop_name': 'مطعم الشرق',
          'stop_status': 'new',
          'stop_type': 'shop',
          'items_total': 60,
        }
      ],
    }
  ],
  '/delivery/orders': <dynamic>[],
  '/chats': <dynamic>[],
  '/my/listings': <dynamic>[],
  '/my/favorites': <dynamic>[],
  '/my/product-orders': <dynamic>[],
  '/my/applications': {
    'courier': null,
    'pharmacy': null,
    'shop': null,
  },
  '/listings': {'items': <dynamic>[], 'total': 0},
  '/search': {'listings': <dynamic>[], 'shops': <dynamic>[], 'products': <dynamic>[]},
  '/medical/inquiries': <dynamic>[],
  '/medical/search': {'items': <dynamic>[]},
  '/medical/products': {'items': <dynamic>[], 'total': 0},
  '/medical/product-categories': <dynamic>[],
  '/community/status': {'enabled': true},
  '/community/me': {
    'member': {'nickname': 'جار', 'area_id': 1, 'active': true},
    'trust': 245,
  },
  '/community/requests': <dynamic>[],
  '/community/templates': <dynamic>[],
  '/community/areas': [
    {'id': 1, 'name': 'الدقي'}
  ],
  '/community/trust': {'total': 245, 'events': <dynamic>[]},
  '/community/penalties/mine': <dynamic>[],
  '/community/appeals/mine': <dynamic>[],
  '/community/reports/mine': <dynamic>[],
  '/community/invites': <dynamic>[],
  '/community/notif-prefs': {'prefs': <String, int>{}},
  '/provider/products': <dynamic>[],
  '/provider/product-orders': <dynamic>[],
  '/provider/stock': <dynamic>[],
  '/provider/prescriptions': <dynamic>[],
  '/provider/inquiries': <dynamic>[],
  '/provider/deliveries': <dynamic>[],
  '/provider/identity': {
    'status': 'approved',
    'name': 'صيدلية النور',
    'address': 'الدقي',
  },
  '/provider/delivery-requests': {'enabled': false, 'items': <dynamic>[]},
  '/provider/delivery-request': {'enabled': false},
  '/provider/exchange': {'items': <dynamic>[]},
  '/provider/exchange/mine': <dynamic>[],
  '/provider/exchange/reservations': <dynamic>[],
  '/owner/shops': [
    {
      'id': 11,
      'name': 'مطعم الشرق',
      'status': 'approved',
      'open': true,
      'type': 'مطاعم',
      'region': 'الدقي',
      'address': 'شارع 9',
    }
  ],
  '/courier/status': {
    'online': false,
    'reasons': <dynamic>[],
    'wallet': 0,
  },
  '/courier/orders': <dynamic>[],
  '/courier/available': <dynamic>[],
  '/courier/wallet': {'balance': 0, 'topups': <dynamic>[]},
  '/courier/stats': {'today': 0, 'total': 0, 'rating': 5},
  '/courier/ratings': <dynamic>[],
  '/courier/topups': <dynamic>[],
};

/// مسارات بتترجع Map أو ليستة على حسب البادئة.
final Map<String, dynamic> _prefixFixtures = <String, dynamic>{
  '/provider/delivery-requests': {'enabled': false, 'items': <dynamic>[]},
  '/owner/shops/': <dynamic>[],
};

final Set<String> _dataStrings = <String>{};

void _collectData(dynamic v) {
  if (v is String) {
    if (_arRe.hasMatch(v)) _dataStrings.add(v);
    return;
  }
  if (v is Map) {
    for (final e in v.values) {
      _collectData(e);
    }
    return;
  }
  if (v is Iterable) {
    for (final e in v) {
      _collectData(e);
    }
  }
}

dynamic _route(String path) {
  final clean = path.split('?').first;
  if (_fixtures.containsKey(clean)) return _fixtures[clean];
  for (final k in _prefixFixtures.keys) {
    if (clean.startsWith(k)) return _prefixFixtures[k];
  }
  return const <dynamic>[];
}

class _FakeApi extends http.BaseClient {
  final List<String> calls = <String>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final rawPath = request.url.path;
    final path = rawPath.startsWith('/api') ? rawPath.substring(4) : rawPath;
    calls.add('${request.method} $path');
    final bytes = utf8.encode(jsonEncode(_route(path)));
    return http.StreamedResponse(
      Stream<List<int>>.value(bytes),
      200,
      headers: const <String, String>{
        'content-type': 'application/json; charset=utf-8',
      },
      request: request,
    );
  }
}

// ---------------------------------------------------------------------------
// جمع النصوص المرسومة
// ---------------------------------------------------------------------------
class _Hit {
  final String text;
  final String where;
  const _Hit(this.text, this.where);
}

List<_Hit> _collect(WidgetTester t) {
  final seen = <String>{};
  final out = <_Hit>[];
  void add(String s, String where) {
    final v = s.trim();
    if (v.isEmpty) return;
    if (!seen.add(v)) return;
    out.add(_Hit(v, where));
  }

  for (final e in t.allElements) {
    final ro = e.renderObject;
    if (ro is RenderParagraph) {
      add(ro.text.toPlainText(), 'text/${e.widget.runtimeType}');
    } else if (ro is RenderEditable) {
      add(ro.text?.toPlainText() ?? '', 'editable/${e.widget.runtimeType}');
    }
    final w = e.widget;
    if (w is m.Tooltip) add(w.message ?? '', 'tooltip');
    if (w is m.TextField) {
      final d = w.decoration;
      if (d != null) {
        add(d.hintText ?? '', 'hintText');
        add(d.labelText ?? '', 'labelText');
        add(d.helperText ?? '', 'helperText');
        add(d.errorText ?? '', 'errorText');
        add(d.counterText ?? '', 'counterText');
        add(d.prefixText ?? '', 'prefixText');
        add(d.suffixText ?? '', 'suffixText');
      }
      add(w.controller?.text ?? '', 'fieldText');
    }
    if (w is m.Semantics) {
      add(w.properties.label ?? '', 'semantics');
    }
  }
  return out;
}

/// كل النصوص المستثناة (بيانات السيرفر + مدخلات الهارنس + اسم العلامة) في
/// ليستة واحدة مرتبة بالأطول الأول: الاستبدال بمفتاح قصير الأول كان بيقطّع
/// مفتاح أطول («كشري» جوه «طبق كشري») ويسيب بقية عربي وهمية.
List<String> _exclusions() {
  final all = <String>{..._dataStrings, ..._extraData, _brand}.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  return all;
}

String _residue(String s) {
  var x = s;
  for (final d in _exclusions()) {
    if (d.isNotEmpty && x.contains(d)) x = x.replaceAll(d, ' ');
  }
  return x.replaceAll(RegExp(r'\s+'), ' ').trim();
}

Set<String> _extraData = <String>{};

/// أسماء الشاشات اللي فشلت في المسح — الحارس بيفشل لو فيه أي واحدة.
final List<String> _sweepFails = <String>[];

String _residueExtra(String s) => _residue(s);

List<_Hit> _leaks(List<_Hit> hits) {
  final out = <_Hit>[];
  for (final h in hits) {
    if (_arRe.hasMatch(_residueExtra(h.text))) out.add(h);
  }
  return out;
}

// ---------------------------------------------------------------------------
// الهارنس
// ---------------------------------------------------------------------------
Widget _wrap(Widget child) {
  final s = AppSettings.instance;
  return AppLangScope(
    settings: s,
    child: AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        AppColors.use(s.dark ? darkPalette : lightPalette);
        return m.MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: s.locale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: AppTheme.build(lightPalette),
          builder: (context, c) => Directionality(
            textDirection: s.direction,
            child: c!,
          ),
          home: child is m.Scaffold ? child : m.Scaffold(body: child),
        );
      },
    ),
  );
}

Future<void> _boot(WidgetTester t,
    {required bool liveMode, AppLang lang = AppLang.ar}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  AppSettings.instance.resetForTest(lang: lang);
  api.LaqinoApi.lang = lang == AppLang.en ? 'en' : 'ar';
  api.LaqinoApi.regionId = 7;
  live.client = api.LaqinoApi(base: 'http://127.0.0.1:9', client: _FakeApi());
  live.active = liveMode;
  live.guest = false;
  live.userRole = 'customer';
  live.userName = null;
  live.userPhone = null;
  live.activeRegion = const Region(7, 'الجيزة', level: 1);
  live.gpsRegionTried = true;
  live.communityEnabled = true;
  live.canCourier = true;
  live.canPharmacy = true;
  live.canShop = true;
}

Future<void> _settle(WidgetTester t, List<String> notes, {int rounds = 16}) async {
  for (var i = 0; i < rounds; i++) {
    try {
      await t.pump(const Duration(milliseconds: 100));
    } catch (e) {
      notes.add('pump: $e');
    }
    Object? ex;
    var guard = 0;
    while ((ex = t.takeException()) != null && guard < 8) {
      guard++;
      final msg = '$ex'.replaceAll('\n', ' ');
      notes.add('${ex.runtimeType}: ${msg.substring(0, min(200, msg.length))}');
    }
  }
}

class _Case {
  final String name;
  final Widget Function() build;
  final bool liveMode;

  /// نصوص عربي الهارنس نفسه بيتمرّرها للودجت كمدخلات (داتا أو لابل من
  /// المتصل). الودجت بيعرضها زي ما هي، فمش عيب فيه — المسؤول عنها هو شاشة
  /// الأب اللي بتستدعيه، ودي بتتفحص لوحدها.
  final List<String> callerData;
  const _Case(this.name, this.build,
      {this.liveMode = true, this.callerData = const []});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  _collectData(_fixtures);
  _dataStrings.add('الجيزة'); // اسم المنطقة اللي الهارنس بيحطها في live.activeRegion

  final cases = <_Case>[
    _Case('AboutPage', () => const AboutPage()),
    _Case('AddListingScreen', () => const AddListingScreen()),
    _Case('AppNavBar', () => AppNavBar(cart: CartModel())),
    _Case('AppBottomNav',
        () => app_main.AppBottomNav(selectedIndex: 0, onSelect: (_) {})),
    _Case('CartPage', () => CartPage(cart: CartModel())),
    _Case('PharmacyCartStopsSection', () => const PharmacyCartStopsSection()),
    _Case('ShopCartStopsSection', () => const ShopCartStopsSection(shopId: 11)),
    _Case('CourierCartPanel', () => const CourierCartPanel()),
    _Case('ChatListScreen', () => const ChatListScreen()),
    _Case('ChatThreadScreen',
        () => ChatThreadScreen(
              thread: ChatThread(
                id: '1',
                listingTitle: 'دراجة للبيع',
                listingPrice: 900,
                sellerName: 'أحمد',
              ),
            ),
        callerData: ['دراجة للبيع', 'أحمد']),
    _Case('CircleHomePage', () => const CircleHomePage()),
    _Case('CircleJoinForm', () => CircleJoinForm(onJoined: () {})),
    _Case('CircleDeliveryCodePage',
        () => const CircleDeliveryCodePage(requestId: 1)),
    _Case('CircleDeliveryCodeLive',
        () => const CircleDeliveryCodeLive(requestId: 1, isOwner: true)),
    _Case('CircleInvitePage', () => const CircleInvitePage()),
    _Case('MyCircleRequestsPage', () => const MyCircleRequestsPage()),
    _Case('NewCircleRequestPage', () => const NewCircleRequestPage()),
    _Case('NewCircleRequestLive', () => const NewCircleRequestLive()),
    _Case('CircleNotifPrefsScreen', () => const CircleNotifPrefsScreen()),
    _Case('PenaltiesScreen', () => const PenaltiesScreen()),
    _Case('CircleRequestDetailPage',
        () => const CircleRequestDetailPage(requestId: 1)),
    _Case('CircleRequestLivePage',
        () => const CircleRequestLivePage(requestId: 1)),
    _Case('TrustPointsScreen', () => const TrustPointsScreen()),
    _Case('VerificationScreen', () => const VerificationScreen()),
    _Case('CourierDashboardScreen', () => const CourierDashboardScreen()),
    _Case('CourierRequestHeader',
        () => CourierRequestHeader(items: const [], busy: false, onRequest: () {})),
    _Case('CrashReportScreen', () => const CrashReportScreen()),
    _Case('DeliveryPage', () => const DeliveryPage(forceCanvas: true)),
    _Case('DeliveryDashboardPage',
        () => const DeliveryDashboardPage(base: '/provider')),
    _Case('DeliveryLiveTrackingPage',
        () => const DeliveryLiveTrackingPage(orderId: 1)),
    _Case('FareCourierCard',
        () => const FareCourierCard(courierId: 1, name: 'كابتن محمد'),
        callerData: ['كابتن محمد']),
    _Case('DirectoryDetailPage',
        () => const DirectoryDetailPage(
            kind: 'doctors', id: 3, name: 'د. سارة'),
        callerData: ['د. سارة']),
    _Case('DirectoryLivePage.doctors',
        () => const DirectoryLivePage(kind: DirectoryKind.doctors)),
    _Case('DirectoryLivePage.labs',
        () => const DirectoryLivePage(kind: DirectoryKind.labs)),
    _Case('DrugSearchPage', () => const DrugSearchPage()),
    _Case('EditListingScreen',
        () => EditListingScreen(listing: const {
              'id': 1,
              'title': 'دراجة للبيع',
              'description': 'حالة جيدة',
              'price': 900,
              'status': 'approved',
              'contact_mode': 'both',
            }),
        callerData: ['دراجة للبيع', 'حالة جيدة']),
    _Case('FavoritesScreen', () => const FavoritesScreen()),
    _Case('HomeTab',
        () => HomeTab(cart: CartModel(), onGoToTab: (_) {})),
    _Case('MedicineInquiriesPage', () => const MedicineInquiriesPage()),
    _Case('ItemOptionsSheetV2',
        () => ItemOptionsSheetV2(
              item: MenuItem('كشري', 'طبق كشري', 45, m.Icons.rice_bowl,
                  m.Colors.orange, m.Colors.red),
            ),
        callerData: ['كشري', 'طبق كشري']),
    _Case('JoinApplicationsPage', () => const JoinApplicationsPage()),
    _Case('RegionPickerField',
        () => RegionPickerField(
            value: const Region(7, 'الجيزة', level: 1), onPicked: (_) {})),
    _Case('CourierApplyPage', () => const CourierApplyPage()),
    _Case('ProviderApplyPage', () => const ProviderApplyPage()),
    _Case('ShopApplyPage', () => const ShopApplyPage()),
    _Case('LegalWebPage',
        () => const LegalWebPage(
            title: 'سياسة الخصوصية', url: 'https://laqino.tech/privacy'),
        callerData: ['سياسة الخصوصية']),
    _Case('LiveCartPage', () => LiveCartPage(cart: CartModel())),
    _Case('LiveTrackingPage', () => const LiveTrackingPage(orderId: 1)),
    _Case('LoginScreen', () => LoginScreen(onLogin: () {})),
    _Case('MarketTab', () => MarketTab(cart: CartModel())),
    _Case('ProductPage',
        () => ProductPage(
            ad: MarketAd('دراجة للبيع', 'دراجات', 900, 'الدقي',
                m.Icons.pedal_bike, m.Colors.orange, m.Colors.red)),
        callerData: ['دراجة للبيع', 'دراجات', 'الدقي']),
    _Case('MarketHubTab', () => MarketHubTab(cart: CartModel())),
    _Case('MedTopSections', () => MedTopSections(cart: CartModel())),
    _Case('PharmacyChip',
        () => PharmacyChip(name: 'صيدلية النور', addr: 'الدقي', open: true)),
    _Case('AllPharmaciesPage',
        () => const AllPharmaciesPage(items: <Never>[])),
    _Case('WordBoundText',
        () => WordBoundText('نص طويل للاختبار',
            style: const m.TextStyle(fontSize: 14)),
        callerData: ['نص طويل للاختبار']),
    _Case('MedicalProductsPage', () => const MedicalProductsPage()),
    _Case('MyDeliveryOrdersPage', () => const MyDeliveryOrdersPage()),
    _Case('MyListingsPage', () => const MyListingsPage()),
    _Case('NavyHeroArabicName', () {
      // اسم مستخدم عربي (بيانات): الأفاتار ممنوع يرسم حرف عربي في وضع إنجليزي.
      live.active = true;
      live.userName = 'علي حسن';
      return NavyHero(title: 'الرئيسية', subtitle: 'أهلاً بيك');
    }, callerData: const ['علي حسن', 'أهلاً بيك']),
    _Case('NavyHero',
        () => NavyHero(title: 'الرئيسية', subtitle: 'أهلاً بيك'),
        callerData: ['الرئيسية', 'أهلاً بيك']),
    _Case('NotificationsScreen', () => const NotificationsScreen()),
    _Case('PharmacyTab', () => PharmacyTab(cart: CartModel())),
    _Case('PharmacyDashboardScreen', () => const PharmacyDashboardScreen()),
    _Case('PhTabChip',
        () => PhTabChip(
            label: 'الطلبات',
            icon: m.Icons.list,
            selected: true,
            onTap: () {})),
    _Case('PhTabStrip',
        () => PhTabStrip(
            tabs: const [(index: 0, label: 'الطلبات', icon: m.Icons.list)],
            selected: 0,
            onSelect: (_) {})),
    _Case('LivePharmacyPage',
        () => const LivePharmacyPage(pharmacyId: 246, name: 'صيدلية النور')),
    _Case('MyProductOrdersPage', () => const MyProductOrdersPage()),
    _Case('PharmacySectionCard',
        () => PharmacySectionCard(
            cardKey: const m.Key('a'),
            label: 'عروض',
            icon: m.Icons.local_offer,
            width: 120,
            selected: true,
            onTap: () {})),
    _Case('PharmacyProductsTab', () => const PharmacyProductsTab()),
    _Case('PharmacyStorefrontPage',
        () => PharmacyStorefrontPage(
            pharmacy: const Pharmacy('صيدلية النور', 'الدقي'),
            cart: CartModel())),
    _Case('ProductDetailsPage',
        () => ProductDetailsPage(
            product: const {
              'id': 1,
              'title': 'بانادول',
              'price': 55,
              'description': 'علبة 20 قرص',
            },
            pharmacyId: 246,
            pharmacyName: 'صيدلية النور',
            pharmacyAddress: 'الدقي'),
        callerData: ['بانادول', 'علبة 20 قرص']),
    _Case('ProfileTab', () => ProfileTab(onLogout: () {})),
    _Case('RegionScreen', () => const RegionScreen()),
    _Case('ResetPasswordScreen', () => const ResetPasswordScreen()),
    _Case('RestaurantsTab', () => RestaurantsTab(cart: CartModel())),
    _Case('RestaurantPage',
        () => RestaurantPage(
            cart: CartModel(),
            restaurant: Restaurant('مطعم الشرق', 'مطاعم', 'الدقي', 'شارع 9', 12,
                m.Icons.restaurant, m.Colors.orange, m.Colors.red,
                id: 11))),
    _Case('RxUploadScreen', () => const RxUploadScreen()),
    _Case('RxDetailScreen', () => const RxDetailScreen(id: 1)),
    _Case('RxQuoteDetailScreen',
        () => RxQuoteDetailScreen(rxId: 1, quote: const {
              'provider_id': 246,
              'provider_name': 'صيدلية النور',
              'total': 120,
              'price': 120,
              'items': [
                {'name': 'أموكسيل', 'qty': 1, 'price': 120}
              ],
            }),
        callerData: ['صيدلية النور', 'أموكسيل']),
    _Case('RxProviderBody',
        () => RxProviderBody(
            rx: const {
              'id': 1,
              'status': 'pending',
              'items': <dynamic>[],
              'customer_name': 'سيد العميل',
            },
            onChanged: () async {}),
        callerData: const ['سيد العميل']),
    _Case('SearchLivePage', () => const SearchLivePage()),
    _Case('ShopDashboardScreen', () => const ShopDashboardScreen()),
    _Case('ShopItemOptionsScreen',
        () => const ShopItemOptionsScreen(
            shopId: 11, itemId: 1, itemName: 'صنف'),
        callerData: ['صنف']),
    _Case('PickupCodeCard', () => const PickupCodeCard(code: '1234')),
    _Case('OrderTimelineCard',
        () => OrderTimelineCard(
            statusLabel: 'قيد التجهيز',
            badgeBg: m.Colors.green,
            badgeColor: m.Colors.white,
            progress: 0.5,
            steps: const [('استلمنا الطلب', '10:00', true, true)]),
        callerData: ['قيد التجهيز', 'استلمنا الطلب']),
    _Case('TrackingEmptyState',
        () => const TrackingEmptyState(message: 'مفيش طلبات'),
        callerData: ['مفيش طلبات']),
    _Case('VerifyPhoneScreen',
        () => const VerifyPhoneScreen(phone: '01000000005', purpose: 'signup')),
  ];

  for (final c in cases) {
    testWidgets('SWEEP ${c.name}', (t) async {
      t.view.physicalSize = const Size(430, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      final notes = <String>[];
      _extraData = c.callerData.toSet();
      try {
        await _boot(t, liveMode: c.liveMode);
        await t.pumpWidget(_wrap(c.build()));
        await _settle(t, notes);
        final before = _collect(t);
        final arBefore = before.where((h) => _arRe.hasMatch(h.text)).length;
        // تبديل ذهاب وعودة: بعض الشاشات بتخلص تحميل بعد أول تبديل، فمحتواها
        // ما اتفحصش وهو عربي. الرجوع للعربي بيخلي المحتوى المتأخر يتعرض عربي،
        // والتبديل الأخير للإنجليزي هو اللي بيتحكم عليه.
        await AppSettings.instance.setLang(AppLang.en);
        await _settle(t, notes);
        await AppSettings.instance.setLang(AppLang.ar);
        await _settle(t, notes);
        final arMid = _collect(t);
        await AppSettings.instance.setLang(AppLang.en);
        await _settle(t, notes);
        final after = _collect(t);
        final arMidCount = arMid.where((h) => _arRe.hasMatch(h.text)).length;
        final leaks = _leaks(after);
        final payload = <String, dynamic>{
          'ar_before': arBefore,
          'ar_mid': arMidCount,
          'texts_after': after.length,
          'notes': notes.take(4).toList(),
        };
        // مرحلة تانية: نفس الشاشة بتتفتح إنجليزي من الأول (من غير تبديل).
        // الفرق بين المرحلتين بيفرّق بين عيبين: نص مش في القاموس أصلًا
        // (بيسرّب في الحالتين)، ونص بيتبني في build مش معتمد على نطاق اللغة
        // فبيفضل بالعربي القديم بعد التبديل بس.
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
        await _boot(t, liveMode: c.liveMode, lang: AppLang.en);
        await t.pumpWidget(_wrap(c.build()));
        await _settle(t, notes);
        final freshEn = _leaks(_collect(t));
        payload['fresh_en_leaks'] = [
          for (final h in freshEn)
            {'text': h.text, 'residue': _residueExtra(h.text)}
        ];

        if (leaks.isEmpty) {
          payload['status'] = 'PASS';
          print('SWEEP|${c.name}|PASS|${jsonEncode(payload)}');
        } else {
          payload['status'] = 'FAIL';
          payload['leaks'] = [
            for (final h in leaks)
              {
                'text': h.text,
                'residue': _residueExtra(h.text),
                'where': h.where
              }
          ];
          _sweepFails.add(c.name);
          print('SWEEP|${c.name}|FAIL|${jsonEncode(payload)}');
        }
      } catch (e) {
        final msg = '$e'.replaceAll('\n', ' ');
        _sweepFails.add('${c.name} (build)');
        print('SWEEP|${c.name}|BUILD_FAIL|${jsonEncode({
              'error': msg.substring(0, min(500, msg.length)),
              'notes': notes.take(4).toList(),
            })}');
      } finally {
        try {
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 60));
        } catch (_) {}
        while (t.takeException() != null) {}
      }
    });
  }

  // الحارس: أي شاشة فيها حرف عربي بعد التبديل بتفشّل السويتة نفسها، مش بس
  // بتطبع سطر. ده اللي بيمنع رجوع العيب في شاشة جديدة.
  test('كل الشاشات عدّت مسح تبديل اللغة', () {
    expect(_sweepFails, isEmpty,
        reason: 'شاشات فيها نص عربي بعد التبديل: ${_sweepFails.join(', ')}');
  });
}
