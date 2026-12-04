import 'package:flutter/material.dart';
import '../cart.dart';
import '../theme.dart';
import 'market.dart';
import 'navy_hero.dart';
import 'restaurants.dart';

/// a19 «ماركت» hub: navy hero + two big entries (مطاعم / متاجر). Each
/// entry opens the existing screen unchanged inside a normal page.
class MarketHubTab extends StatelessWidget {
  final CartModel cart;
  final VoidCallback? onBell;
  final VoidCallback? onUnauthorized;
  const MarketHubTab(
      {super.key, required this.cart, this.onBell, this.onUnauthorized});

  void _open(BuildContext context, String title, Widget body) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          title: Text(title,
              style: t(16, weight: FontWeight.w800, color: AppColors.navy)),
        ),
        body: body,
      ),
    ));
  }

  Widget _entry(BuildContext context,
      {required Key key,
      required IconData icon,
      required Color bg,
      required Color fg,
      required String title,
      required String line,
      required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Material(
        key: key,
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: AppColors.line),
              boxShadow: [
                BoxShadow(
                    color: AppColors.navy.withValues(alpha: .06),
                    blurRadius: 16,
                    offset: const Offset(0, 6)),
              ],
            ),
            child: Row(children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                    color: bg, borderRadius: BorderRadius.circular(18)),
                child: Icon(icon, color: fg, size: 28),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t(17, weight: FontWeight.w800)),
                    const SizedBox(height: 3),
                    Text(line, style: t(12.5, color: AppColors.muted)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left, color: AppColors.muted),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: EdgeInsets.zero, children: [
      NavyHero(
        title: 'ماركت',
        subtitle: 'مطاعم ومتاجر حواليك — اختار اللي محتاجه ويوصلك',
        titleSize: 22,
        onBell: onBell,
        onUnauthorized: onUnauthorized,
      ),
      const SizedBox(height: 16),
      _entry(context,
          key: const Key('hub_restaurants'),
          icon: Icons.restaurant_outlined,
          bg: AppColors.cream,
          fg: AppColors.orange,
          title: 'مطاعم',
          line: 'أكل جاهز من مطاعم منطقتك',
          onTap: () =>
              _open(context, 'مطاعم', RestaurantsTab(cart: cart))),
      _entry(context,
          key: const Key('hub_stores'),
          icon: Icons.storefront_outlined,
          bg: AppColors.greenSoft,
          fg: AppColors.green,
          title: 'متاجر',
          line: 'بقالة وطلبات البيت من متاجر قريبة',
          onTap: () => _open(context, 'متاجر', MarketTab(cart: cart))),
      const SizedBox(height: 110),
    ]);
  }
}
