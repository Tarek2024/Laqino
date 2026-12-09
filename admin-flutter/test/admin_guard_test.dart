import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/app.dart';
import 'package:admin/models.dart';
import 'package:admin/push/push.dart';
import 'package:admin/screens/home_screen.dart';
import 'package:admin/screens/login_screen.dart';
import 'package:admin/screens/prescriptions_screen.dart';
import 'package:admin/session_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// API مزيّف: بيرجّع أدوار وأخطاء محددة عشان نختبر بوابة الأدمن من غير شبكة.
class FakeApi implements AdminApi {
  FakeApi({
    this.meRole = 'admin',
    this.loginRole = 'admin',
    this.meError,
    this.ordersError,
  });

  String meRole;
  String loginRole;
  ApiException? meError;
  ApiException? ordersError;

  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 'stored-token';

  final List<String> registeredTokens = [];

  @override
  Future<String> login(String phone, String password) async {
    token = 'new-token';
    meRole = loginRole; // الحساب اللي دخل هو اللي /api/me هيرجّع دوره
    return 'new-token';
  }

  @override
  Future<Map<String, dynamic>> me() async {
    if (meError != null) throw meError!;
    return {'id': 1, 'name': 'أدمن لاقينو', 'phone': '201000000000', 'role': meRole};
  }

  @override
  Future<List<DeliveryOrder>> orders() async {
    if (ordersError != null) throw ordersError!;
    return const [];
  }

  List<RxItem> rxItems = const [];

  @override
  Future<List<RxItem>> prescriptions(String status) async => rxItems;

  List<CartOrder> cartItems = const [];

  @override
  Future<List<CartOrder>> cartOrders({String status = 'all'}) async => cartItems;

  final List<String> archived = [];

  @override
  Future<void> archivePrescription(int id, String reason) async => archived.add('archive:$id');

  @override
  Future<void> unarchivePrescription(int id) async => archived.add('unarchive:$id');

  @override
  Future<List<OrderCourier>> orderCouriers(int id) async => const <OrderCourier>[];

  @override
  Future<void> assignOrder(int id, int courierId, {required int expectedVersion, String? reason}) async =>
      archived.add('assign:$id:$courierId:$expectedVersion');

  @override
  Future<void> reassignOrder(int id) async => archived.add('reassign:$id');

  @override
  Future<void> cancelOrder(int id, String reason) async => archived.add('cancel:$id');

  @override
  Future<void> completeOrder(int id, String reason) async => archived.add('complete:$id');

  @override
  Future<void> resolveDispute(int id, String outcome, String reason) async => archived.add('dispute:$id:$outcome');

  @override
  Future<List<Courier>> cartCouriers({int? orderId}) async => const [];

  @override
  Future<void> cartCancel(int id, String reason) async {}

  @override
  Future<void> cartAssign(int id, int courierId, {double? fee}) async {}

  @override
  Future<void> cartComplete(int id, String reason) async {}

  @override
  Future<void> cartShopDelivery(int id, {String? reason}) async {}

  @override
  Future<List<Pharmacy>> pharmacies() async => const [
        Pharmacy(id: 3, userId: 33, name: 'صيدلية النور', region: 'الرياض', isOpen: true, inDistribution: true),
      ];

  final List<String> forwarded = [];
  final List<String> rejected = [];

  @override
  Future<RxTransfer> forwardPrescription(int rxId, int providerUserId) async {
    forwarded.add('$rxId:$providerUserId');
    return const RxTransfer();
  }

  @override
  Future<void> rejectPrescription(int rxId, String reason) async {
    rejected.add('$rxId:$reason');
  }

  @override
  Future<Feed> notifications({int limit = 30, int offset = 0}) async => const Feed();

  @override
  Future<void> markNotificationsRead() async {}

  @override
  Future<void> registerDevice(String fcmToken) async {
    registeredTokens.add(fcmToken);
  }

  @override
  Future<void> unregisterDevice(String fcmToken) async {}

  @override
  Future<void> logout() async {}

  /// PNG 1×1 حقيقي — الصور لازم تفك كوديك، مش أي بايتس.
  static final Uint8List _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  );

  @override
  Future<Uint8List> image(int fileId) async => _png;
}

Future<void> pumpApp(
  WidgetTester tester, {
  required SessionStore store,
  required FakeApi api,
}) async {
  await tester.pumpWidget(AdminApp(
    store: store,
    apiFactory: (_) => api,
    pushServiceFactory: () => _NoPush(),
  ));
  await tester.pumpAndSettle();
}

class _NoPush implements PushService {
  @override
  Future<String?> start(PushOpenHandler onOpen) async => null;

  @override
  Future<void> stop() async {}
}

