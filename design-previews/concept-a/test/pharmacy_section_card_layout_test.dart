// كارت القسم لازم يبقى سليم على أصغر شاشة ومع تكبير خط النظام (ملاحظة مراجعة 8 ديسمبر).
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({required double width, required double scale, String? img}) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: Center(
            child: Wrap(spacing: 10, runSpacing: 10, children: [
              for (var i = 0; i < 6; i++)
                PharmacySectionCard(
                  cardKey: Key('c$i'),
                  label: i.isEven ? 'مستلزمات طبية' : 'الأم والطفل',
                  icon: Icons.medical_services_outlined,
                  width: width,
                  selected: i == 0,
                  countText: '١٢ من ٣٤٠ منتج',
                  imageUrl: img,
                  onTap: () {},
                ),
            ]),
          ),
        ),
      ),
    );

/// بيلتقط أي خطأ layout (overflow) أثناء الـpump — الرسالة بتطلع في الكونسول
/// بس ومش بترسب التست لوحدها.
Future<void> _pumpChecking(WidgetTester t, Widget w) async {
  final errors = <FlutterErrorDetails>[];
  final prev = FlutterError.onError;
  FlutterError.onError = errors.add;
  await t.pumpWidget(w);
  await t.pump();
  FlutterError.onError = prev;
  final overflows = errors
      .map((e) => e.exceptionAsString())
      .where((m) => m.contains('overflow'))
      .toList();
  expect(overflows, isEmpty, reason: 'overflow: ${overflows.take(2).join(' | ')}');
}

void main() {
  testWidgets('320 عرض + خط 1.3: مفيش overflow في كارت القسم', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    await _pumpChecking(t, _host(width: 96, scale: 1.3));
  });

  testWidgets('390 عرض + خط 1.3: مفيش overflow', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    await _pumpChecking(t, _host(width: 110, scale: 1.3));
  });

  testWidgets('320 + خط 1.3: سطر العدد كامل ومش متقصّر بنقط', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    await _pumpChecking(t, _host(width: 96, scale: 1.3));
    final card = t.getRect(find.byKey(const Key('c0')));
    final count = find.text('١٢ من ٣٤٠ منتج').first;
    final para = t.renderObject<RenderParagraph>(count);
    expect(para.didExceedMaxLines, isFalse, reason: 'سطر العدد اتقصّر (نقط)');
    final box = t.getRect(find.ancestor(of: count, matching: find.byType(FittedBox)).first);
    expect(box.left >= card.left - 0.5, isTrue, reason: 'العدد طالع من شمال الكارت');
    expect(box.right <= card.right + 0.5, isTrue, reason: 'العدد مقصوص من يمين الكارت');
    expect(box.bottom <= card.bottom + 0.5, isTrue, reason: 'العدد مقصوص من تحت');
    expect(box.top >= card.top - 0.5, isTrue, reason: 'العدد طالع من فوق الكارت');
  });

  testWidgets('كارت بصورة + خط 1.3: مفيش overflow', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    await _pumpChecking(t, _host(width: 96, scale: 1.3, img: 'http://127.0.0.1:9/none.png'));
  });
}
