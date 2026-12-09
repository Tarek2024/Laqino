import 'dart:io';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/ops_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// مكان خطوط Material جوه SDK فلاتر: من FLUTTER_ROOT لو موجود، وإلا من مسار dart اللي بيشغّل
/// التيست: من `bin/cache/dart-sdk/bin/dart` لمجلد `bin/cache/artifacts/material_fonts` في نفس الـSDK.
/// مسار ثابت زي /tmp/f335 كان بيخلّي تيستات الجولدن تفشل على أي جهاز تاني.
String? _materialFontsDir() {
  final root = Platform.environment['FLUTTER_ROOT'];
  final fromDart = File(Platform.resolvedExecutable).parent.parent.parent.path;
  for (final dir in <String>[
    if (root != null && root.isNotEmpty) '$root/bin/cache/artifacts/material_fonts',
    '$fromDart/artifacts/material_fonts',
  ]) {
    if (Directory(dir).existsSync()) return dir;
  }
  return null;
}

/// مركز العمليات في تطبيق الإدارة — تيست تفاعلي حقيقي: بنضغط على الفلاتر وبنتوسّع
/// في الصفوف وبندوس على «تبديل المندوب»، وبناخد golden لكل حالة من الخمسة.
/// البيانات وهمية بالكامل (FakeApi) — مفيش أي اتصال بأي سيرفر.

class FakeApi extends AdminApi {
  // مندوب متاح افتراضي: زرار «تعيين مندوب» بقى بيتقفل لما مفيش مندوب متاح،
  // فالتيست لازم يوري الحالة الطبيعية (وفيه حالات بتمرّر ليستة مخصوصة).
  FakeApi(this.feed, {this.couriers = const <OrderCourier>[OrderCourier(id: 999, name: 'مندوب متاح')]});
  final Feed feed;
  final List<OrderCourier> couriers;
  final List<String> calls = <String>[];

  @override
  String get baseUrl => 'http://127.0.0.1:1';
  @override
  String? get token => 'test';

  @override
  Future<Feed> notifications({int limit = 30, int offset = 0}) async => feed;
  @override
  Future<List<DeliveryOrder>> orders() async => const <DeliveryOrder>[
        DeliveryOrder(id: 1, status: 'searching', version: 3),
        DeliveryOrder(id: 2, status: 'assigned', version: 7),
        DeliveryOrder(id: 3, status: 'picked_up', version: 9),
      ];
  @override
  Future<List<OrderCourier>> orderCouriers(int id) async => couriers;
  @override
  Future<void> assignOrder(int id, int courierId, {required int expectedVersion, String? reason}) async {
    calls.add('assign:$id:$courierId:$expectedVersion:${reason ?? ''}');
  }

  @override
  Future<void> reassignOrder(int id) async => calls.add('reassign:$id');
  @override
  Future<void> completeOrder(int id, String reason) async => calls.add('complete:$id:$reason');
  @override
  Future<void> resolveDispute(int id, String outcome, String reason) async => calls.add('dispute:$id:$outcome:$reason');
  @override
  Future<void> cancelOrder(int id, String reason) async => calls.add('cancel:$id');
  @override
  Future<List<Courier>> cartCouriers({int? orderId}) async => const <Courier>[Courier(id: 5, name: 'مندوب سلة')];
  @override
  Future<void> cartAssign(int id, int courierId, {double? fee}) async => calls.add('cartAssign:$id:$courierId');
  @override
  Future<void> cartComplete(int id, String reason) async => calls.add('cartComplete:$id');

  @override
  Future<String> login(String phone, String password) async => 't';
  @override
  Future<Map<String, dynamic>> me() async => <String, dynamic>{'id': 1, 'role': 'admin', 'name': 'مدير'};
  @override
  Future<List<RxItem>> prescriptions(String status) async => const <RxItem>[];
  @override
  Future<List<CartOrder>> cartOrders({String status = 'all'}) async => const <CartOrder>[];
  @override
  Future<void> archivePrescription(int id, String reason) async {}
  @override
  Future<void> unarchivePrescription(int id) async {}
  @override
  Future<void> cartCancel(int id, String reason) async {}
  @override
  Future<void> cartShopDelivery(int id, {String? reason}) async {}
  @override
  Future<List<Pharmacy>> pharmacies() async => const <Pharmacy>[];
  @override
  Future<RxTransfer> forwardPrescription(int rxId, int providerUserId) async => throw UnimplementedError();
  @override
  Future<void> rejectPrescription(int rxId, String reason) async {}
  @override
  Future<void> markNotificationsRead() async {}
  @override
  Future<void> registerDevice(String fcmToken) async {}
  @override
  Future<void> unregisterDevice(String fcmToken) async {}
  @override
  Future<void> logout() async {}
  @override
  Future<Uint8List> image(int fileId) async => Uint8List(0);
}

