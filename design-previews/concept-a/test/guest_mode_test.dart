// وضع الزائر (قرار المالك 8 ديسمبر 2026):
//   1) الزائر بيتصفح محتوى السيرفر الحقيقي لمنطقته (محلات + صيدليات قريبة)
//      من غير توكن — التحميل مش مربوط بالدخول.
//   2) مفيش هوية وهمية في «حسابي» (اسم/رقم/عدد طلبات/شارة) ولا لوحات أدوار.
//   3) أي فعل تنفيذي بيطلع رسالة زرقاء «لازم تسجيل دخول» والضغط عليها بيفتح
//      شاشة الدخول.
//   4) شاشة الإعلان مالهاش رقم افتراضي 01012345678.
// أوفلاين بالكامل: عميل وهمي + شجرة widgets حقيقية.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/guest_gate.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/push.dart';
import 'package:concept_a/screens/add_listing.dart';
import 'package:concept_a/screens/login.dart';
import 'package:concept_a/screens/profile.dart';

/// عميل وهمي: بيرد على نداءات التصفح العلنية وبيعدّها، وبيرفض أي توكن.
class _GuestApi extends api.LaqinoApi {
  _GuestApi() : super(base: 'http://127.0.0.1:9');
  int shopCalls = 0;
  int pharmacyCalls = 0;

  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async {
    shopCalls++;
    return [
      api.Shop(7, 'صيدلية النور', 'صيدليات', 'الرياض', 'شارع الجمهورية', true, 3,
          null, null),
    ];
  }

  @override
  Future<List> shopTypes() async => const [];

  @override
  Future<List> nearbyPharmacies(
      {double? lat, double? lng, int? regionId}) async {
    pharmacyCalls++;
    lastPharmaciesNeedsRegion = false;
    return const [];
  }

  @override
  Future<List> homeCampaigns() async => const [];

  @override
  Future<List?> homeSections() async => null;

  @override
  Future<Map?> features() async => const {'labs': true};
}

void _guest() {
  live.active = false;
  live.guest = true;
  live.client = _GuestApi();
  live.currentRegion =
      const Region(12, 'الرياض', level: 1, nameAr: 'الرياض', nameEn: 'Riyadh');
  live.gpsRegionId = null;
  live.gpsRegionTried = true; // مفيش GPS في التست
}

void main() {
  test('الزائر بيحمّل المحلات والصيدليات القريبة من السيرفر من غير دخول',
      () async {
    _guest();
    final f = live.client as _GuestApi;
    restaurants = <Restaurant>[];
    live.nearbyPharmacies = const [];

    await live.loadShops();
    await live.loadNearbyPharmacies();

    expect(f.shopCalls, 1, reason: 'قايمة المحلات لازم تتحمّل للزائر');
    expect(f.pharmacyCalls, 1, reason: 'الصيدليات القريبة لازم تتحمّل للزائر');
    expect(restaurants.map((r) => r.name), contains('صيدلية النور'));
    expect(live.shopsNeedRegion, isFalse);
  });

  test('وضع الزائر مش بيفتح الأفعال: browsing شغال و active مقفول', () {
    _guest();
    expect(live.browsing, isTrue);
    expect(live.active, isFalse);
    live.guest = false;
    expect(live.browsing, isFalse);
  });

  testWidgets('حسابي للزائر: مفيش هوية وهمية ولا لوحات أدوار', (t) async {
    _guest();
    // حتى لو علم قديم فاضل من جلسة سابقة، الزائر ميشوفش لوحة.
    live.canCourier = true;
    live.canPharmacy = true;
    live.canShop = true;
    live.orderCount = 24;

    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: ProfileTab(onLogout: () {}))));
    await t.pump(const Duration(milliseconds: 200));

    expect(find.text('محمد أحمد'), findsNothing);
    expect(find.text('01012345678'), findsNothing);
    expect(find.textContaining('01012345678'), findsNothing);
    expect(find.text('24'), findsNothing);
    expect(find.byKey(const Key('profile_name')), findsOneWidget);
    expect(find.text('زائر'), findsOneWidget);
    expect(find.text('لوحاتك'), findsNothing);
    expect(find.text('لوحة الدليفري'), findsNothing);
    expect(find.text('لوحة الصيدلية'), findsNothing);
    expect(find.text('لوحة المحل'), findsNothing);
    expect(find.byKey(const Key('profile_guest_login')), findsOneWidget);
    // زرار الدخول في آخر الشاشة: بنمرّر له بدل ما نفترض إنه مبني وهو بره الشاشة.
    await t.scrollUntilVisible(
        find.byKey(const Key('profile_guest_login_btn')), 300);
    expect(find.byKey(const Key('profile_guest_login_btn')), findsOneWidget);

    live.canCourier = false;
    live.canPharmacy = false;
    live.canShop = false;
    live.orderCount = null;
  });

  testWidgets('أي فعل للزائر: رسالة زرقاء، والضغط عليها يفتح شاشة الدخول',
      (t) async {
    _guest();
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      navigatorKey: Push.navigatorKey,
      home: Scaffold(
        body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      ),
    ));

    final allowed = requireLogin(ctx, action: 'إضافة إعلان');
    expect(allowed, isFalse, reason: 'الزائر مايعديش بوابة الفعل');
    await t.pumpAndSettle(); // الرسالة تخلص أنيميشن الدخول قبل الضغط

    expect(find.byKey(const Key('guest_login_prompt')), findsOneWidget);
    expect(find.textContaining('لازم تسجيل دخول'), findsWidgets);

    await t.tap(find.byKey(const Key('guest_login_prompt_tap')));
    await t.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget,
        reason: 'الضغط على الرسالة يفتح شاشة الدخول مباشرة');
  });

  testWidgets('المسجّل بيفوت بوابة الفعل من غير رسالة', (t) async {
    live.active = true;
    live.guest = false;
    live.client = _GuestApi();
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(
      navigatorKey: Push.navigatorKey,
      home: Scaffold(
        body: Builder(builder: (c) {
          ctx = c;
          return const SizedBox();
        }),
      ),
    ));
    expect(requireLogin(ctx, action: 'إضافة إعلان'), isTrue);
    await t.pump();
    expect(find.byKey(const Key('guest_login_prompt')), findsNothing);
    live.active = false;
  });

  testWidgets('شاشة الإعلان مالهاش رقم افتراضي', (t) async {
    _guest();
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: const AddListingScreen(),
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('01012345678'), findsNothing);
    expect(find.textContaining('01012345678'), findsNothing);
  });
}
