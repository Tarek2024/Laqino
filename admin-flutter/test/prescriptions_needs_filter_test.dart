import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/notifications_screen.dart';
import 'package:admin/screens/prescriptions_screen.dart';
import 'package:admin/widgets/auth_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// PNG 1×1 حقيقي (الصور لازم تفك كوديك).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final int _now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

RxItem _rx(int id, String status, int minutesAgo) => RxItem(
      id: id,
      status: status,
      customer: 'عميل $id',
      createdAt: _now - minutesAgo * 60,
      images: const [1],
    );

class _Api implements AdminApi {
  _Api({this.byStatus = const {}, this.feed});

  final Map<String, List<RxItem>> byStatus;
  final Feed? feed;
  final List<String> calls = <String>[];

  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 't';

  @override
  Future<List<RxItem>> prescriptions(String status) async {
    calls.add(status);
    return byStatus[status] ?? const <RxItem>[];
  }

  @override
  Future<Feed> notifications({int limit = 30}) async => feed ?? const Feed();

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  // الكاش static: لازم يتفضّى بين الاختبارات.
  setUp(AdminImageCache.clear);

  test('قاعدة «محتاج تدخل»: مفتوحة وعدّت 20 دقيقة بس', () {
    final now = DateTime(2026, 12, 7, 12, 0);
    RxItem at(int minutesAgo, String status) => RxItem(
          id: 1,
          status: status,
          createdAt: now.subtract(Duration(minutes: minutesAgo)).millisecondsSinceEpoch ~/ 1000,
        );
    expect(PrescriptionsScreenState.needsAction(at(5, 'pending'), now: now), isFalse); // لسه جديدة
    expect(PrescriptionsScreenState.needsAction(at(21, 'pending'), now: now), isTrue);
    expect(PrescriptionsScreenState.needsAction(at(120, 'forwarded'), now: now), isTrue);
    expect(PrescriptionsScreenState.needsAction(at(600, 'closed'), now: now), isFalse); // مقفولة مش محتاجة حد
  });

  testWidgets('شيب «محتاج تدخل» بيفلتر فعلًا والرقم مطابق لعدد النتائج', (tester) async {
    final api = _Api(byStatus: {
      'pending': [_rx(1, 'pending', 5), _rx(2, 'pending', 45)],
      'forwarded': [_rx(3, 'forwarded', 90)],
      'closed': [_rx(4, 'closed', 500)],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {})),
    ));
    await tester.pumpAndSettle();

    // البداية: بانتظار التوزيع، والعدّاد 2 (رقم 2 و3 بس)
    expect(find.text('روشتة #1'), findsOneWidget);
    expect(find.text('روشتة #2'), findsOneWidget);
    expect(find.text('محتاج تدخل (2)'), findsOneWidget);

    await tester.tap(find.text('محتاج تدخل (2)'));
    await tester.pumpAndSettle();

    // بعد الفلترة: المحتاج تدخل بس، والعدد = الرقم اللي على الشيب
    expect(find.textContaining('روشتة #'), findsNWidgets(2));
    expect(find.text('روشتة #2'), findsOneWidget);
    expect(find.text('روشتة #3'), findsOneWidget);
    expect(find.text('روشتة #1'), findsNothing); // لسه جديدة
    expect(find.text('روشتة #4'), findsNothing); // مقفولة

    // والرجوع لـ«مغلقة» بيحمّل القسم ده لوحده
    await tester.ensureVisible(find.text('مغلقة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مغلقة'));
    await tester.pumpAndSettle();
    expect(find.text('روشتة #4'), findsOneWidget);
    expect(api.calls, contains('closed'));
  });

  testWidgets('مفيش روشتات محتاجة تدخل', (tester) async {
    final api = _Api(byStatus: {
      'pending': [_rx(1, 'pending', 3)],
      'forwarded': const <RxItem>[],
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {})),
    ));
    await tester.pumpAndSettle();
    expect(find.text('محتاج تدخل (0)'), findsOneWidget);
    await tester.tap(find.text('محتاج تدخل (0)'));
    await tester.pumpAndSettle();
    expect(find.text('مفيش روشتات محتاجة تدخل دلوقتي'), findsOneWidget);
  });

  testWidgets('شارة «محتاج تدخل» في التنبيهات بتفتح فلتر الروشتات', (tester) async {
    var opened = 0;
    final api = _Api(feed: const Feed(unread: 3, needs: 12));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NotificationsScreen(
          api: api,
          onSessionExpired: () {},
          onShowNeeds: () => opened++,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('12 محتاج تدخل'), findsOneWidget);
    await tester.tap(find.text('12 محتاج تدخل'));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