const int kNow = 1796760000; // 8 ديسمبر 2026، 10 م بتوقيت القاهرة

Feed buildFeed() => Feed(
      unread: 5,
      needs: 4,
      total: 8,
      counts: const <String, int>{'all': 8, 'rx': 1, 'delivery': 3, 'cart': 1, 'courier': 2, 'product': 1, 'partial': 1, 'needs': 4},
      items: <FeedItem>[
        // ١) طلب دليفري لسه بيدوّر على مندوب
        const FeedItem(
          kind: 'delivery', id: 1, status: 'searching', customer: 'منى عبد الرحمن',
          phone: '01044440001',
          party: 'مطعم النور — الدقي', originName: 'مطعم النور', region: 'مركز الدقي',
          needs: 'من غير مندوب من 32 دقيقة', minutes: 32, at: kNow, amount: 25,
          pickup: 'مطعم النور — الدقي', dropoff: '٧ شارع الجيزة — الدور ٣',
          details: '٢ وجبة مشاوي + كشرى',
        ),
        // ٢) طلب عليه مندوب → التبديل متاح
        const FeedItem(
          kind: 'delivery', id: 2, status: 'assigned', customer: 'منى عبد الرحمن', courierId: 11,
          party: 'مطعم البركة', originName: 'مطعم البركة', region: 'مركز المهندسين',
          courier: 'مندوب أحمد', accepted: true, acceptedAt: kNow - 600, fare: 35, fareStatus: 'approved',
          at: kNow - 1200, dropoff: '١٢ شارع جامعة الدول',
        ),
        // ٣) مع المندوب → مفيش تبديل
        const FeedItem(
          kind: 'delivery', id: 3, status: 'picked_up', customer: 'منى عبد الرحمن',
          party: 'مطعم البركة', originName: 'مطعم البركة', region: 'مركز المهندسين',
          courier: 'مندوب أحمد', accepted: true, acceptedAt: kNow - 2400, fare: 35, fareStatus: 'approved',
          at: kNow - 3000, dropoff: '١٢ شارع جامعة الدول',
        ),
        // ٤) طلب مندوب من صيدلية (نوع مؤسسة)
        const FeedItem(
          kind: 'courier', id: 4, status: 'searching', customer: 'صيدلية النور',
          origin: 'provider_pickup', originLabel: 'طلب مندوب من صيدلية', originName: 'صيدلية النور',
          party: 'صيدلية النور', region: 'مركز الدقي', needs: 'من غير مندوب من 35 دقيقة',
          minutes: 35, at: kNow - 2100, pdPrice: 40, pdNote: 'معايا روشتة العميل',
          dropoff: '٧ شارع الجيزة — الدور ٣',
        ),
        // ٦) طلب سلة لسه بيدوّر على مندوب (محطتين)
        const FeedItem(
          kind: 'cart', id: 6, status: 'searching', customer: 'منى عبد الرحمن',
          party: 'مطعم البركة، صيدلية الرحمة', region: 'مركز الدقي',
          needs: 'من غير مندوب من 50 دقيقة', minutes: 50, at: kNow - 3000, amount: 310,
          dropoff: '١٢ شارع التحرير',
          stops: <OpsStop>[
            OpsStop(shop: 'مطعم البركة', state: 'accepted', total: 210),
            OpsStop(shop: 'صيدلية الرحمة', state: 'new', total: 100),
          ],
        ),
        // ٥) روشتة فيها رد جزئي
        const FeedItem(
          kind: 'rx', id: 5, status: 'forwarded', customer: 'منى عبد الرحمن',
          party: 'صيدلية الشفاء، صيدلية النور', region: 'مركز الدقي', at: kNow - 3600,
          partial: true, searchState: 'ended_partial', sent: 2, replied: 1, partialCount: 1, refused: 0, silent: 1, expired: 0,
          pharmacies: <OpsPharmacy>[
            OpsPharmacy(pharmacy: 'صيدلية الشفاء', state: 'رد', region: 'مركز المهندسين', pool: 'replied',
                at: kNow - 900, shape: 'partial', available: 3, total: 5, price: 180, review: 'approved'),
            OpsPharmacy(pharmacy: 'صيدلية النور', state: 'سكت', region: 'مركز الدقي', pool: 'received', at: kNow - 1500),
          ],
        ),
        // ٧) طلب منتجات لسه مستني قبول الصيدلية (مفيش مندوب ولا طلب دليفري لسه)
        const FeedItem(
          kind: 'product', id: 7, status: 'new', pre: true, customer: 'منى عبد الرحمن',
          phone: '01044440001', party: 'صيدلية الرحمة', originName: 'صيدلية الرحمة',
          origin: 'product_order', originLabel: 'طلب منتجات من صيدلية',
          region: 'مركز الدقي', amount: 120, at: kNow - 4200,
          needs: 'مستني قبول الصيدلية من 20 دقيقة', minutes: 20,
          dropoff: '١٢ شارع التحرير',
        ),
        // ٨) المحل بيطلب مندوب يستلم منه — بلا أجرة داخل التطبيق
        const FeedItem(
          kind: 'courier', id: 8, status: 'searching', customer: 'مطعم البركة',
          origin: 'shop_pickup', originLabel: 'طلب مندوب من محل', originName: 'مطعم البركة',
          party: 'مطعم البركة', region: 'مركز الدقي', at: kNow - 120, minutes: 2,
          noFeeInApp: true, fee: 0, fareStatus: 'approved', phone: '01044440008',
        ),
      ],
    );