void main() {
  const storedSession = Session(token: 'stored-token', role: 'admin', name: 'أدمن', phone: '201000000000');

  testWidgets('مفيش جلسة → شاشة دخول الأدمن', (tester) async {
    await pumpApp(tester, store: MemorySessionStore(), api: FakeApi());

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text('دخول'), findsOneWidget);
  });

  testWidgets('جلسة محفوظة بدور عميل → مرفوضة، الجلسة تمسح، ومفيش شاشة إدارة', (tester) async {
    final store = MemorySessionStore(storedSession);
    await pumpApp(tester, store: store, api: FakeApi(meRole: 'customer'));

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text('الحساب ده مش حساب إدارة.'), findsOneWidget);
    expect(store.session, isNull);
  });

  testWidgets('جلسة منتهية (401) → شاشة دخول الأدمن تاني، مش أي شاشة تانية', (tester) async {
    final store = MemorySessionStore(storedSession);
    await pumpApp(
      tester,
      store: store,
      api: FakeApi(meError: ApiException(401, 'انتهت الجلسة')),
    );

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text('انتهت الجلسة، سجّل الدخول من جديد.'), findsOneWidget);
    expect(store.session, isNull);
  });

  testWidgets('500 وقت فتح الجلسة → الجلسة تفضل وشاشة إعادة محاولة (مش طرد)', (tester) async {
    final store = MemorySessionStore(storedSession);
    final api = FakeApi(meError: ApiException(500, 'السيرفر بيرجع خطأ (500)، جرّب بعد شوية'));
    await pumpApp(tester, store: store, api: api);

    expect(find.byType(LoginScreen), findsNothing);
    expect(find.text('مقدرناش نتأكد من الجلسة'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(store.session, isNotNull, reason: 'فشل غير 401 ما يمسحش الجلسة');

    api.meError = null;
    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('مفيش نت وقت فتح الجلسة → نفس الحكاية: الجلسة تفضل', (tester) async {
    final store = MemorySessionStore(storedSession);
    await pumpApp(tester, store: store, api: FakeApi(meError: ApiException(0, 'مفيش اتصال بالسيرفر، اتأكد من النت وحاول تاني')));

    expect(find.byType(LoginScreen), findsNothing);
    expect(find.text('مقدرناش نتأكد من الجلسة'), findsOneWidget);
    expect(store.session, isNotNull);
  });

  testWidgets('أدمن → شاشة الإدارة بشاشاتها التلاتة', (tester) async {
    final store = MemorySessionStore(storedSession);
    await pumpApp(tester, store: store, api: FakeApi());

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(LoginScreen), findsNothing);
    expect(find.text('الطلبات'), findsOneWidget);
    expect(find.text('الروشتات'), findsOneWidget);
    expect(find.text('التنبيهات'), findsOneWidget);
  });

  testWidgets('دخول من الفورم بحساب عميل → رسالة رفض ويفضل على شاشة الدخول', (tester) async {
    final store = MemorySessionStore();
    await pumpApp(tester, store: store, api: FakeApi(loginRole: 'customer'));

    await tester.enterText(find.byType(TextFormField).first, '201000000000');
    await tester.enterText(find.byType(TextFormField).last, 'secret123');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(find.text('الحساب ده مش حساب إدارة. التطبيق ده للأدمن فقط.'), findsOneWidget);
    expect(store.session, isNull);
  });

  testWidgets('دخول أدمن من الفورم → شاشة الإدارة والجلسة بتتحفظ', (tester) async {
    final store = MemorySessionStore();
    await pumpApp(tester, store: store, api: FakeApi());

    await tester.enterText(find.byType(TextFormField).first, '201000000000');
    await tester.enterText(find.byType(TextFormField).last, 'secret123');
    await tester.tap(find.text('دخول'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(store.session?.token, 'new-token');
    expect(store.session?.role, 'admin');
  });

  testWidgets('401 وأنا جوه التطبيق (طلبات) → رجوع لشاشة دخول الأدمن', (tester) async {
    final store = MemorySessionStore(storedSession);
    await pumpApp(
      tester,
      store: store,
      api: FakeApi(ordersError: ApiException(401, 'انتهت الجلسة')),
    );

    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
    expect(store.session, isNull);
  });

  testWidgets('الروشتة فيها أكشن توجيه وإغلاق في الوضعين (يدوي وتلقائي)', (tester) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final api = FakeApi()
      ..rxItems = const [
        RxItem(id: 10, status: 'pending', customer: 'أحمد', createdAt: 1790000000, images: [1]),
        RxItem(id: 11, status: 'forwarded', customer: 'منى', createdAt: 1790000000, images: [2]),
        RxItem(id: 12, status: 'closed', customer: 'سارة', createdAt: 1790000000, images: [3]),
      ];
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {})),
    ));
    await tester.pumpAndSettle();

    // روشتة معلّقة (الوضع اليدوي) وروشتة موزّعة (الوضع التلقائي): الأكشن ظاهر في الاتنين.
    expect(find.text('توجيه لصيدلية'), findsNWidgets(3));
    expect(find.text('إغلاق'), findsNWidgets(3));

    final forwardButtons = tester
        .widgetList<FilledButton>(find.byWidgetPredicate((w) => w is FilledButton))
        .toList();
    expect(forwardButtons.length, 3);
    // المغلقة وحدها مقفولة، والاتنين التانيين شغالين.
    expect(forwardButtons.where((b) => b.onPressed == null).length, 1);
    expect(forwardButtons.where((b) => b.onPressed != null).length, 2);
  });

  testWidgets('التوجيه بيبعت provider_id الصحيح', (tester) async {
    final api = FakeApi()
      ..rxItems = const [RxItem(id: 21, status: 'forwarded', customer: 'أحمد', createdAt: 1790000000)];
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {})),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('توجيه لصيدلية'));
    await tester.pumpAndSettle();
    expect(find.text('اختار صيدلية للتوجيه'), findsOneWidget);
    await tester.tap(find.text('صيدلية النور'));
    await tester.pumpAndSettle();

    expect(api.forwarded, ['21:33']);
  });

  test('مسارات التطبيق كلها إدارة — مفيش مسار لواجهة المستخدم', () {
    expect(AdminApp.routes.keys, ['/']);
    expect(AdminApp.routes.values.every((v) => v == 'AuthGate'), isTrue);
  });
}
