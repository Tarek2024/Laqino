import 'package:flutter/material.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

class MarketTab extends StatelessWidget {
  const MarketTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text('المتاجر والماركت',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: SearchBarFake(hint: 'ابحث عن منتج أو متجر...'),
        ),
        const SectionHeader('متاجر قريبة منك'),
        SizedBox(
          height: 168,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: stores.length,
            itemBuilder: (context, i) {
              final s = stores[i];
              return Container(
                width: 220,
                margin: const EdgeInsetsDirectional.only(end: 12),
                decoration: AppTheme.cardDecoration,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NetImage(s.img, height: 96, width: double.infinity),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5)),
                                const SizedBox(height: 3),
                                Text('${s.kind} • ${s.minutes} دقيقة',
                                    style: const TextStyle(
                                        color: AppColors.muted,
                                        fontSize: 12)),
                              ],
                            ),
                          ),
                          RatingChip(s.rating),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SectionHeader('منتجات مختارة', action: 'عرض الكل'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.78,
            ),
            itemCount: products.length,
            itemBuilder: (context, i) => _productCard(context, products[i]),
          ),
        ),
      ],
    );
  }

  Widget _productCard(BuildContext context, Product p) {
    return Container(
      decoration: AppTheme.cardDecoration,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              NetImage(p.img, height: 120, width: double.infinity),
              if (p.oldPrice > 0)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.red,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                        'خصم ${(((p.oldPrice - p.price) / p.oldPrice) * 100).round()}%',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800)),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 14)),
                const SizedBox(height: 2),
                Text('${p.unit} • ${p.store}',
                    style: const TextStyle(
                        color: AppColors.muted, fontSize: 11.5)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (p.oldPrice > 0)
                          Text('${p.oldPrice.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 11,
                                  decoration: TextDecoration.lineThrough)),
                        Text('${p.price.toStringAsFixed(0)} ج.م',
                            style: const TextStyle(
                                color: AppColors.orange,
                                fontSize: 15,
                                fontWeight: FontWeight.w900)),
                      ],
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: () {
                        Cart.instance.add(p.name, p.img, p.price);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('اتضاف "${p.name}" للسلة',
                                textAlign: TextAlign.center),
                            duration: const Duration(seconds: 1),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.orange,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.add,
                            color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CartScreen extends StatelessWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('السلة')),
      body: ListenableBuilder(
        listenable: Cart.instance,
        builder: (context, _) {
          final cart = Cart.instance;
          if (cart.items.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      color: AppColors.cream,
                      borderRadius: BorderRadius.circular(45),
                    ),
                    child: const Icon(Icons.shopping_cart_outlined,
                        size: 44, color: AppColors.orange),
                  ),
                  const SizedBox(height: 16),
                  const Text('سلتك فاضية',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 6),
                  const Text('ضيف منتجات من المطاعم أو الماركت',
                      style: TextStyle(color: AppColors.muted)),
                ],
              ),
            );
          }
          return Column(
            children: [
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  itemCount: cart.items.length,
                  itemBuilder: (context, i) {
                    final it = cart.items[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: AppTheme.cardDecoration,
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: NetImage(it.img, width: 64, height: 64),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(it.name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14.5)),
                                const SizedBox(height: 4),
                                Text(
                                    '${it.price.toStringAsFixed(0)} ج.م',
                                    style: const TextStyle(
                                        color: AppColors.orange,
                                        fontWeight: FontWeight.w900)),
                              ],
                            ),
                          ),
                          QtyStepper(
                            qty: it.qty,
                            onChanged: (q) => cart.setQty(it.name, q),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24)),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Column(
                  children: [
                    _row('المجموع الفرعي',
                        '${cart.subtotal.toStringAsFixed(0)} ج.م'),
                    const SizedBox(height: 8),
                    _row('التوصيل',
                        '${cart.deliveryFee.toStringAsFixed(0)} ج.م'),
                    const Divider(height: 24),
                    _row('الإجمالي',
                        '${cart.total.toStringAsFixed(0)} ج.م',
                        bold: true),
                    const SizedBox(height: 16),
                    OrangeButton('تأكيد الطلب • ${cart.total.toStringAsFixed(0)} ج.م',
                        icon: Icons.check_circle_outline,
                        onPressed: () {
                          cart.clear();
                          showDialog(
                            context: context,
                            builder: (_) => AlertDialog(
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                              title: const Text('تم استلام طلبك',
                                  textAlign: TextAlign.center),
                              content: const Text(
                                  'طلبك #4821 قيد التحضير، وتقدر تتابعه لحظة بلحظة من شاشة التتبع.',
                                  textAlign: TextAlign.center),
                              actions: [
                                TextButton(
                                  onPressed: () =>
                                      Navigator.of(context).pop(),
                                  child: const Text('تمام',
                                      style: TextStyle(
                                          color: AppColors.orange)),
                                ),
                              ],
                            ),
                          );
                        }),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Row(
        children: [
          Text(label,
              style: TextStyle(
                  color: bold ? AppColors.ink : AppColors.muted,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  fontSize: bold ? 16 : 14)),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
                  fontSize: bold ? 16 : 14)),
        ],
      );
}
