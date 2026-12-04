import '../ui.dart';
import '../cart.dart';
import '../live.dart';
import 'live_screens.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';
import 'my_delivery_orders.dart';

/// Screen 4c — Cart, rebuilt on the real app rules:
/// a multi-shop journey (items grouped by shop, each shop with its own
/// status and a 30-minute reply deadline), a captain-suggested delivery
/// fee that the customer approves once, and cash on delivery covering
/// the delivery fee ONLY — products are paid to the shops directly.
/// No promo codes.
class CartPage extends StatefulWidget {
  final CartModel cart;
  const CartPage({super.key, required this.cart});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  void _confirm() {
    final cart = widget.cart;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.greenSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_outlined,
                  color: AppColors.green, size: 40),
            ),
            const SizedBox(height: 14),
            Text('تم استلام طلبك!', style: titleLg),
            const SizedBox(height: 4),
            Text(trArgs('طلب #{0} • رحلة من محلين • الدفع عند الاستلام', [DemoOrder.orderId]),
                style: caption, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            // Order summary inside the confirmation sheet
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                children: [
                  ...cart.shops.map((shop) {
                    final rejected =
                        cart.statusOf(shop) == OrderStatus.rejected;
                    return _sheetRow(trArgs('{0} — منتجات', [shop]),
                        rejected ? 'مستبعد' : trArgs('{0} ج', [cart.shopSubtotal(shop)]),
                        struck: rejected);
                  }),
                  _sheetRow('أجرة التوصيل (الكابتن)',
                      trArgs('{0} ج', [CartModel.suggestedFee])),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط',
                        style: t(11, color: AppColors.muted)),
                  ),
                  const Divider(height: 16),
                  Row(
                    children: [
                      Text('الكاش عند الاستلام',
                          style: t(14, weight: FontWeight.w800)),
                      const Spacer(),
                      priceText(cart.codAmount,
                          size: 16, color: AppColors.orange),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            OrangeButton(
              label: 'متابعة طلبك',
              icon: Icons.delivery_dining_outlined,
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const MyDeliveryOrdersPage()));
              },
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                widget.cart.clear();
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
              child: Text('متابعة التصفح',
                  style:
                      t(14, weight: FontWeight.w800, color: AppColors.heading)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (live.active) return LiveCartPage(cart: widget.cart);
    return PageScaffold(
      child: ListenableBuilder(
        listenable: widget.cart,
        builder: (_, __) {
          final cart = widget.cart;
          return Column(
            children: [
              PageHeader(
                  title: 'السلة',
                  subtitle: trArgs('رحلة متعددة المحلات • {0}', [DemoOrder.deliveryArea])),
              Expanded(
                child: cart.lines.isEmpty
                    ? _emptyState()
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                        children: [
                          if (cart.hasRejected) _rejectionAlert(cart),
                          ...cart.shops.map((shop) => Padding(
                                padding:
                                    const EdgeInsets.only(bottom: 10),
                                child: _shopGroup(cart, shop),
                              )),
                          const SizedBox(height: 2),
                          _feeCard(cart),
                          const SizedBox(height: 10),
                          _addressCard(),
                          const SizedBox(height: 10),
                          _paymentCard(),
                          const SizedBox(height: 10),
                          _codNote(),
                          const SizedBox(height: 10),
                          _summaryCard(cart),
                          const SizedBox(height: 16),
                          OrangeButton(
                            label: cart.feeAccepted
                                ? trArgs('تأكيد الطلب • كاش {0} ج', [cart.codAmount])
                                : 'تأكيد الطلب',
                            onTap: cart.canConfirm ? _confirm : null,
                          ),
                          if (!cart.feeAccepted) ...[
                            const SizedBox(height: 8),
                            Text('اقبل أجرة التوصيل المقترحة من الكابتن أولًا',
                                style: t(12,
                                    weight: FontWeight.w700,
                                    color: AppColors.orange),
                                textAlign: TextAlign.center),
                          ],
                          const SizedBox(height: 16),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Amber alert: a shop apologized mid-journey — its items are out of
  /// the bill, but the agreed delivery fee does not change.
  Widget _rejectionAlert(CartModel cart) {
    final names = cart.rejectedShops.join(sep());
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.amber.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: AppColors.amber.withValues(alpha: 0.55)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.warning_amber_outlined,
                color: Color(0xFFB45309), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('اعتذر المحل عن الطلب',
                      style: t(14, weight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text(
                      trArgs('{0} اعتذر عن طلبك — الأصناف دي اتشالت من الحساب، وأجرة التوصيل زي ما هي ({1} ج).', [names, CartModel.suggestedFee]),
                      style: t(12, color: AppColors.ink)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// One shop's group: name + status badge + reply deadline, its items,
  /// and its subtotal (marked as paid to the shop directly, or excluded
  /// when the shop rejected).
  Widget _shopGroup(CartModel cart, String shop) {
    final status = cart.statusOf(shop);
    final rejected = status == OrderStatus.rejected;
    final lines = cart.linesFor(shop);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(shop, style: titleMd)),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: status.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(status.label,
                    style: t(12,
                        weight: FontWeight.w800, color: status.color)),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            rejected
                ? 'اعتذر المحل عن الطلب • الأصناف مستبعدة من الحساب'
                : status == OrderStatus.accepted
                    ? trArgs('مهلة الرد: {0} دقيقة • تم الرد خلال {1} دقائق', [CartModel.replyDeadlineMinutes, cart.replyMinutesOf(shop)])
                    : trArgs('مهلة الرد: {0} دقيقة • بانتظار رد المحل', [CartModel.replyDeadlineMinutes]),
            style: t(12,
                weight: FontWeight.w700,
                color: rejected ? AppColors.red : AppColors.muted),
          ),
          const SizedBox(height: 10),
          ...lines.map((l) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    FoodPhoto(
                        asset: l.photo,
                        seed: l.name,
                        icon: l.icon,
                        height: 64,
                        width: 64,
                        radius: const BorderRadius.all(
                            Radius.circular(12))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.name,
                              style: t(14,
                                  weight: FontWeight.w800,
                                  color: rejected
                                      ? AppColors.muted
                                      : AppColors.ink,
                                  decoration: rejected
                                      ? TextDecoration.lineThrough
                                      : null)),
                          Text(l.desc, style: caption),
                          const SizedBox(height: 4),
                          Text(trArgs('{0} ج', [l.price]),
                              style: t(14,
                                  weight: FontWeight.w800,
                                  color: rejected
                                      ? AppColors.muted
                                      : AppColors.orange,
                                  decoration: rejected
                                      ? TextDecoration.lineThrough
                                      : null)),
                        ],
                      ),
                    ),
                    if (!rejected)
                      Container(
                        decoration: BoxDecoration(
                          color: AppColors.cream,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: AppColors.orange
                                  .withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _stepBtn(Icons.add_outlined,
                                () => cart.setQtyLine(l, l.qty + 1)),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6),
                              child: Text('${l.qty}',
                                  style: t(14,
                                      weight: FontWeight.w800)),
                            ),
                            _stepBtn(Icons.remove_outlined,
                                () => cart.setQtyLine(l, l.qty - 1)),
                          ],
                        ),
                      ),
                  ],
                ),
              )),
          const Divider(height: 12),
          Row(
            children: [
              Text(trArgs('مجموع {0}', [shop]),
                  style: t(13, color: AppColors.muted)),
              const Spacer(),
              Text(trArgs('{0} ج', [cart.shopSubtotal(shop)]),
                  style: t(13,
                      weight: FontWeight.w800,
                      color:
                          rejected ? AppColors.muted : AppColors.ink,
                      decoration: rejected
                          ? TextDecoration.lineThrough
                          : null)),
              const SizedBox(width: 6),
              Text(rejected ? 'مستبعد' : 'تُدفع للمحل مباشرة',
                  style: t(11,
                      weight: FontWeight.w700,
                      color:
                          rejected ? AppColors.red : AppColors.green)),
            ],
          ),
        ],
      ),
    );
  }

  /// The captain's suggested delivery fee + one-time accept.
  Widget _feeCard(CartModel cart) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.delivery_dining_outlined,
                  color: AppColors.orange),
              const SizedBox(width: 10),
              Expanded(
                  child: Text('أجرة التوصيل المقترحة من الكابتن',
                      style: titleSm)),
            ],
          ),
          const SizedBox(height: 6),
          Text(
              trArgs('الكابتن {0} اقترح أجرة {1} ج للرحلة دي — الأجرة بتتقبل مرة واحدة ومبتتغيرش حتى لو محل اعتذر.', [DemoOrder.captainFirstName, CartModel.suggestedFee]),
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 12),
          Row(
            children: [
              priceText(CartModel.suggestedFee,
                  size: 22, color: AppColors.orange),
              const Spacer(),
              if (cart.feeAccepted)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.greenSoft,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle_outlined,
                          size: 18, color: AppColors.green),
                      const SizedBox(width: 6),
                      Text('تم قبول الأجرة',
                          style: t(13,
                              weight: FontWeight.w800,
                              color: AppColors.green)),
                    ],
                  ),
                )
              else
                SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: () => cart.acceptFee(),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: AppColors.card,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text('قبول',
                        style: t(14,
                            weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _addressCard() {
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.location_on_outlined, color: AppColors.orange),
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
          Text('تغيير',
              style: t(13,
                  weight: FontWeight.w800, color: AppColors.orange)),
        ],
      ),
    );
  }

  Widget _paymentCard() {
    return AppCard(
      child: Row(
        children: [
          const Icon(Icons.payments_outlined, color: AppColors.green),
          const SizedBox(width: 10),
          Expanded(child: Text('الدفع عند الاستلام (كاش)', style: bodyBold)),
          const Icon(Icons.check_circle_outlined, color: AppColors.green),
        ],
      ),
    );
  }

  /// The rule, stated plainly on the screen.
  Widget _codNote() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
            color: AppColors.orange.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outlined, color: AppColors.orange, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
                'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط',
                style: t(13, weight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard(CartModel cart) {
    return AppCard(
      child: Column(
        children: [
          ...cart.shops.map((shop) {
            final rejected =
                cart.statusOf(shop) == OrderStatus.rejected;
            return _sumRow(trArgs('{0} — منتجات', [shop]), cart.shopSubtotal(shop),
                note: rejected
                    ? 'مستبعد — المحل اعتذر'
                    : 'تُدفع للمحل مباشرة',
                struck: rejected);
          }),
          _sumRowText(
              trArgs('أجرة التوصيل — الكابتن {0}', [DemoOrder.captainFirstName]),
              cart.feeAccepted
                  ? trArgs('{0} ج', [CartModel.suggestedFee])
                  : CartModel.feePendingLabel,
              note: cart.feeAccepted ? 'تم قبولها' : null),
          const Divider(height: 20),
          Row(
            children: [
              Text('الكاش عند الاستلام',
                  style: t(16, weight: FontWeight.w800)),
              const Spacer(),
              if (cart.feeAccepted)
                priceText(cart.codAmount, size: 18, color: AppColors.orange)
              else
                Text(CartModel.feePendingLabel,
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.muted)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.shopping_cart_outlined,
                size: 64, color: AppColors.muted),
            const SizedBox(height: 12),
            Text('سلتك فاضية', style: titleLg),
            const SizedBox(height: 4),
            Text('ضيف أكل من المطاعم أو منتجات من السوق',
                style: caption, textAlign: TextAlign.center),
            if (!live.active) ...[
              const SizedBox(height: 20),
              OrangeButton(
                label: 'جرّب طلب تجريبي',
                onTap: () => widget.cart.fillDemoOrder(),
              ),
              const SizedBox(height: 8),
              Text('طلب تجريبي من محلين: بيتزا كينج + كبابجي الحاتي',
                  style: t(12, color: AppColors.muted)),
            ],
          ],
        ),
      ),
    );
  }

  /// Like _sumRow but with a free-text value (used for the fee line,
  /// which reads «تتحدد بعد قبول المندوب» until the customer accepts).
  Widget _sumRowText(String label, String value, {String? note}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: t(14, color: AppColors.ink)),
                if (note != null)
                  Text(note,
                      style: t(11,
                          weight: FontWeight.w700, color: AppColors.green)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(value,
              style: t(14, weight: FontWeight.w700, color: AppColors.ink)),
        ],
      ),
    );
  }

  Widget _sumRow(String label, int value,
      {String? note, bool struck = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: t(14,
                        color: struck ? AppColors.muted : AppColors.ink,
                        decoration:
                            struck ? TextDecoration.lineThrough : null)),
                if (note != null)
                  Text(note,
                      style: t(11,
                          weight: FontWeight.w700,
                          color: struck
                              ? AppColors.red
                              : AppColors.green)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(trArgs('{0} ج', [value]),
              style: t(14,
                  weight: FontWeight.w700,
                  color: struck ? AppColors.muted : AppColors.ink,
                  decoration: struck ? TextDecoration.lineThrough : null)),
        ],
      ),
    );
  }

  Widget _sheetRow(String label, String value, {bool struck = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label,
              style: t(13,
                  color: struck ? AppColors.muted : AppColors.ink,
                  decoration: struck ? TextDecoration.lineThrough : null)),
          const Spacer(),
          Text(value,
              style: t(13,
                  weight: FontWeight.w700,
                  color: struck ? AppColors.muted : AppColors.ink,
                  decoration: struck ? TextDecoration.lineThrough : null)),
        ],
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 36,
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: AppColors.orange),
      ),
    );
  }
}
