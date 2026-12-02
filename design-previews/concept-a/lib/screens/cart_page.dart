import 'package:flutter/material.dart';
import '../cart.dart';
import '../page.dart';
import '../theme.dart';
import 'tracking.dart';

/// Screen 4c — Cart: items, promo, address, cash on delivery, summary,
/// confirm opens a success sheet.
class CartPage extends StatefulWidget {
  final CartModel cart;
  const CartPage({super.key, required this.cart});

  @override
  State<CartPage> createState() => _CartPageState();
}

class _CartPageState extends State<CartPage> {
  final _promo = TextEditingController();
  String? _promoMsg;

  @override
  void dispose() {
    _promo.dispose();
    super.dispose();
  }

  void _applyPromo() {
    final ok = _promo.text.trim().toUpperCase() == 'PIZZA50';
    widget.cart.applyPromo(_promo.text);
    setState(() {
      _promoMsg = ok ? 'تم تطبيق خصم 95 ج' : 'الكود غير صحيح — جرّب PIZZA50';
    });
    showAppSnack(
        context,
        ok ? 'تم تطبيق خصم PIZZA50' : 'الكود غير صحيح — جرّب PIZZA50',
        icon: ok
            ? Icons.check_circle_outlined
            : Icons.local_offer_outlined);
  }

