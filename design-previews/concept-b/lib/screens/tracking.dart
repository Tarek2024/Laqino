import 'package:flutter/material.dart';
import '../theme.dart';

/// Order tracking + delivery timeline (no backend — preview state).
class TrackingScreen extends StatelessWidget {
  const TrackingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('تم استلام الطلب', 'بيت المشويات أكد طلبك', true),
      ('قيد التحضير', 'المطعم بيجهز الأكل دلوقتي', true),
      ('الدليفري في الطريق', 'أحمد في طريقه ليك — 15 دقيقة', true),
      ('تم التوصيل', 'بالهنا والشفا', false),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('تتبع الطلب #4821')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          _mapCard(),
          const SizedBox(height: 16),
          _courierCard(),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: AppTheme.cardDecoration,
            child: Column(
              children: [
                for (var i = 0; i < steps.length; i++) ...[
                  _step(
                    steps[i].$1,
                    steps[i].$2,
                    steps[i].$3,
                    isLast: i == steps.length - 1,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: AppTheme.cardDecoration,
            child: const Row(
              children: [
                Icon(Icons.receipt_long_outlined,
                    color: AppColors.orange),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('مشاوي مشكلة × 1 • شيش طاووق × 1',
                          style: TextStyle(fontWeight: FontWeight.w700)),
                      SizedBox(height: 3),
                      Text('بيت المشويات — الدفع عند الاستلام',
                          style: TextStyle(
                              color: AppColors.muted, fontSize: 12.5)),
                    ],
                  ),
                ),
                Text('305 ج.م',
                    style: TextStyle(
                        color: AppColors.orange,
                        fontWeight: FontWeight.w900)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _mapCard() {
    return Container(
      height: 190,
      decoration: AppTheme.cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Container(color: const Color(0xFFEAF3FF)),
          CustomPaint(painter: _RoadPainter()),
          const Positioned(
            top: 16,
            right: 16,
            child: _MapPin(label: 'المطعم', orange: false),
          ),
          const Positioned(
            bottom: 24,
            left: 24,
            child: _MapPin(label: 'بيتك', orange: true),
          ),
          Positioned(
            top: 84,
            right: 0,
            left: 0,
            child: Center(
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: AppTheme.softShadow,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delivery_dining_outlined,
                        color: AppColors.orange, size: 18),
                    SizedBox(width: 6),
                    Text('الدليفري على بعد 1.2 كم',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 12.5)),
                  ],
                ),
              ),
            ),
          ),
          const Positioned(
            bottom: 12,
            right: 12,
            child: Text('الوصول المتوقع: 15 دقيقة',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  Widget _courierCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: AppColors.cream,
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(Icons.person_outline,
                color: AppColors.orange, size: 28),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('أحمد — الدليفري بتاعك',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                SizedBox(height: 3),
                Text('موتوسيكل • 4.9 ★ • 320 توصيلة',
                    style:
                        TextStyle(color: AppColors.muted, fontSize: 12.5)),
              ],
            ),
          ),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.call_outlined, color: AppColors.orange),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.orangeSoft,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.chat_outlined, color: AppColors.orange),
            style: IconButton.styleFrom(
              backgroundColor: AppColors.orangeSoft,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _step(String title, String sub, bool done, {bool isLast = false}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: done ? AppColors.orange : const Color(0xFFEDF0F3),
                shape: BoxShape.circle,
              ),
              child: Icon(
                  done ? Icons.check : Icons.circle_outlined,
                  color: done ? Colors.white : AppColors.muted,
                  size: 16),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 34,
                color: done ? AppColors.orange : AppColors.line,
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 3, bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14.5,
                        color: done ? AppColors.ink : AppColors.muted)),
                const SizedBox(height: 2),
                Text(sub,
                    style: const TextStyle(
                        color: AppColors.muted, fontSize: 12.5)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MapPin extends StatelessWidget {
  final String label;
  final bool orange;
  const _MapPin({required this.label, required this.orange});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(Icons.location_on,
            color: orange ? AppColors.orange : AppColors.ink, size: 30),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            boxShadow: AppTheme.softShadow,
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }
}

class _RoadPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 10
      ..style = PaintingStyle.stroke;
    final path = Path()
      ..moveTo(size.width * 0.85, size.height * 0.1)
      ..quadraticBezierTo(size.width * 0.4, size.height * 0.45,
          size.width * 0.2, size.height * 0.85);
    canvas.drawPath(path, paint);
    final dash = Paint()
      ..color = AppColors.orange
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    canvas.drawPath(path, dash);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
