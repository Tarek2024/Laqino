import '../ui.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';

/// Navy pickup-code block — shared by the demo order tracking page
/// and the a6 delivery-request confirmation (same card, different code).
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
        color: AppColors.heading,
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

/// 4-step order timeline — shared by the demo order tracking page and
/// the a6 delivery-request confirmation (same dots/connectors/progress,
/// different steps). One timeline component, two callers — never a
/// second, divergent timeline.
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

/// Screen 6 — Order tracking (v1, NO map): pickup code, 4-step timeline,
/// courier card as text only, summary on the new cart rules (COD = the
/// captain's fee only). Delivery address matches the cart.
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
          PageHeader(
              title: 'تتبع الطلب',
              subtitle:
                  trArgs('طلب #{0} • رحلة من محلين', [DemoOrder.orderId])),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                // Delivery code
                PickupCodeCard(code: DemoOrder.pickupCode),
                const SizedBox(height: 16),
                // Progress — shared timeline card (a6 reuses it for the
                // delivery-request confirmation).
                OrderTimelineCard(
                  statusLabel: 'قيد التحضير',
                  badgeBg: AppColors.cream,
                  badgeColor: AppColors.orange,
                  progress: 0.45,
                  steps: steps,
                ),
                const SizedBox(height: 12),
                // Delivery address only (no map in v1 — timeline + code +
                // captain text only).
                AppCard(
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
                            Text(DemoOrder.deliveryAddress, style: bodyBold),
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
                                Text(DemoOrder.captainName, style: titleSm),
                                Text('دليفري • موتوسيكل',
                                    style: caption),
                                const SizedBox(height: 2),
                                Text('التوصيل بيتحدد بعد قبول المندوب',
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
                                    trArgs('جاري فتح واتساب مع الكابتن {0}...', [DemoOrder.captainFirstName]),
                                    icon: Icons.chat_outlined),
                                icon: const Icon(Icons.chat_outlined, size: 18),
                                label: Text('واتساب',
                                    style: t(14,
                                        weight: FontWeight.w800,
                                        color: Colors.white)),
                                style: FilledButton.styleFrom(
                                  backgroundColor: AppColors.green,
                                  foregroundColor: AppColors.card,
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
                                    context, trArgs('جاري الاتصال بالكابتن {0}...', [DemoOrder.captainFirstName]),
                                    icon: Icons.call_outlined),
                                icon: const Icon(Icons.call_outlined, size: 18),
                                label: Text('اتصال',
                                    style: t(14,
                                        weight: FontWeight.w800,
                                        color: AppColors.heading)),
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
                // Order summary — COD is the captain's fee only;
                // products are paid to the shops directly. Per-shop
                // statuses come from DemoOrder (OrderStatus enum).
                AppCard(
                  child: Column(
                    children: [
                      ...DemoOrder.demoShopStatuses.entries.map((e) {
                        final rejected =
                            e.value == OrderStatus.rejected;
                        final total =
                            DemoOrder.demoShopTotals[e.key] ?? 0;
                        if (rejected) {
                          return Padding(
                            padding:
                                const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Text('${e.key} — ${e.value.label}',
                                    style: t(13,
                                        color: AppColors.muted,
                                        decoration: TextDecoration
                                            .lineThrough)),
                                const Spacer(),
                                Text('مستبعد',
                                    style: t(13,
                                        weight: FontWeight.w700,
                                        color: AppColors.muted)),
                              ],
                            ),
                          );
                        }
                        return _row('${e.key} — ${e.value.label}',
                            trArgs('{0} ج', [total]));
                      }),
                      _row(
                          trArgs('أجرة التوصيل (الكابتن {0})', [DemoOrder.captainFirstName]),
                          trArgs('{0} ج', [DemoOrder.captainSuggestedFee])),
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                            'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط',
                            style: t(11, color: AppColors.muted)),
                      ),
                      const Divider(height: 20),
                      Row(
                        children: [
                          Text('الكاش عند الاستلام',
                              style: t(14, weight: FontWeight.w800)),
                          const Spacer(),
                          priceText(DemoOrder.captainSuggestedFee,
                              size: 16, color: AppColors.orange),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'اتصل بالدليفري',
                  icon: Icons.call_outlined,
                  onTap: () => showAppSnack(context, trArgs('جاري الاتصال بالكابتن {0}...', [DemoOrder.captainFirstName]),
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
