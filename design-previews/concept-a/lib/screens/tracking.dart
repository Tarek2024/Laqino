import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../page.dart';
import '../theme.dart';

/// Screen 6 — Order tracking + delivery: steps, drawn map, courier card,
/// 6-digit code. Delivery address matches the cart: مدينة نصر.
class TrackingPage extends StatelessWidget {
  const TrackingPage({super.key});

  static const steps = [
    ('تم تأكيد الطلب', 'بيتزا كينج استلم طلبك', true, true),
    ('قيد التحضير', 'بيتزا كينج بيجهّز طلبك دلوقتي', false, true),
    ('الدليفري في الطريق', 'الكابتن أحمد في الطريق ليك', false, false),
    ('تم التوصيل', 'سلّم الكود للدليفري عند الاستلام', false, false),
  ];

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
              title: 'تتبع الطلب', subtitle: 'طلب #4821 • بيتزا كينج'),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Delivery code
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: AppColors.navy,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text('كود الاستلام',
                          style: t(13,
                              weight: FontWeight.w700, color: Colors.white70)),
                      const SizedBox(height: 6),
                      Text('483920',
                          style: t(36,
                              weight: FontWeight.w900, color: Colors.white)),
                      const SizedBox(height: 4),
                      Text('شارك الكود مع الدليفري عند الاستلام',
                          style: t(12,
                              weight: FontWeight.w600, color: Colors.white70)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Progress
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text('حالة الطلب', style: titleMd),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text('قيد التحضير',
                                style: t(12,
                                    weight: FontWeight.w800,
                                    color: AppColors.orange)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      LinearProgressIndicator(
                        value: 0.45,
                        backgroundColor: AppColors.line,
                        valueColor: const AlwaysStoppedAnimation<Color>(
                            AppColors.orange),
                        borderRadius: BorderRadius.circular(4),
                        minHeight: 8,
                      ),
                      const SizedBox(height: 16),
                      ...steps.asMap().entries.map((e) {
                        final i = e.key;
                        final s = e.value;
                        final done = s.$3;
                        final active = s.$4;
                        final last = i == steps.length - 1;
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Column(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: done
                                        ? AppColors.green
                                        : active
                                            ? AppColors.orange
                                            : AppColors.line,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    done
                                        ? Icons.check_outlined
                                        : active
                                            ? Icons.restaurant_outlined
                                            : Icons.circle_outlined,
                                    color: done || active
                                        ? Colors.white
                                        : AppColors.muted,
                                    size: 15,
                                  ),
                                ),
                                if (!last)
                                  Container(
                                    width: 2,
                                    height: 28,
                                    color: done
                                        ? AppColors.green
                                        : AppColors.line,
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 3),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.$1,
                                        style: t(14,
                                            weight: FontWeight.w800,
                                            color: done || active
                                                ? AppColors.ink
                                                : AppColors.muted)),
                                    Text(s.$2, style: caption),
                                    const SizedBox(height: 14),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Live map + delivery address (drawn map, no tiles)
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      const SizedBox(
                        height: 200,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _TrackingMapPainter(),
                          size: Size.infinite,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                        child: Row(
                          children: [
                            const Icon(Icons.location_on_outlined,
                                color: AppColors.orange),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('التوصيل إلى', style: caption),
                                  Text('مدينة نصر – شارع عباس العقاد',
                                      style: bodyBold),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 22,
                              height: 4,
                              decoration: BoxDecoration(
                                color: AppColors.orange,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text('مسار الدليفري', style: captionBold),
                            const Spacer(),
                            Container(
                              width: 10,
                              height: 10,
                              decoration: const BoxDecoration(
                                color: AppColors.navy,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text('الكابتن أحمد', style: captionBold),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Courier card
                AppCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: AppColors.cream,
                              borderRadius: BorderRadius.circular(28),
                            ),
                            child: const Icon(Icons.delivery_dining_outlined,
                                color: AppColors.orange, size: 28),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('أحمد محمد', style: titleSm),
                                Text('دليفري • موتوسيكل • 4.9',
                                    style: caption),
                                const SizedBox(height: 2),
                                Text('التوصيل خلال 20-25 دقيقة',
                                    style: t(12,
                                        weight: FontWeight.w700,
                                        color: AppColors.green)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton.icon(
                                onPressed: () => showAppSnack(context,
                                    'جاري فتح واتساب مع الكابتن أحمد...',
                                    icon: Icons.chat_outlined),
                                icon: const Icon(Icons.chat_outlined, size: 18),
                                label: Text('واتساب',
                                    style: t(14,
                                        weight: FontWeight.w800,
                                        color: Colors.white)),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.green,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: SizedBox(
                              height: 46,
                              child: FilledButton.tonalIcon(
                                onPressed: () => showAppSnack(
                                    context, 'جاري الاتصال بالكابتن أحمد...',
                                    icon: Icons.call_outlined),
                                icon: const Icon(Icons.call_outlined, size: 18),
                                label: Text('اتصال',
                                    style: t(14,
                                        weight: FontWeight.w800,
                                        color: AppColors.navy)),
                                style: FilledButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                // Order summary
                AppCard(
                  child: Column(
                    children: [
                      _row('مارجريتا (وسط + جبنة زيادة)', '110 ج'),
                      _row('فطير مشكل ×2', '80 ج'),
                      _row('التوصيل', '10 ج'),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Text('الخصم (PIZZA50)',
                                style: t(13, color: AppColors.muted)),
                            const Spacer(),
                            discountText(95),
                          ],
                        ),
                      ),
                      const Divider(height: 20),
                      Row(
                        children: [
                          Text('الإجمالي • كاش عند الاستلام',
                              style: t(14, weight: FontWeight.w800)),
                          const Spacer(),
                          priceText(105, size: 16, color: AppColors.orange),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'اتصل بالدليفري',
                  icon: Icons.call_outlined,
                  onTap: () => showAppSnack(context, 'جاري الاتصال بالكابتن أحمد...',
                      icon: Icons.call_outlined),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool green = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: t(13, color: AppColors.muted)),
          const Spacer(),
          Text(value,
              style: t(13,
                  weight: FontWeight.w700,
                  color: green ? AppColors.green : AppColors.ink)),
        ],
      ),
    );
  }
}

/// Drawn street map (CustomPainter, no network tiles): street grid with
/// named Cairo streets, building blocks, a park, a dashed orange delivery
/// route from the restaurant pin to the home pin, courier on the route.
class _TrackingMapPainter extends CustomPainter {
  const _TrackingMapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Base + building blocks
    canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFFE8EFE9));
    final block = Paint()..color = const Color(0xFFDDE5DF);
    for (final r in <Rect>[
      Rect.fromLTWH(w * 0.37, 8, w * 0.26, 50),
      Rect.fromLTWH(w * 0.77, 8, w * 0.19, 50),
      Rect.fromLTWH(w * 0.04, 88, w * 0.19, 40),
      Rect.fromLTWH(w * 0.37, 88, w * 0.26, 40),
      Rect.fromLTWH(w * 0.77, 88, w * 0.19, 40),
      Rect.fromLTWH(w * 0.04, 160, w * 0.19, 32),
      Rect.fromLTWH(w * 0.37, 160, w * 0.26, 32),
      Rect.fromLTWH(w * 0.77, 160, w * 0.19, 32),
    ]) {
      canvas.drawRect(r, block);
    }
    // A few inner buildings for texture
    final inner = Paint()..color = const Color(0xFFD2DAD4);
    canvas.drawRect(Rect.fromLTWH(w * 0.40, 16, w * 0.09, 34), inner);
    canvas.drawRect(Rect.fromLTWH(w * 0.80, 96, w * 0.07, 24), inner);
    canvas.drawRect(Rect.fromLTWH(w * 0.40, 168, w * 0.09, 16), inner);

    // Park (top-left) + trees
    canvas.drawRect(Rect.fromLTWH(w * 0.04, 8, w * 0.19, 50),
        Paint()..color = const Color(0xFFC2E4C9));
    final tree = Paint()..color = const Color(0xFF7FBF8E);
    for (final c in <Offset>[
      Offset(w * 0.09, 22),
      Offset(w * 0.15, 38),
      Offset(w * 0.20, 20),
      Offset(w * 0.12, 48),
    ]) {
      canvas.drawCircle(c, 6, tree);
    }

    // Streets: white bands with a light border
    final border = Paint()..color = const Color(0xFFD2D9D4);
    final road = Paint()..color = Colors.white;
    for (final r in <Rect>[
      Rect.fromLTWH(0, 64, w, 18), // horizontal, y 64-82
      Rect.fromLTWH(0, 136, w, 18), // horizontal, y 136-154
      Rect.fromLTWH(w * 0.30 - 7, 0, 14, h), // vertical x 0.30
      Rect.fromLTWH(w * 0.70 - 7, 0, 14, h), // vertical x 0.70
    ]) {
      canvas.drawRect(r.inflate(1.5), border);
      canvas.drawRect(r, road);
    }

    // Street names (white pill behind so the dashed route never
    // strikes through the text)
    _label(canvas, 'شارع مصطفى النحاس', Offset(w * 0.76, 73),
        const Color(0xFF7A8699), 10);
    _label(canvas, 'شارع عباس العقاد', Offset(w * 0.52, 145),
        const Color(0xFF7A8699), 10);

    // Dashed orange route: restaurant -> home, following the streets
    final route = Path()
      ..moveTo(w * 0.70, 40)
      ..lineTo(w * 0.70, 73)
      ..lineTo(w * 0.30, 73)
      ..lineTo(w * 0.30, 145)
      ..lineTo(w * 0.14, 145);
    final dashPaint = Paint()
      ..color = AppColors.orange
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round;
    for (final metric in route.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final end = math.min(d + 10, metric.length);
        canvas.drawPath(metric.extractPath(d, end), dashPaint);
        d += 18;
      }
    }

    // Pins
    _pin(canvas, Offset(w * 0.70, 40), AppColors.orange, 'بيتزا كينج', true);
    _pin(canvas, Offset(w * 0.14, 145), AppColors.navy, 'بيتك', false);
    // Courier marker on the route
    final courier = Offset(w * 0.50, 73);
    canvas.drawCircle(
        courier, 11, Paint()..color = AppColors.navy);
    canvas.drawCircle(
        courier,
        11,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
    canvas.drawCircle(courier, 3.5, Paint()..color = Colors.white);
    _pillLabel(canvas, 'الكابتن أحمد', Offset(w * 0.50, 50));
  }

  /// Plain grey street-name label, centered on [center], on a small
  /// white pill so it stays legible over the route dashes.
  void _label(Canvas canvas, String text, Offset center, Color color,
      double size) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: TextStyle(
              fontSize: size,
              fontWeight: FontWeight.w700,
              color: color,
              fontFamily: 'Cairo')),
      textDirection: TextDirection.rtl,
    )..layout();
    final rect = Rect.fromCenter(
        center: center,
        width: tp.width + 10,
        height: tp.height + 5);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(6)),
        Paint()..color = Colors.white.withValues(alpha: 0.92));
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  /// Bold label on a small white pill, centered on [center].
  void _pillLabel(Canvas canvas, String text, Offset center) {
    final tp = TextPainter(
      text: TextSpan(
          text: text,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              fontFamily: 'Cairo')),
      textDirection: TextDirection.rtl,
    )..layout();
    final rect = Rect.fromCenter(
        center: center,
        width: tp.width + 14,
        height: tp.height + 8);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(7)),
        Paint()..color = Colors.white.withValues(alpha: 0.94));
    tp.paint(canvas,
        Offset(rect.left + 7, rect.top + (rect.height - tp.height) / 2));
  }

  /// Map pin: circle + tip, with a pill label (above if [above], else below).
  void _pin(Canvas canvas, Offset c, Color color, String label, bool above) {
    final pin = Path()
      ..moveTo(c.dx - 7, c.dy + 5)
      ..lineTo(c.dx + 7, c.dy + 5)
      ..lineTo(c.dx, c.dy + 16)
      ..close();
    canvas.drawPath(pin, Paint()..color = color);
    canvas.drawCircle(c, 11, Paint()..color = color);
    canvas.drawCircle(
        c,
        11,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawCircle(c, 4, Paint()..color = Colors.white);
    _pillLabel(
        canvas, label, Offset(c.dx, above ? c.dy - 26 : c.dy + 30));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
