// Every screen that used to inject demo rows must show an honest empty state
// with no server: no spinner over invented data, no fake names, prices or
// counters. These are the regression guards for that promise.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/chat_list.dart';
import 'package:concept_a/screens/chat_thread.dart';
import 'package:concept_a/screens/courier_dashboard.dart';
import 'package:concept_a/screens/delivery_live.dart';
import 'package:concept_a/screens/notifications.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';
import 'package:concept_a/screens/shop_dashboard.dart';

Future<void> open(WidgetTester t, Widget w) async {
  await t.pumpWidget(MaterialApp(
      home: Directionality(textDirection: TextDirection.rtl, child: w)));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

/// No invented content anywhere on the screen.
void expectNoDemoContent() {
  expect(find.textContaining('بيتزا كينج'), findsNothing);
  expect(find.textContaining('483920'), findsNothing);
  expect(find.textContaining('أحمد'), findsNothing);
}

void main() {
  setUp(() {
    live.active = false; // no server at all: the path that used to show demo rows
  });

  testWidgets('courier dashboard: empty available list at once, no fake load', (t) async {
    await open(t, const CourierDashboardScreen());
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('مفيش طلبات متاحة'), findsWidgets);
    expectNoDemoContent();
  });

  testWidgets('delivery tracking: asks for a connection, no map point or fake address', (t) async {
    await open(t, const DeliveryLiveTrackingPage(orderId: 1));
    expect(find.textContaining('تأكد من الاتصال'), findsOneWidget);
    expectNoDemoContent();
  });

  testWidgets('chat list: empty state', (t) async {
    await open(t, const ChatListScreen());
    expect(find.textContaining('مفيش محادثات لسه'), findsOneWidget);
    expectNoDemoContent();
  });

  testWidgets('chat thread: empty messages, no fake thread content', (t) async {
    await open(
        t,
        ChatThreadScreen(
            thread: ChatThread(id: 'x', listingTitle: 'إعلان', listingPrice: 100, sellerName: 'بائع')));
    expect(find.textContaining('لسه مفيش رسائل'), findsOneWidget);
    expectNoDemoContent();
  });

  testWidgets('pharmacy dashboard: empty stock state', (t) async {
    await open(t, const PharmacyDashboardScreen());
    expect(find.textContaining('مفيش أصناف في المخزون'), findsWidgets);
    expectNoDemoContent();
  });

  testWidgets('shop dashboard: no shop linked state', (t) async {
    await open(t, const ShopDashboardScreen());
    expect(find.textContaining('مفيش محل مرتبط بحسابك'), findsWidgets);
    expectNoDemoContent();
  });

  testWidgets('notifications: empty state', (t) async {
    await open(t, const NotificationsScreen());
    expect(find.textContaining('مفيش إشعارات لسه'), findsOneWidget);
    expectNoDemoContent();
  });
}
