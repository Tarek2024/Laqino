import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/orders_screen.dart';
import 'package:admin/widgets/auth_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final int _now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

DeliveryOrder _order(int id, String status, {String? courier, int courierId = 0, int version = 0, int minutesAgo = 3}) => DeliveryOrder(
      id: id,
      status: status,
      fee: 20,
      commission: 5,
      pickup: 'من المحل',
      dropoff: 'إلى العميل',
      customer: 'أحمد السيد',
      courier: courier,
      courierId: courierId,
      createdAt: _now - minutesAgo * 60,
      searchStartedAt: _now - minutesAgo * 60,
      version: version,
    );

class _Api implements AdminApi {
  _Api({required this.deliveryOrders, this.couriers = const <OrderCourier>[]});

  List<DeliveryOrder> deliveryOrders;
  final List<OrderCourier> couriers;
  final List<String> calls = <String>[];
  String? lastReason;
  int? lastVersion;

  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 't';

  @override
  Future<List<DeliveryOrder>> orders() async => deliveryOrders;

  @override
  Future<List<CartOrder>> cartOrders({String status = 'all'}) async => const <CartOrder>[];

  @override
  Future<List<OrderCourier>> orderCouriers(int id) async {
    calls.add('couriers:$id');
    return couriers;
  }

  @override
  Future<void> assignOrder(int id, int courierId, {required int expectedVersion, String? reason}) async {
    calls.add('assign:$id:$courierId');
    lastVersion = expectedVersion;
    lastReason = reason;
  }

  @override
  Future<void> reassignOrder(int id) async => calls.add('reassign:$id');

  @override
  Future<void> cancelOrder(int id, String reason) async {
    calls.add('cancel:$id');
    lastReason = reason;
  }

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1200, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: OrdersScreen(api: api, onSessionExpired: () {}))));
  await tester.pumpAndSettle();
  await tester.tap(find.text('طلبات التوصيل'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(AdminImageCache.clear);

  testWidgets('طلب في البحث: زر تعيين مندوب ومفيش تغيير مندوب', (tester) async {
    await _pump(tester, _Api(deliveryOrders: [_order(10, 'searching')]));
    expect(find.text('تعيين مندوب'), findsOneWidget);
    expect(find.text('تغيير المندوب'), findsNothing);
    expect(find.textContaining('بيدور'), findsOneWidget);
  });

  testWidgets('طلب متعيّن: تغيير المندوب وإعادة إسناد، ومفيش تعيين', (tester) async {
    await _pump(tester, _Api(deliveryOrders: [_order(11, 'assigned', courier: 'مندوب أ', courierId: 3)]));
    expect(find.text('تغيير المندوب'), findsOneWidget);
    expect(find.text('إعادة إسناد'), findsOneWidget);
    expect(find.text('تعيين مندوب'), findsNothing);
  });

  testWidgets('الشيت بيعرض الممنوع رمادي مع السبب ومش بينده السيرفر', (tester) async {
    final api = _Api(
      deliveryOrders: [_order(12, 'searching')],
      couriers: const [
        OrderCourier(id: 3, name: 'مندوب متاح', region: 'المركز', availableBalance: 100),
        OrderCourier(id: 4, name: 'مندوب بعيد', region: 'محافظة تانية', blocked: 'region'),
      ],
    );
    await _pump(tester, api);
    await tester.tap(find.text('تعيين مندوب'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('couriers:12'));
    expect(find.text('مندوب بعيد'), findsOneWidget);
    expect(find.textContaining('مش بيغطي منطقة الطلب'), findsOneWidget);
    // الضغط على الممنوع ما بيعملش أي تعيين
    await tester.tap(find.text('مندوب بعيد'));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('assign:')), isEmpty);
  });

  testWidgets('التحويل بيطلب سبب وبيبعت النسخة الصحيحة', (tester) async {
    final api = _Api(
      deliveryOrders: [_order(13, 'assigned', courier: 'مندوب أ', courierId: 3, version: 4)],
      couriers: const [OrderCourier(id: 5, name: 'مندوب ب', region: 'المركز', availableBalance: 80)],
    );
    await _pump(tester, api);
    await tester.tap(find.text('تغيير المندوب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مندوب ب'));
    await tester.pumpAndSettle();
    expect(find.textContaining('سبب التغيير'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'المندوب اعتذر');
    await tester.tap(find.widgetWithText(FilledButton, 'تحويل الطلب'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('assign:13:5'));
    expect(api.lastVersion, 4);
    expect(api.lastReason, 'المندوب اعتذر');
  });

  testWidgets('تحويل من غير سبب: مفيش أي نداء للسيرفر', (tester) async {
    final api = _Api(
      deliveryOrders: [_order(14, 'assigned', courier: 'مندوب أ', courierId: 3, version: 1)],
      couriers: const [OrderCourier(id: 5, name: 'مندوب ب', region: 'المركز')],
    );
    await _pump(tester, api);
    await tester.tap(find.text('تغيير المندوب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مندوب ب'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'تحويل الطلب'));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('assign:')), isEmpty);
  });

  testWidgets('التعيين من غير سبب ومفيش أي حوار أجرة', (tester) async {
    final api = _Api(
      deliveryOrders: [_order(15, 'searching', version: 2)],
      couriers: const [OrderCourier(id: 6, name: 'مندوب ج', region: 'المركز', availableBalance: 50)],
    );
    await _pump(tester, api);
    await tester.tap(find.text('تعيين مندوب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مندوب ج'));
    await tester.pumpAndSettle();
    expect(find.textContaining('أجرة'), findsNothing);
    expect(api.calls, contains('assign:15:6'));
    expect(api.lastVersion, 2);
    expect(api.lastReason, isNull);
  });

  testWidgets('إعادة الإسناد والإلغاء بيندهوا المسارات الصح', (tester) async {
    final api = _Api(deliveryOrders: [_order(16, 'assigned', courier: 'مندوب أ', courierId: 3, version: 1)]);
    await _pump(tester, api);
    await tester.tap(find.text('إعادة إسناد'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إعادة الإسناد'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('reassign:16'));

    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'العميل طلب الإلغاء');
    await tester.tap(find.widgetWithText(FilledButton, 'إلغاء الطلب'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('cancel:16'));
    expect(api.lastReason, 'العميل طلب الإلغاء');
  });
}
