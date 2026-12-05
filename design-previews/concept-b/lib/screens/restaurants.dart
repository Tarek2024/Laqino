import 'package:flutter/material.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

class RestaurantsTab extends StatelessWidget {
  const RestaurantsTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text('المطاعم',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: SearchBarFake(hint: 'ابحث عن مطعم أو أكلة...'),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              _chip('الكل', true),
              _chip('مشويات', false),
              _chip('بيتزا', false),
              _chip('برجر', false),
              _chip('صحي', false),
              _chip('حلويات', false),
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...restaurants.map((r) => Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: _card(context, r),
            )),
      ],
    );
  }

  Widget _chip(String label, bool active) => Container(
        margin: const EdgeInsetsDirectional.only(end: 8),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: active ? AppColors.orange : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: active ? AppColors.orange : AppColors.line),
        ),
        child: Text(label,
            style: TextStyle(
                color: active ? Colors.white : AppColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 13)),
      );

  Widget _card(BuildContext context, Restaurant r) => InkWell(
        onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => MenuScreen(restaurant: r))),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: AppTheme.cardDecoration,
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              NetImage(r.img, width: 118, height: 118),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(r.name,
                                style: const TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800)),
                          ),
                          RatingChip(r.rating),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(r.cuisine,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12.5)),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          const Icon(Icons.access_time,
                              size: 14, color: AppColors.muted),
                          const SizedBox(width: 4),
                          Text('${r.minutes} دقيقة',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12)),
                          const SizedBox(width: 12),
                          const Icon(Icons.delivery_dining_outlined,
                              size: 15, color: AppColors.muted),
                          const SizedBox(width: 4),
                          Text('${r.deliveryFee.toStringAsFixed(0)} ج.م',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class MenuScreen extends StatelessWidget {
  final Restaurant restaurant;
  const MenuScreen({super.key, required this.restaurant});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 230,
            pinned: true,
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(restaurant.img),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.05),
                          Colors.black.withValues(alpha: 0.55),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 16,
                    right: 20,
                    left: 20,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(restaurant.name,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.w900)),
                        const SizedBox(height: 4),
                        Text(
                            '${restaurant.cuisine} • ${restaurant.minutes} دقيقة',
                            style: TextStyle(
                                color:
                                    Colors.white.withValues(alpha: 0.9),
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  RatingChip(restaurant.rating),
                  const SizedBox(width: 10),
                  _info(Icons.delivery_dining_outlined,
                      'توصيل ${restaurant.deliveryFee.toStringAsFixed(0)} ج.م'),
                  const SizedBox(width: 10),
                  _info(Icons.local_offer_outlined, restaurant.badge),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(
            child: SectionHeader('المنيو'),
          ),
          SliverList.builder(
            itemCount: restaurant.menu.length,
            itemBuilder: (context, i) {
              final d = restaurant.menu[i];
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Container(
                  decoration: AppTheme.cardDecoration,
                  clipBehavior: Clip.antiAlias,
                  child: Row(
                    children: [
                      NetImage(d.img, width: 104, height: 104),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.name,
                                  style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800)),
                              const SizedBox(height: 4),
                              Text(d.desc,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: AppColors.muted,
                                      fontSize: 12.5)),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text('${d.price.toStringAsFixed(0)} ج.م',
                                      style: const TextStyle(
                                          color: AppColors.orange,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w900)),
                                  const Spacer(),
                                  InkWell(
                                    onTap: () {
                                      Cart.instance.add(
                                          d.name, d.img, d.price);
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(SnackBar(
                                        content: Text(
                                            'اتضاف "${d.name}" للسلة',
                                            textAlign: TextAlign.center),
                                        duration:
                                            const Duration(seconds: 1),
                                        behavior: SnackBarBehavior.floating,
                                      ));
                                    },
                                    borderRadius: BorderRadius.circular(10),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 14, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: AppColors.orange,
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: const Text('أضف',
                                          style: TextStyle(
                                              color: Colors.white,
                                              fontWeight: FontWeight.w800,
                                              fontSize: 13)),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }

  Widget _info(IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: AppColors.orange),
            const SizedBox(width: 5),
            Text(label,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700)),
          ],
        ),
      );
}