Future<void> pumpHub(WidgetTester tester, FakeApi api, {Size size = const Size(860, 1800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: ThemeData(useMaterial3: true, fontFamily: 'NotoKufi', fontFamilyFallback: const <String>['Roboto']),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(body: OpsHubScreen(api: api, onSessionExpired: () {})),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<bool> _scrollFind(WidgetTester tester, Finder list, Finder target, double dx) async {
  for (var i = 0; i < 12; i++) {
    if (target.evaluate().isNotEmpty) return true;
    await tester.drag(list, Offset(dx, 0), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
  return target.evaluate().isNotEmpty;
}

/// بيدوّر على النص ولو مش مبني (الفلاتر قايمة أفقية lazy) بيسحب القوايم الأفقية
/// في الاتجاهين لحد ما يظهر، وبعدها بيدوس عليه دوسة حقيقية.
Future<void> tapText(WidgetTester tester, String text) async {
  var f = find.textContaining(text, findRichText: true);
  if (f.evaluate().isEmpty) {
    for (final e in find.byType(ListView).evaluate().toList()) {
      final list = find.byWidget(e.widget).first;
      if (await _scrollFind(tester, list, f, -150)) break;
      if (await _scrollFind(tester, list, f, 150)) break;
    }
  }
  expect(f, findsWidgets, reason: 'مفيش عنصر مكتوب عليه «$text»');
  await tester.ensureVisible(f.first);
  await tester.pumpAndSettle();
  await tester.tap(f.first, warnIfMissed: false);
  await tester.pumpAndSettle();
}

bool fontsReady = false;

void main() {
  setUpAll(() async {
    // خط أيقونات Material عشان الأيقونات تطلع صح في الـgolden
    final fontsDir = _materialFontsDir();
    final icons = fontsDir == null ? null : File('$fontsDir/MaterialIcons-Regular.otf');
    if (icons != null && icons.existsSync()) {
      final il = FontLoader('MaterialIcons')..addFont(Future<ByteData>.value(ByteData.sublistView(icons.readAsBytesSync())));
      await il.load();
    }
    fontsReady = File('/usr/share/fonts/truetype/noto/NotoKufiArabic-Regular.ttf').existsSync();
    for (final f in <String>['NotoKufiArabic-Regular.ttf', 'NotoKufiArabic-Bold.ttf']) {
      final path = '/usr/share/fonts/truetype/noto/$f';
      if (File(path).existsSync()) {
        final loader = FontLoader('NotoKufi')..addFont(Future<ByteData>.value(ByteData.sublistView(File(path).readAsBytesSync())));
        await loader.load();
      }
    }
    // NotoKufiArabic مفيهوش أرقام لاتينية ولا علامات ترقيم إنجليزية — في التيست
    // بنحمّل Roboto كخط احتياطي (التطبيق الحقيقي بياخدها من فونت النظام).
    for (final f in <String>['Roboto-Regular.ttf', 'Roboto-Bold.ttf']) {
      if (fontsDir == null) break;
      final path = '$fontsDir/$f';
      if (File(path).existsSync()) {
        final loader = FontLoader('Roboto')..addFont(Future<ByteData>.value(ByteData.sublistView(File(path).readAsBytesSync())));
        await loader.load();
      }
    }
  });

  testWidgets('الحالة ١: طلب دليفري بندور على مندوب + التفاصيل', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, '#1');
    expect(find.textContaining('تعيين مندوب', findRichText: true), findsWidgets);
    expect(find.textContaining('تبديل المندوب', findRichText: true), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/01-delivery-searching.png'));
  });

  testWidgets('الحالة ٢: طلب عليه مندوب → تبديل المندوب بيفتح اختيار المندوب', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed(), couriers: const <OrderCourier>[
      OrderCourier(id: 11, name: 'مندوب أحمد', region: 'مركز المهندسين', coversOrder: true, availableBalance: 220),
      OrderCourier(id: 12, name: 'مندوب سيد', region: 'مركز الدقي', coversOrder: false, blocked: 'region'),
      OrderCourier(id: 13, name: 'مندوب خالد', region: 'مركز المهندسين', coversOrder: true, availableBalance: 180),
    ]);
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, 'معيّن');
    await tapText(tester, '#2');
    expect(find.textContaining('تبديل المندوب', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/02-delivery-assigned.png'));
    await tapText(tester, 'تبديل المندوب');
    expect(find.textContaining('اختار المندوب الجديد', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/03-transfer-picker.png'));
    // اختيار مندوب متاح → شاشة السبب (التبديل محتاج سبب)
    // المندوب الحالي (أحمد، id 11) مستثنى من الشيت — الصورة 03 بتوضح المتاح والممنوع
    await tester.tap(find.text('مندوب خالد').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('سبب تغيير المندوب', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/04-transfer-reason.png'));
  });

  testWidgets('الحالة ٣: مع المندوب → مفيش تبديل ولا تعيين', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, 'مع المندوب');
    await tapText(tester, '#3');
    expect(find.textContaining('تبديل المندوب', findRichText: true), findsNothing);
    expect(find.textContaining('تعيين مندوب', findRichText: true), findsNothing);
    expect(find.textContaining('إلغاء', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/05-delivery-picked-up.png'));
  });

  testWidgets('الحالة ٤: طلب سلة لسه بيدوّر + محطاته', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, 'طلبات سلة');
    await tapText(tester, 'بحث عن مندوب');
    await tapText(tester, '#6');
    expect(find.textContaining('تعيين مندوب', findRichText: true), findsWidgets);
    expect(find.textContaining('مطعم البركة', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/06-cart-searching.png'));
  });

  testWidgets('الحالة ٥: طلب مندوب من صيدلية (النوع والتفاصيل)', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات مندوب');
    await tapText(tester, '#4');
    expect(find.textContaining('طلب مندوب من صيدلية', findRichText: true), findsWidgets);
    expect(find.textContaining('السعر المعروض', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/07-courier-request.png'));
  });

  testWidgets('الحالة ٦: روشتة بردود جزئية (فلتر ردود جزئية)', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'ردود جزئية');
    expect(find.textContaining('صيدلية الشفاء', findRichText: true), findsWidgets);
    expect(find.textContaining('رد جزئي', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/08-rx-partial.png'));
  });

  testWidgets('عرض 360: كل الفلاتر كاملة من غير قطع نص', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api, size: const Size(720, 1600)); // 360×800 منطقي
    for (final t in <String>['الكل', 'روشتات', 'طلبات دليفري', 'طلبات مندوب', 'ردود جزئية', 'محتاج تدخل']) {
      expect(find.textContaining(t, findRichText: true), findsWidgets, reason: 'فلتر «$t» مش ظاهر كامل');
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/09-width-360.png'));
    await tapText(tester, 'طلبات دليفري');
    for (final t in <String>['كل الحالات', 'بحث عن مندوب', 'معيّن', 'مع المندوب']) {
      expect(find.textContaining(t, findRichText: true), findsWidgets, reason: 'فلتر حالة «$t» مش ظاهر كامل');
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/10-width-360-delivery.png'));
    await tapText(tester, '#2');
    expect(find.textContaining('تبديل المندوب', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/11-width-360-card.png'));
  });

  test('Feed.fromJson بيقرا العدّادات والإجمالي وأرقام الطلب', () {
    final f = Feed.fromJson(<String, dynamic>{
      'unread': 3,
      'needs': 2,
      'total': 40,
      'truncated': true,
      'counts': <String, dynamic>{'all': 40, 'rx': 5, 'delivery': 30, 'cart': 4, 'courier': 1, 'product': 2, 'partial': 2, 'needs': 2},
      'items': <dynamic>[
        <String, dynamic>{'kind': 'delivery', 'id': 7, 'status': 'searching', 'version': 9, 'courier_id': 3, 'fare_pending': true,
          'phone': '01000000007', 'fee': 0, 'no_fee_in_app': true, 'rx_kind': 'rx', 'pre': false},
      ],
    });
    expect(f.total, 40);
    expect(f.needs, 2);
    expect(f.counts['delivery'], 30);
    expect(f.counts['cart'], 4);
    expect(f.counts['needs'], 2);
    expect(f.counts['product'], 2);
    expect(f.truncated, isTrue, reason: 'السيرفر بيقول لو قصّ عند 200 صف');
    final it = f.items.single;
    expect(it.version, 9);
    expect(it.courierId, 3);
    expect(it.farePending, isTrue);
    expect(it.phone, '01000000007');
    expect(it.noFeeInApp, isTrue);
    expect(it.canAssignCourier, isFalse, reason: 'قاومة أجرة معلقة بتقفل التعيين');
  });

  test('قواعد الأزرار على الحالات الحرجة', () {
    FeedItem mk(String kind, String status, {bool farePending = false}) =>
        FeedItem(kind: kind, id: 1, status: status, farePending: farePending);
    expect(mk('delivery', 'disputed').canResolveDispute, isTrue);
    expect(mk('delivery', 'disputed').canCompleteManual, isFalse,
        reason: 'الاعتراض بيتحسم بـ«حسم الاعتراض» عشان يتسجل القرار والعمولة');
    expect(mk('product', 'new').canCancel, isFalse);
    expect(mk('product', 'new').canAssignCourier, isFalse);
    expect(mk('delivery', 'awaiting_confirmation').canCompleteManual, isTrue);
    expect(mk('delivery', 'picked_up').canTransferCourier, isFalse);
    expect(mk('cart', 'searching').canShopDelivery, isTrue);
    expect(mk('cart', 'assigned').canShopDelivery, isFalse);
    expect(mk('cart', 'assigned').canCancel, isTrue);
    expect(mk('cart', 'completed').canCancel, isFalse);
    expect(mk('delivery', 'assigned', farePending: true).canTransferCourier, isFalse);
    expect(mk('rx', 'forwarded').canCancel, isFalse);
  });

  testWidgets('اعتراض: أزرار الحسم والإكمال ظاهرة', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final feed = Feed(
      total: 1,
      needs: 1,
      counts: const <String, int>{'all': 1, 'delivery': 1, 'needs': 1},
      items: const <FeedItem>[
        FeedItem(kind: 'delivery', id: 9, status: 'disputed', customer: 'منى عبد الرحمن',
            party: 'مطعم البركة', originName: 'مطعم البركة', region: 'مركز المهندسين', needs: 'عليه اعتراض', at: kNow),
      ],
    );
    final api = FakeApi(feed);
    await pumpHub(tester, api);
    await tapText(tester, 'محتاج تدخل');
    await tapText(tester, '#9');
    expect(find.textContaining('حسم الاعتراض', findRichText: true), findsWidgets);
    // «إكمال يدوي» مش بيتعرض على المعترض عليه: بيحسم فلوس من غير ما يسجل قرار الاعتراض
    expect(find.textContaining('إكمال يدوي', findRichText: true), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/12-disputed.png'));
  });

  testWidgets('الموظف: قراءة بس من غير أزرار تدخل', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    tester.view.physicalSize = const Size(860, 1800);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true, fontFamily: 'NotoKufi', fontFamilyFallback: const <String>['Roboto']),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: OpsHubScreen(api: api, onSessionExpired: () {}, canAct: false)),
      ),
    ));
    await tester.pumpAndSettle();
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, '#1');
    expect(find.textContaining('تعيين مندوب', findRichText: true), findsNothing);
    expect(find.textContaining('دورك للقراءة بس', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/13-staff-readonly.png'));
  });

  testWidgets('كل عدّاد = عدد الصفوف اللي الفلتر بيعرضها من نفس الرد', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api, size: const Size(1200, 4000));
    for (final f in <List<String>>[
      <String>['الكل', 'all'],
      <String>['روشتات', 'rx'],
      <String>['طلبات دليفري', 'delivery'],
      <String>['طلبات سلة', 'cart'],
      <String>['طلبات مندوب', 'courier'],
      <String>['طلبات منتجات', 'product'],
      <String>['ردود جزئية', 'partial'],
      <String>['محتاج تدخل', 'needs'],
    ]) {
      final pill = find.textContaining('${f[0]} (');
      expect(pill, findsWidgets, reason: 'فلتر «${f[0]}» مش موجود');
      final label = tester.widget<Text>(pill.first).data!;
      final n = int.parse(RegExp(r'\((\d+)\)').firstMatch(label)!.group(1)!);
      await tapText(tester, '${f[0]} (');
      final shown = find.byType(Card).evaluate().length;
      expect(shown, n, reason: 'العدّاد «${f[1]}» بيقول $n والفلتر بيعرض $shown صف');
    }
  });

  testWidgets('عدّاد مش موجود في الرد بيتحسب من الصفوف (مش صفر)', (tester) async {
    final feed = Feed(
      total: 3,
      items: const <FeedItem>[
        FeedItem(kind: 'delivery', id: 1, status: 'searching', at: kNow),
        FeedItem(kind: 'delivery', id: 2, status: 'assigned', at: kNow - 60),
        FeedItem(kind: 'cart', id: 3, status: 'searching', at: kNow - 120),
      ],
    );
    await pumpHub(tester, FakeApi(feed));
    expect(find.textContaining('طلبات دليفري (2)'), findsOneWidget);
    expect(find.textContaining('طلبات سلة (1)'), findsOneWidget);
    expect(find.textContaining('طلبات منتجات (0)'), findsOneWidget);
    expect(find.textContaining('محتاج تدخل (0)'), findsOneWidget);
  });

  testWidgets('طلب منتجات مستني قبول الصيدلية: مفيش أزرار تدخل', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات منتجات');
    await tapText(tester, '#7');
    expect(find.textContaining('مستني قبول الصيدلية', findRichText: true), findsWidgets);
    expect(find.textContaining('تعيين مندوب', findRichText: true), findsNothing);
    expect(find.textContaining('إلغاء', findRichText: true), findsNothing);
    expect(find.textContaining('تليفون العميل', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/14-product-pre-accept.png'));
  });

  testWidgets('طلب مندوب من محل بلا أجرة داخل التطبيق', (tester) async {
    if (!fontsReady) {
      markTestSkipped('خط NotoKufiArabic مش موجود على الجهاز ده — الـgoldens بتتعمل محليًا');
      return;
    }
    // فيد بصفر واحد عشان نضمن إن «لسه ما اتحددتش» مش جاية من كارت تاني في الليستة
    final feed = Feed(
      total: 1,
      counts: const <String, int>{'all': 1, 'courier': 1},
      items: const <FeedItem>[
        FeedItem(kind: 'courier', id: 8, status: 'searching', customer: 'مطعم البركة',
            origin: 'shop_pickup', originLabel: 'طلب مندوب من محل', originName: 'مطعم البركة',
            party: 'مطعم البركة', region: 'مركز الدقي', at: kNow, minutes: 2,
            noFeeInApp: true, fee: 0, fareStatus: 'approved', phone: '01044440008'),
      ],
    );
    final api = FakeApi(feed);
    await pumpHub(tester, api);
    await tapText(tester, '#8');
    expect(find.textContaining('بلا أجرة داخل التطبيق', findRichText: true), findsWidgets);
    expect(find.textContaining('لسه ما اتحددتش', findRichText: true), findsNothing);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/15-shop-pickup-no-fee.png'));
  });

  testWidgets('حالة الصيدلية في البحث عربي مش إنجليزي خام', (tester) async {
    final api = FakeApi(buildFeed());
    await pumpHub(tester, api);
    await tapText(tester, 'ردود جزئية');
    expect(find.textContaining('الحجز: ردت', findRichText: true), findsWidgets);
    expect(find.textContaining('الحجز: received', findRichText: true), findsNothing);
  });
}
