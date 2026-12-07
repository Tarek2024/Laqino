import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/orders_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final int _now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

CartOrder _cart(
  int id,
  String status, {
  bool assign = false,
  bool cancel = true,
  bool complete = true,
  bool shop = false,
  String customer = 'أحمد السيد',
}) =>
    CartOrder(
      id: id,
      status: status,
      customerName: customer,
      courierName: status == 'assigned' ? 'محمود المندوب' : null,
      region: 'الجيزة',
      dropoff: 'شارع البحر',
      fee: 25,
      commission: 5,
      createdAt: _now - 600,
      open: const {'searching', 'assigned'}.contains(status),
      canAssign: assign,
      canCancel: cancel,
      canComplete: complete,
      canShopDelivery: shop,
      stops: const ['صيدلية النور', 'مكتبة الأمل'],
    );

class _Api implements AdminApi {
  _Api({required this.cart, this.couriers = const []});

  final List<CartOrder> cart;
  final List<Courier> couriers;

  final List<String> calls = <String>[];
  String? lastReason;
  int? lastCourierId;
  double? lastFee;

  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 't';

  @override
  Future<List<DeliveryOrder>> orders() async => const <DeliveryOrder>[];

  @override
  Future<List<CartOrder>> cartOrders({String status = 'all'}) async {
    calls.add('cartOrders:$status');
    return cart;
  }

  @override
  Future<List<Courier>> cartCouriers({int? orderId}) async => couriers;

  @override
  Future<void> cartCancel(int id, String reason) async {
    calls.add('cancel:$id');
    lastReason = reason;
  }

  @override
  Future<void> cartAssign(int id, int courierId, {double? fee}) async {
    calls.add('assign:$id');
    lastCourierId = courierId;
    lastFee = fee;
  }

  @override
  Future<void> cartComplete(int id, String reason) async {
    calls.add('complete:$id');
    lastReason = reason;
  }

  @override
  Future<void> cartShopDelivery(int id, {String? reason}) async {
    calls.add('shop:$id');
    lastReason = reason;
  }

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: OrdersScreen(api: api, onSessionExpired: () {}))));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('تاب الطلبات بيعرض طلبات السلة من /api/admin/cart-orders', (tester) async {
    final api = _Api(cart: [
      _cart(7, 'searching', assign: true, shop: true),
      _cart(8, 'assigned'),
      _cart(9, 'completed', cancel: false, complete: false, customer: 'منى عبد الرحمن'),
    ]);
    await _pump(tester, api);

    expect(api.calls, contains('cartOrders:all'));
    // الافتراضي: المفتوحة بس (7 و8)
    expect(find.text('سلة #7'), findsOneWidget);
    expect(find.text('سلة #8'), findsOneWidget);
    expect(find.text('سلة #9'), findsNothing);

    await tester.tap(find.text('الكل').first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('سلة #9'), findsOneWidget);
  });

  testWidgets('إلغاء طلب سلة بياخد السبب ويبعته للسيرفر', (tester) async {
    final api = _Api(cart: [_cart(7, 'searching', assign: true)]);
    await _pump(tester, api);

    await tester.ensureVisible(find.text('إلغاء'));
    await tester.tap(find.text('إلغاء'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'العميل طلب الإلغاء');
    await tester.tap(find.text('إلغاء الطلب'));
    await tester.pumpAndSettle();

    expect(api.calls, contains('cancel:7'));
    expect(api.lastReason, 'العميل طلب الإلغاء');
  });

  testWidgets('تعيين مندوب: اختيار مندوب بدون أجرة بيبعت courier_id', (tester) async {
    final api = _Api(
      cart: [_cart(7, 'searching', assign: true)],
      couriers: const [Courier(id: 55, name: 'محمود المندوب', region: 'الجيزة', coversOrder: true)],
    );
    await _pump(tester, api);

    await tester.ensureVisible(find.text('تعيين مندوب'));
    await tester.tap(find.text('تعيين مندوب'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('محمود المندوب'));
    await tester.pumpAndSettle();

    // خانة الأجرة اختيارية: نسيبها فاضية
    await tester.tap(find.text('تعيين'));
    await tester.pumpAndSettle();

    expect(api.calls, contains('assign:7'));
    expect(api.lastCourierId, 55);
    expect(api.lastFee, isNull);
  });

  testWidgets('إكمال يدوي بيبعت السبب', (tester) async {
    final api = _Api(cart: [_cart(7, 'assigned', complete: true)]);
    await _pump(tester, api);

    await tester.ensureVisible(find.text('إكمال يدوي'));
    await tester.tap(find.text('إكمال يدوي'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'سلمه بنفسه للمكتب');
    await tester.tap(find.text('إكمال'));
    await tester.pumpAndSettle();

    expect(api.calls, contains('complete:7'));
    expect(api.lastReason, 'سلمه بنفسه للمكتب');
  });
}
