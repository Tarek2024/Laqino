import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/prescriptions_screen.dart';
import 'package:admin/widgets/auth_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

final int _now = DateTime.now().millisecondsSinceEpoch ~/ 1000;

RxItem _rx(int id, String status, {bool archived = false, int minutesAgo = 60}) => RxItem(
      id: id,
      status: status,
      customer: 'أحمد السيد',
      createdAt: _now - minutesAgo * 60,
      images: const [1],
      archived: archived,
    );

class _Api implements AdminApi {
  _Api({this.byStatus = const {}});

  final Map<String, List<RxItem>> byStatus;
  final List<String> calls = <String>[];
  String? lastReason;

  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 't';

  @override
  Future<List<RxItem>> prescriptions(String status) async {
    calls.add('list:$status');
    return byStatus[status] ?? const <RxItem>[];
  }

  @override
  Future<void> archivePrescription(int id, String reason) async {
    calls.add('archive:$id');
    lastReason = reason;
  }

  @override
  Future<void> unarchivePrescription(int id) async {
    calls.add('unarchive:$id');
  }

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: PrescriptionsScreen(api: api, onSessionExpired: () {}))));
  await tester.pumpAndSettle();
}

void main() {
  setUp(AdminImageCache.clear);

  testWidgets('زر أرشفة بيوري التحذير ويطلب سبب إلزامي ويبعت الـendpoint', (tester) async {
    final api = _Api(byStatus: {
      'pending': [_rx(21, 'pending')],
      'forwarded': const <RxItem>[],
    });
    await _pump(tester, api);

    await tester.ensureVisible(find.text('أرشفة'));
    await tester.tap(find.text('أرشفة'));
    await tester.pumpAndSettle();

    // نص التأكيد المطلوب حرفيًا
    expect(find.text('الأرشفة تخفي الروشتة من كل القوايم، مش بتمسح صورها، وينفع ترجعها.'), findsOneWidget);

    // بدون سبب: مفيش نداء للسيرفر
    await tester.tap(find.widgetWithText(FilledButton, 'أرشفة'));
    await tester.pumpAndSettle();
    expect(api.calls.where((c) => c.startsWith('archive:')), isEmpty);

    // بسبب: بيتبعت بالحرف
    await tester.ensureVisible(find.text('أرشفة'));
    await tester.tap(find.text('أرشفة'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'داتا تجربة قديمة');
    await tester.tap(find.widgetWithText(FilledButton, 'أرشفة'));
    await tester.pumpAndSettle();

    expect(api.calls, contains('archive:21'));
    expect(api.lastReason, 'داتا تجربة قديمة');
  });

  testWidgets('تاب مؤرشفة بيعرض المؤرشفات وبيسترجعها', (tester) async {
    final api = _Api(byStatus: {
      'pending': const <RxItem>[],
      'forwarded': const <RxItem>[],
      'archived': [_rx(22, 'pending', archived: true)],
    });
    await _pump(tester, api);

    await tester.ensureVisible(find.text('مؤرشفة'));
    await tester.tap(find.text('مؤرشفة'));
    await tester.pumpAndSettle();

    expect(api.calls, contains('list:archived'));
    expect(find.text('روشتة #22'), findsOneWidget);
    // المؤرشفة مفيهاش توجيه/إغلاق، فيها استرجاع بس
    expect(find.text('توجيه لصيدلية'), findsNothing);
    expect(find.text('استرجاع'), findsOneWidget);

    await tester.tap(find.text('استرجاع'));
    await tester.pumpAndSettle();
    expect(api.calls, contains('unarchive:22'));
  });
}
