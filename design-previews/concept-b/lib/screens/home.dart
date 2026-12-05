import 'package:flutter/material.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'notifications.dart';

class HomeTab extends StatelessWidget {
  final VoidCallback onGoRestaurants;
  final VoidCallback onGoMarket;
  final VoidCallback onGoPharmacy;
  final VoidCallback onGoCart;
  final VoidCallback onGoTracking;
  final VoidCallback onOpenRestaurant;
  const HomeTab({
    super.key,
    required this.onGoRestaurants,
    required this.onGoMarket,
    required this.onGoPharmacy,
    required this.onGoCart,
    required this.onGoTracking,
    required this.onOpenRestaurant,
  });

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _header(context),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: SearchBarFake(),
        ),
        _banners(),
        _categories(context),
        _activeOrder(context),
        const SectionHeader('مطاعم مميزة',
            action: 'عرض الكل', onAction: null),
        ...restaurants.take(3).map((r) => _restaurantCard(context, r)),
        const SectionHeader('عروض اليوم', action: 'كل العروض'),
        _offersRow(),
      ],
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
      decoration: const BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Center(
                    child: Text('ل',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 24,
                            fontWeight: FontWeight.w900))),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('أهلاً، محمد',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(Icons.location_on_outlined,
                            size: 14, color: AppColors.orange),
                        SizedBox(width: 3),
                        Text(userCity,
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12.5)),
                      ],
                    ),
                  ],
                ),
              ),
              _iconBtn(Icons.notifications_outlined, () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const NotificationsScreen()));
              }),
              const SizedBox(width: 8),
              _iconBtn(Icons.shopping_cart_outlined, onGoCart, badge: true),
            ],
          ),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, VoidCallback onTap, {bool badge = false}) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: AppTheme.softShadow,
            ),
            child: Icon(icon, color: AppColors.ink, size: 21),
          ),
        ),
        if (badge)
          ListenableBuilder(
            listenable: Cart.instance,
            builder: (context, _) {
              final n = Cart.instance.count;
              if (n == 0) return const SizedBox.shrink();
              return Positioned(
                top: -5,
                left: -5,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.orange,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text('$n',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _banners() {
    return SizedBox(
      height: 158,
      child: PageView.builder(
        itemCount: banners.length,
        controller: PageController(viewportFraction: 0.9),
        itemBuilder: (context, i) {
          final b = banners[i];
          return Container(
            margin: const EdgeInsets.fromLTRB(4, 16, 12, 0),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: AppTheme.softShadow,
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NetImage(b['img']!),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Colors.black.withValues(alpha: 0.72),
                        Colors.black.withValues(alpha: 0.15),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(b['title']!,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 19,
                              fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      Text(b['sub']!,
                          style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.9),
                              fontSize: 13)),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 7),
                        decoration: BoxDecoration(
                          color: AppColors.orange,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text('اطلب دلوقتي',
                            style: TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _categories(BuildContext context) {
    final items = [
      (Icons.restaurant, 'مطاعم', onGoRestaurants),
      (Icons.storefront_outlined, 'ماركت', onGoMarket),
      (Icons.local_pharmacy_outlined, 'صيدلية', onGoPharmacy),
      (Icons.medical_services_outlined, 'دكاترة', onGoPharmacy),
      (Icons.local_offer_outlined, 'عروض', onGoRestaurants),
      (Icons.delivery_dining_outlined, 'تتبع طلب', onGoTracking),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 4),
      child: GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 16,
          crossAxisSpacing: 8,
          childAspectRatio: 1.05,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final (icon, label, action) = items[i];
          return CategoryTile(
            icon: icon,
            label: label,
            tint: i.isEven ? AppColors.cream : const Color(0xFFEAF3FF),
            onTap: action,
          );
        },
      ),
    );
  }

  Widget _activeOrder(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: InkWell(
        onTap: onGoTracking,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.cardDecoration.copyWith(
            color: AppColors.cream,
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.delivery_dining_outlined,
                    color: AppColors.orange, size: 28),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('طلبك #4821 في الطريق',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                    SizedBox(height: 4),
                    Text('بيت المشويات • هيوصلك خلال 15 دقيقة',
                        style: TextStyle(
                            color: AppColors.muted, fontSize: 12.5)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _restaurantCard(BuildContext context, Restaurant r) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: InkWell(
        onTap: onOpenRestaurant,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: AppTheme.cardDecoration,
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  NetImage(r.img, height: 150, width: double.infinity),
                  Positioned(
                    top: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: AppColors.orange,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(r.badge,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(r.name,
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Text(
                              '${r.cuisine} • ${r.minutes} دقيقة • توصيل ${r.deliveryFee.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12.5)),
                        ],
                      ),
                    ),
                    RatingChip(r.rating),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _offersRow() {
    return SizedBox(
      height: 118,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: products.length,
        itemBuilder: (context, i) {
          final p = products[i];
          return Container(
            width: 200,
            margin: const EdgeInsetsDirectional.only(end: 12),
            decoration: AppTheme.cardDecoration,
            clipBehavior: Clip.antiAlias,
            child: Row(
              children: [
                NetImage(p.img, width: 84, height: 118),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        if (p.oldPrice > 0)
                          Text('${p.oldPrice.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(
                                  color: AppColors.muted,
                                  fontSize: 11.5,
                                  decoration: TextDecoration.lineThrough)),
                        Text('${p.price.toStringAsFixed(0)} ج.م',
                            style: const TextStyle(
                                color: AppColors.orange,
                                fontSize: 14,
                                fontWeight: FontWeight.w900)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
