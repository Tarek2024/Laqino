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

/// فيد مركز العمليات — المصدر الوحيد لقاعدة «محتاج تدخل» في التطبيق كله.
Feed _feed({List<int> needs = const <int>[], List<int> quiet = const <int>[]}) => Feed(
      needs: needs.length,
      total: needs.length + quiet.length,
      items: <FeedItem>[
        for (final id in needs)
          FeedItem(kind: 'rx', id: id, status: 'forwarded', needs: 'من غير رد صيدلية من 45 دقيقة'),
        for (final id in quiet) FeedItem(kind: 'rx', id: id, status: 'forwarded'),
      ],
    );

class _Api implements AdminApi {
  _Api({this.byStatus = const {}, this.feed, this.feedFails = false});

  final Map<String, List<RxItem>> byStatus;
  final Feed? feed;
  final bool feedFails;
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
  Future<Feed> notifications({int limit = 30, int offset = 0}) async {
    if (feedFails) throw ApiException(500, 'السيرفر وقع');
    return feed ?? const Feed();
  }

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Future<void> _pump(WidgetTester tester, AdminApi api) async {
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {})),
  ));
  await tester.pumpAndSettle();
}

void main() {
  // الكاش static: لازم يتفضّى بين الاختبارات.
  setUp(AdminImageCache.clear);

  testWidgets('قاعدة «محتاج تدخل» واحدة: حكم السيرفر مش عمر الروشتة', (tester) async {
    // ١) مفتوحة من 45 دقيقة والسيرفر مش علّمها (صيدلية ردت مثلًا) → مش محتاجة تدخل
    // ٢) مفتوحة من 3 دقايق والسيرفر علّمها (رد بانتظار اعتماد الإدارة) → محتاجة تدخل
    final api = _Api(
      byStatus: {
        'pending': [_rx(1, 'pending', 45)],
        'forwarded': [_rx(2, 'forwarded', 3)],
      },
      feed: _feed(needs: [2], quiet: [1]),
    );
    await _pump(tester, api);
    expect(find.text('محتاج تدخل (1)'), findsOneWidget);

    await tester.tap(find.text('محتاج تدخل (1)'));
    await tester.pumpAndSettle();
    expect(find.text('روشتة #2'), findsOneWidget);
    expect(find.text('روشتة #1'), findsNothing, reason: 'الروشتة القديمة اللي السيرفر ما علّماهاش مش محتاجة');
  });

  testWidgets('رقم الشيب = عدد الصفوف اللي الفلتر بيعرضها', (tester) async {
    final api = _Api(
      byStatus: {
        'pending': [_rx(1, 'pending', 5), _rx(2, 'pending', 45)],
        'forwarded': [_rx(3, 'forwarded', 90)],
        'closed': [_rx(4, 'closed', 500)],
      },
      feed: _feed(needs: [2, 3], quiet: [1]),
    );
    await _pump(tester, api);
    expect(find.text('محتاج تدخل (2)'), findsOneWidget);

    await tester.tap(find.text('محتاج تدخل (2)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('روشتة #'), findsNWidgets(2));
    expect(find.text('روشتة #2'), findsOneWidget);
    expect(find.text('روشتة #3'), findsOneWidget);
    expect(find.text('روشتة #1'), findsNothing);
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
    final api = _Api(
      byStatus: {
        'pending': [_rx(1, 'pending', 3)],
        'forwarded': const <RxItem>[],
      },
      feed: _feed(),
    );
    await _pump(tester, api);
    expect(find.text('محتاج تدخل (0)'), findsOneWidget);
    await tester.tap(find.text('محتاج تدخل (0)'));
    await tester.pumpAndSettle();
    expect(find.text('مفيش روشتات محتاجة تدخل دلوقتي'), findsOneWidget);
  });

  testWidgets('لو الفيد وقع: مفيش رقم وهمي — رسالة وإعادة محاولة', (tester) async {
    final api = _Api(byStatus: {'pending': [_rx(1, 'pending', 60)]}, feedFails: true);
    await _pump(tester, api);
    expect(find.text('محتاج تدخل (؟)'), findsOneWidget);
    await tester.tap(find.text('محتاج تدخل (؟)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('السيرفر وقع'), findsWidgets);
    expect(find.textContaining('حاول تاني'), findsWidgets);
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
