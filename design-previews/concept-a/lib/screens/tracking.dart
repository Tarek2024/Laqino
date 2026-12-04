import '../theme.dart';
import '../ui.dart';

/// Navy pickup-code block — the delivery code on the cart tracking page
/// ([LiveTrackingPage]) and on the a6 delivery-request confirmation: same
/// card, different code.
class PickupCodeCard extends StatelessWidget {
  final String code;
  final String title;
  final String hint;
  const PickupCodeCard(
      {super.key,
      required this.code,
      this.title = 'كود الاستلام',
      this.hint = 'شارك الكود مع الدليفري عند الاستلام'});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(title,
              style:
                  t(13, weight: FontWeight.w700, color: Colors.white70)),
          const SizedBox(height: 6),
          Text(code,
              style: t(36, weight: FontWeight.w900, color: Colors.white)),
          const SizedBox(height: 4),
          Text(hint,
              style:
                  t(12, weight: FontWeight.w600, color: Colors.white70)),
        ],
      ),
    );
  }
}

/// 4-step order timeline — shared by the courier dashboard's order cards
/// (same dots/connectors/progress, different steps). One timeline
/// component, never a second, divergent timeline.
class OrderTimelineCard extends StatelessWidget {
  final String statusLabel;
  final Color badgeBg;
  final Color badgeColor;
  final double progress;
  final List<(String, String, bool, bool)> steps;
  final IconData activeIcon;
  const OrderTimelineCard(
      {super.key,
      required this.statusLabel,
      required this.badgeBg,
      required this.badgeColor,
      required this.progress,
      required this.steps,
      this.activeIcon = Icons.restaurant_outlined});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('حالة الطلب', style: titleMd),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(statusLabel,
                    style: t(12, weight: FontWeight.w800, color: badgeColor)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            backgroundColor: AppColors.line,
            valueColor:
                const AlwaysStoppedAnimation<Color>(AppColors.orange),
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
                                ? activeIcon
                                : Icons.circle_outlined,
                        color: done || active ? Colors.white : AppColors.muted,
                        size: 15,
                      ),
                    ),
                    if (!last)
                      Container(
                        width: 2,
                        height: 28,
                        color: done ? AppColors.green : AppColors.line,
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
    );
  }
}

/// حالة فاضية/خطأ واحدة للشاشتين اللي بيتفرّعوا من الملف ده (تتبع السلة
/// وتتبع الدليفري). ممنوع صفحة فاضية: رسالة واضحة + زرار تحديث + توضيح إن
/// في محاولة تلقائية جاية، لأن الشاشتين بتعملوا polling كل 5 ثواني.
class TrackingEmptyState extends StatelessWidget {
  final String message;
  final String hint;
  final VoidCallback? onRefresh;
  final bool loading;
  const TrackingEmptyState({
    super.key,
    required this.message,
    this.hint = 'بنجرب نجيب بيانات الطلب تاني كل 5 ثواني — أو دوس تحديث دلوقتي',
    this.onRefresh,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: AppCard(
        key: const Key('tracking_empty_state'),
        child: Column(
          children: [
            if (loading)
              const SizedBox(
                  width: 34,
                  height: 34,
                  child: CircularProgressIndicator(strokeWidth: 3))
            else
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                    color: AppColors.cream, shape: BoxShape.circle),
                child: const Icon(Icons.wifi_off_outlined,
                    color: AppColors.orange, size: 28),
              ),
            const SizedBox(height: 12),
            Text(message,
                key: const Key('tracking_empty_message'),
                textAlign: TextAlign.center,
                style: titleSm),
            const SizedBox(height: 6),
            Text(hint,
                textAlign: TextAlign.center,
                style: t(12, color: AppColors.muted, height: 1.5)),
            const SizedBox(height: 14),
            OrangeButton(
                key: const Key('tracking_refresh'),
                label: 'حدّث',
                icon: Icons.refresh,
                height: 46,
                onTap: onRefresh),
          ],
        ),
      ),
    );
  }
}
