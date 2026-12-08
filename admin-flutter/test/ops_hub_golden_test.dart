import 'dart:io';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/ops_hub_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// مركز العمليات في تطبيق الإدارة — تيست تفاعلي حقيقي: بنضغط على الفلاتر وبنتوسّع
/// في الصفوف وبندوس على «تبديل المندوب»، وبناخد golden لكل حالة من الخمسة.
/// البيانات وهمية بالكامل (FakeApi) — مفيش أي اتصال بأي سيرفر.

class FakeApi extends AdminApi {
  FakeApi(this.feed, {this.couriers = const <OrderCourier>[]});
  final Feed feed;
  final List<OrderCourier> couriers;
  final List<String> calls = <String>[];

  @override
  String get baseUrl => 'http://127.0.0.1:1';
  @override
  String? get token => 'test';

  @override
  Future<Feed> notifications({int limit = 30}) async => feed;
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
      needs: 3,
      counts: const <String, int>{'all': 5, 'rx': 1, 'delivery': 4, 'courier': 1, 'partial': 1, 'needs': 3},
      items: <FeedItem>[
        // ١) طلب دليفري لسه بيدوّر على مندوب
        const FeedItem(
          kind: 'delivery', id: 1, status: 'searching', customer: 'منى عبد الرحمن',
          party: 'مطعم النور — الدقي', originName: 'مطعم النور', region: 'مركز الدقي',
          needs: 'من غير مندوب من 32 دقيقة', minutes: 32, at: kNow, amount: 25,
          pickup: 'مطعم النور — الدقي', dropoff: '٧ شارع الجيزة — الدور ٣',
          details: '٢ وجبة مشاوي + كشرى',
        ),
        // ٢) طلب عليه مندوب → التبديل متاح
        const FeedItem(
          kind: 'delivery', id: 2, status: 'assigned', customer: 'منى عبد الرحمن',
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
      ],
    );

Future<void> pumpHub(WidgetTester tester, FakeApi api) async {
  tester.view.physicalSize = const Size(860, 1800);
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
    final icons = File('/tmp/f335/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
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
      final path = '/tmp/f335/flutter/bin/cache/artifacts/material_fonts/$f';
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
    ]);
    await pumpHub(tester, api);
    await tapText(tester, 'طلبات دليفري');
    await tapText(tester, 'مندوب قبل الطلب');
    await tapText(tester, '#2');
    expect(find.textContaining('تبديل المندوب', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/02-delivery-assigned.png'));
    await tapText(tester, 'تبديل المندوب');
    expect(find.textContaining('اختار المندوب الجديد', findRichText: true), findsWidgets);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/03-transfer-picker.png'));
    // اختيار مندوب متاح → شاشة السبب (التبديل محتاج سبب)
    await tester.tap(find.text('مندوب أحمد').last);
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
    await tapText(tester, 'بندور على مندوب');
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
}
