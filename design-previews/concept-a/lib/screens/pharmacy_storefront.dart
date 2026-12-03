import '../live.dart';
import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import '../page.dart';
import '../theme.dart';

/// Screen a6 — Pharmacy storefront («صيدلية»): a pharmacy's own page
/// in Concept A. Demo until the server exposes a per-pharmacy
/// catalog and logos — there is NO server catalog or logo yet, so
/// every product here is explicit demo and the avatar is a clean
/// icon tile (never an invented logo image).
///
/// Entry points: the pharmacy name under a product, the pharmacy
/// name on an Rx offer row, and the «صيدليات في منطقتك» cards.
/// The + button adds to the cart under the same a4 cart rules
/// (MenuItem line keyed by shop + item); the floating cart bar is
/// untouched (it lives on tabs 0-2 of the shell).
class PharmacyStorefrontPage extends StatefulWidget {
  final Pharmacy pharmacy;
  final CartModel cart;
  const PharmacyStorefrontPage(
      {super.key, required this.pharmacy, required this.cart});

  @override
  State<PharmacyStorefrontPage> createState() =>
      _PharmacyStorefrontPageState();
}

class _PharmacyStorefrontPageState extends State<PharmacyStorefrontPage> {
  String? _category;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<PharmacyProduct> get _visible {
    var list = pharmacyProducts
        .where((p) => p.pharmacy == widget.pharmacy.name)
        .toList();
    if (_category != null) {
      list =
          list.where((p) => p.storeCategory == _category).toList();
    }
    final q = _search.text.trim();
    if (q.isNotEmpty) {
      list = list.where((p) => p.name.contains(q)).toList();
    }
    return list;
  }

  void _add(PharmacyProduct p) {
    widget.cart.add(
      MenuItem(p.name, p.section, p.price, p.icon, p.from, p.to),
      shop: widget.pharmacy.name,
    );
    showAppSnack(context, 'تمت إضافة ${p.name} للسلة',
        icon: Icons.check_circle_outlined);
  }

  @override
  Widget build(BuildContext context) {
    final ph = widget.pharmacy;
    final subtitleParts = [
      if (ph.region.isNotEmpty) ph.region,
      'صيدلية معتمدة',
      ph.open ? 'مفتوح الآن' : 'مغلق',
    ];
    final products = _visible;
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          // Navy header: back chevron (RTL: points right), avatar
          // tile, name + region • صيدلية معتمدة • status, تجريبي badge.
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 48, 16, 18),
            decoration: const BoxDecoration(
              color: AppColors.navy,
              borderRadius: BorderRadius.only(
                bottomLeft: Radius.circular(24),
                bottomRight: Radius.circular(24),
              ),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_right_outlined, size: 22),
                  color: Colors.white,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                const SizedBox(width: 12),
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: AppColors.cream,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.local_pharmacy_outlined,
                      color: AppColors.navy, size: 28),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(ph.name,
                          style: t(20,
                              weight: FontWeight.w800, color: Colors.white)),
                      const SizedBox(height: 2),
                      Text(subtitleParts.join(' • '),
                          style: t(13,
                              weight: FontWeight.w600,
                              color: Colors.white70)),
                    ],
                  ),
                ),
                const DemoBadge(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Search inside THIS pharmacy only.
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.line),
                  ),
                  child: TextField(
                    controller: _search,
                    style: t(15, weight: FontWeight.w700),
                    decoration: InputDecoration(
                      hintText: 'ابحث عن منتجات',
                      hintStyle: t(13, color: AppColors.muted),
                      prefixIcon: const Icon(Icons.search_outlined,
                          color: AppColors.orange),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 20),
                const SectionHeader(title: 'تسوق حسب الفئة'),
                const SizedBox(height: 12),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.92,
                  ),
                  itemCount: pharmacyStoreCategories.length,
                  itemBuilder: (_, i) {
                    final c = pharmacyStoreCategories[i];
                    final selected = _category == c.$1;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => setState(() =>
                            _category = selected ? null : c.$1),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          decoration: BoxDecoration(
                            color: selected ? AppColors.navy : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                                color: selected
                                    ? AppColors.navy
                                    : AppColors.line),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(c.$2,
                                  size: 26,
                                  color: selected
                                      ? Colors.white
                                      : AppColors.orange),
                              const SizedBox(height: 6),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6),
                                child: Text(c.$1,
                                    style: t(11,
                                        weight: FontWeight.w800,
                                        color: selected
                                            ? Colors.white
                                            : AppColors.ink),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 20),
                SectionHeader(
                  title: 'الأفضل مبيعًا',
                  action: _category == null ? null : 'عرض الكل',
                  onAction: _category == null
                      ? null
                      : () => setState(() => _category = null),
                ),
                const SizedBox(height: 12),
                if (products.isEmpty)
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.info_outlined,
                            color: AppColors.orange, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              live.active ? 'مفيش منتجات معروضة هنا لسه' : 'مفيش منتجات معروضة هنا لسه — تجريبي',
                              style: caption),
                        ),
                      ],
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: products.length,
                    itemBuilder: (_, i) {
                      final p = products[i];
                      return AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 84,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: AppColors.cream,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(p.icon,
                                  size: 40, color: AppColors.navy),
                            ),
                            const SizedBox(height: 8),
                            Expanded(
                              child: Text(p.name,
                                  style: t(13, weight: FontWeight.w800),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis),
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Expanded(
                                  child: priceText(p.price,
                                      size: 15, color: AppColors.orange),
                                ),
                                Material(
                                  color: AppColors.orange,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    onTap: () => _add(p),
                                    customBorder: const CircleBorder(),
                                    child: const SizedBox(
                                      width: 34,
                                      height: 34,
                                      child: Icon(Icons.add_outlined,
                                          size: 20, color: Colors.white),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
