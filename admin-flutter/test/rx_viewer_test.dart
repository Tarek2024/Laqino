import 'dart:convert';
import 'dart:typed_data';

import 'package:admin/api.dart';
import 'package:admin/models.dart';
import 'package:admin/screens/rx_image_screen.dart';
import 'package:admin/widgets/auth_image.dart';
import 'package:admin/widgets/zoomable_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// PNG 1×1 حقيقي (الصور لازم تفك كوديك).
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _Api implements AdminApi {
  @override
  String get baseUrl => 'https://example.test';

  @override
  String? token = 't';

  @override
  Future<Uint8List> image(int fileId) async => _png;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  // الكاش static: لازم يتفضّى بين الاختبارات عشان الـFuture ما يفضلش معلّق
  setUp(AdminImageCache.clear);

  testWidgets('الروشتة بتفتح بملء الشاشة مع تكبير ودبل تابات وتنقّل بين الصور', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: RxImageScreen(api: _Api(), images: const [11, 12, 13], title: 'روشتة #5'),
    ));
    await tester.pumpAndSettle();

    // ملء الشاشة + تنقّل بين الصفحات
    expect(find.byType(PageView), findsOneWidget);
    expect(find.text('روشتة #5 — 1/3'), findsOneWidget);
    expect(find.byType(ZoomableImage), findsWidgets);

    // pinch/تكبير متاح
    final viewer = tester.widget<InteractiveViewer>(find.byType(InteractiveViewer).first);
    expect(viewer.maxScale, greaterThanOrEqualTo(3));
    expect(viewer.scaleEnabled, isTrue);

    // دبل تابات بيزوّم فعلاً، ودبل تابات تاني بيرجّع
    final controller = TransformationController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ZoomableImage(bytes: _png, controller: controller)),
    ));
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), 1.0);
    await tester.tap(find.byType(ZoomableImage));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byType(ZoomableImage));
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.5));
    await tester.tap(find.byType(ZoomableImage));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.tap(find.byType(ZoomableImage));
    await tester.pumpAndSettle();
    expect(controller.value.getMaxScaleOnAxis(), 1.0);
  });

  testWidgets('التنقّل بين صور الروشتة بالأسهم', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: RxImageScreen(api: _Api(), images: const [11, 12], title: 'روشتة #5'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('روشتة #5 — 1/2'), findsOneWidget);
    expect(find.byTooltip('التالي'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('روشتة #5 — 2/2'), findsOneWidget);
    // سهم «التالي» بيتقفل على آخر صورة
    final next = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left));
    expect(next.onPressed, isNull);
    final prev = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right));
    expect(prev.onPressed, isNotNull);
  });

  test('نموذج الروشتة بيقرأ الصور', () {
    final item = RxItem.fromJson({'id': 5, 'status': 'pending', 'images': [1, 2]});
    expect(item.images, [1, 2]);
  });
}