  void _confirm() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: Colors.white,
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
              decoration: const BoxDecoration(
                color: AppColors.greenSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.check_outlined, color: AppColors.green, size: 40),
            ),
            const SizedBox(height: 14),
            Text('تم استلام طلبك!', style: titleLg),
            const SizedBox(height: 4),
            Text('طلب #4821 • بيتزا كينج • الدفع عند الاستلام',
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
                  _sheetRow('المجموع الفرعي', '${widget.cart.subtotal} ج'),
                  _sheetRow('التوصيل', '${widget.cart.deliveryFee} ج'),
                  if (widget.cart.discount > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Text('الخصم (PIZZA50)',
                              style: t(13, color: AppColors.muted)),
                          const Spacer(),
                          discountText(widget.cart.discount),
                        ],
                      ),
                    ),
                  const Divider(height: 16),
                  Row(
                    children: [
                      Text('الإجمالي',
                          style: t(14, weight: FontWeight.w800)),
                      const Spacer(),
                      priceText(widget.cart.total,
                          size: 16, color: AppColors.orange),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            OrangeButton(
              label: 'تتبع طلبك',
              icon: Icons.delivery_dining_outlined,
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const TrackingPage()));
              },
            ),
            const SizedBox(height: 10),
            TextButton(
              onPressed: () {
                widget.cart.clear();
                Navigator.of(context).popUntil((r) => r.isFirst);
              },
              child: Text('متابعة التصفح',
                  style: t(14, weight: FontWeight.w800, color: AppColors.navy)),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListenableBuilder(
        listenable: widget.cart,
        builder: (_, __) {
          final cart = widget.cart;
          return Column(
            children: [
              const PageHeader(
                  title: 'السلة', subtitle: 'بيتزا كينج • مدينة نصر'),
              Expanded(
                child: cart.lines.isEmpty
                    ? _emptyState()
                    : ListView(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                        children: [
                          ...cart.lines.map((l) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: AppCard(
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
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(l.name, style: titleSm),
                                            Text(l.desc, style: caption),
                                            const SizedBox(height: 4),
                                            priceText(l.price,
                                                size: 14,
                                                color: AppColors.orange),
                                          ],
                                        ),
                                      ),
                                      Container(
                                        decoration: BoxDecoration(
                                          color: AppColors.cream,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                              color: AppColors.orange
                                                  .withValues(alpha: 0.4)),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            _stepBtn(Icons.add_outlined, () => cart
                                                .setQty(l.name, l.qty + 1)),
                                            Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6),
                                              child: Text('${l.qty}',
                                                  style: t(14,
                                                      weight:
                                                          FontWeight.w800)),
                                            ),
                                            _stepBtn(Icons.remove_outlined, () => cart
                                                .setQty(l.name, l.qty - 1)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )),
                          const SizedBox(height: 8),
                          // Promo field
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('كود الخصم', style: titleSm),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextField(
                                        controller: _promo,
                                        textDirection: TextDirection.ltr,
                                        textAlign: TextAlign.left,
                                        style: t(15, weight: FontWeight.w700),
                                        decoration: InputDecoration(
                                          hintText: 'PIZZA50',
                                          hintStyle:
                                              t(14, color: AppColors.muted),
                                          filled: true,
                                          fillColor: AppColors.bg,
                                          contentPadding:
                                              const EdgeInsets.symmetric(
                                                  horizontal: 12, vertical: 12),
                                          border: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            borderSide: const BorderSide(
                                                color: AppColors.line),
                                          ),
                                          enabledBorder: OutlineInputBorder(
                                            borderRadius:
                                                BorderRadius.circular(12),
                                            borderSide: const BorderSide(
                                                color: AppColors.line),
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    SizedBox(
                                      height: 46,
                                      child: FilledButton(
                                        onPressed: _applyPromo,
                                        style: FilledButton.styleFrom(
                                          backgroundColor: AppColors.navy,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12)),
                                        ),
                                        child: Text('تطبيق',
                                            style: t(14,
                                                weight: FontWeight.w800,
                                                color: Colors.white)),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_promoMsg != null) ...[
                                  const SizedBox(height: 6),
                                  Text(_promoMsg!,
                                      style: t(12,
                                          weight: FontWeight.w700,
                                          color: cart.promoApplied
                                              ? AppColors.green
                                              : AppColors.red)),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Address
                          AppCard(
                            child: Row(
                              children: [
                                const Icon(Icons.location_on_outlined,
                                    color: AppColors.orange),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text('التوصيل إلى', style: caption),
                                      Text('مدينة نصر – شارع عباس العقاد',
                                          style: bodyBold),
                                    ],
                                  ),
                                ),
                                Text('تغيير',
                                    style: t(13,
                                        weight: FontWeight.w800,
                                        color: AppColors.orange)),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Payment
                          AppCard(
                            child: Row(
                              children: [
                                const Icon(Icons.payments_outlined,
                                    color: AppColors.green),
                                const SizedBox(width: 10),
                                Expanded(
                                    child: Text('الدفع عند الاستلام (كاش)',
                                        style: bodyBold)),
                                const Icon(Icons.check_circle_outlined,
                                    color: AppColors.green),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          // Summary
                          AppCard(
                            child: Column(
                              children: [
                                _sumRow('المجموع الفرعي', cart.subtotal, false),
                                _sumRow('التوصيل', cart.deliveryFee, false),
                                if (cart.discount > 0)
                                  _sumRow('الخصم (PIZZA50)', -cart.discount,
                                      true),
                                const Divider(height: 20),
                                Row(
                                  children: [
                                    Text('الإجمالي',
                                        style: t(16,
                                            weight: FontWeight.w800)),
                                    const Spacer(),
                                    priceText(cart.total,
                                        size: 18, color: AppColors.orange),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          OrangeButton(
                            label: 'تأكيد الطلب • ${cart.total} ج',
                            onTap: _confirm,
                          ),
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

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.shopping_cart_outlined,
                size: 64, color: AppColors.muted),
            const SizedBox(height: 12),
            Text('سلتك فاضية', style: titleLg),
            const SizedBox(height: 4),
            Text('ضيف أكل من المطاعم أو منتجات من السوق',
                style: caption, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            OrangeButton(
              label: 'جرّب طلب تجريبي',
              onTap: () => widget.cart.fillDemoOrder(),
            ),
            const SizedBox(height: 8),
            Text('مارجريتا 110 ج + فطير ×2 بـ 80 ج = 190 ج',
                style: t(12, color: AppColors.muted)),
          ],
        ),
      ),
    );
  }

  Widget _sumRow(String label, int value, bool isDiscount) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: t(14, color: AppColors.muted)),
          const Spacer(),
          if (isDiscount)
            discountText(value.abs())
          else
            Text('${value.abs()} ج',
                style: t(14,
                    weight: FontWeight.w700, color: AppColors.ink)),
        ],
      ),
    );
  }

  Widget _sheetRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(label, style: t(13, color: AppColors.muted)),
          const Spacer(),
          Text(value, style: t(13, weight: FontWeight.w700)),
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
