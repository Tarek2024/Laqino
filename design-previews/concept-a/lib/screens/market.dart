import 'package:flutter/material.dart';
import '../cart.dart';
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// Screen 4a — Market tab: 2-column ad grid, Hero cards, filter sheet,
/// skeleton loaders + pull-to-refresh.
class MarketTab extends StatefulWidget {
  final CartModel cart;
  const MarketTab({super.key, required this.cart});

  @override
  State<MarketTab> createState() => _MarketTabState();
}

class _MarketTabState extends State<MarketTab> {
  String _chip = 'الكل';
  String _sort = 'الأحدث';
  bool _loading = true;
  int _tab = 0; // 0 = السوق (ads grid), 1 = المحلات (shops list)
  List<String> get chips => marketChips;
  static const sorts = ['الأحدث', 'السعر: من الأقل', 'السعر: من الأعلى'];
  final Set<String> _favs = {};

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _loading = false);
    });
    if (live.active) {
      live.loadMarket().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    if (live.active) {
      try {
        await live.loadMarket();
      } catch (_) {}
    } else {
      await Future.delayed(const Duration(milliseconds: 900));
    }
    if (!mounted) return;
    setState(() => _loading = false);
    showAppSnack(context, 'تم تحديث إعلانات السوق',
        icon: Icons.check_circle_outlined);
  }

  List<MarketAd> get _list {
    var list = _chip == 'الكل'
        ? List<MarketAd>.from(marketAds)
        : marketAds.where((a) => a.cat == _chip).toList();
    if (_sort == 'السعر: من الأقل') {
      list.sort((a, b) => a.price.compareTo(b.price));
    } else if (_sort == 'السعر: من الأعلى') {
      list.sort((a, b) => b.price.compareTo(a.price));
    }
    return list;
  }

  void _openFilterSheet() {
    var picked = _sort;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Container(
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.line,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('ترتيب الإعلانات', style: titleLg),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: picked,
                onChanged: (v) => setSheetState(() => picked = v!),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: sorts
                      .map((s) => RadioListTile<String>(
                            value: s,
                            title: Text(s, style: bodyBold),
                            activeColor: AppColors.orange,
                            contentPadding: EdgeInsets.zero,
                          ))
                      .toList(),
                ),
              ),
              const SizedBox(height: 12),
              OrangeButton(
                label: 'تطبيق الترتيب',
                icon: Icons.sort_outlined,
                onTap: () {
                  setState(() => _sort = picked);
                  Navigator.of(sheetCtx).pop();
                  showAppSnack(context, 'تم تطبيق الترتيب: $picked',
                      icon: Icons.sort_outlined);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openQuickView(MarketAd ad) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.only(
            topLeft: Radius.circular(28),
            topRight: Radius.circular(28),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 150,
              child: FoodPhoto(
                asset: ad.photo,
                seed: ad.title,
                icon: ad.icon,
                iconSize: 52,
                radius: const BorderRadius.only(
                  topLeft: Radius.circular(28),
                  topRight: Radius.circular(28),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(ad.title, style: titleLg)),
                      priceText(ad.price, size: 18, color: AppColors.orange),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          size: 14, color: AppColors.muted),
                      Text(ad.area, style: caption),
                      const SizedBox(width: 12),
                      const Icon(Icons.access_time_outlined,
                          size: 14, color: AppColors.muted),
                      Text('منذ ساعتين', style: caption),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text('حالة ممتازة، استخدام خفيف. المعاينة في ${ad.area} والتواصل واتساب في أي وقت.',
                      style: body),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: OrangeButton(
                          label: 'عرض التفاصيل الكاملة',
                          height: 48,
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) =>
                                    ProductPage(ad: ad, cart: widget.cart)));
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      TonalButton(
                        label: 'أضف للسلة',
                        icon: Icons.shopping_cart_outlined,
                        onTap: () {
                          if (live.active) {
                            Navigator.of(sheetCtx).pop();
                            showAppSnack(context, 'إعلانات السوق بتتواصل فيها مع البائع، مش بتتضاف للسلة',
                                icon: Icons.info_outline);
                            return;
                          }
                          widget.cart.addAd(ad);
                          Navigator.of(sheetCtx).pop();
                          showAppSnack(
                              context, 'تمت إضافة "${ad.title}" للسلة',
                              icon: Icons.shopping_cart_outlined);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _marketTabButton(String label, int index) {
    final selected = _tab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(9),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(label,
              style: t(14,
                  weight: FontWeight.w800,
                  color: selected ? Colors.white : AppColors.muted)),
        ),
      ),
    );
  }

  Widget _shopsList() {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
      itemCount: marketShops.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (_, i) {
        final shop = marketShops[i];
        return AppCard(
          onTap: () => showAppSnack(context, 'جاري فتح "${shop.name}"...',
              icon: Icons.store_outlined),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                      colors: [shop.from, shop.to],
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(shop.icon, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(shop.name, style: t(14, weight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text('${shop.cat} • ${shop.area}', style: caption),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        const Icon(Icons.star_outlined,
                            size: 13, color: AppColors.amber),
                        Text(' ${shop.rating}',
                            style: t(12, weight: FontWeight.w700)),
                        const SizedBox(width: 8),
                        const Icon(Icons.location_on_outlined,
                            size: 13, color: AppColors.muted),
                        Text(shop.distance, style: caption),
                      ],
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: shop.open ? AppColors.greenSoft : AppColors.line,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(shop.open ? 'مفتوح' : 'مغلق',
                    style: t(11,
                        weight: FontWeight.w800,
                        color: shop.open
                            ? AppColors.green
                            : AppColors.muted)),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 52, 16, 20),
          decoration: const BoxDecoration(
            color: AppColors.navy,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(24),
              bottomRight: Radius.circular(24),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('السوق',
                            style: t(22,
                                weight: FontWeight.w800, color: Colors.white)),
                        const SizedBox(height: 4),
                        Text('128 إعلان في منطقتك',
                            style: t(13,
                                weight: FontWeight.w600,
                                color: Colors.white70)),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => showAppSnack(
                        context, 'أضف إعلانك الجديد — صوّر المنتج واكتب سعره',
                        icon: Icons.add_outlined),
                    icon: const Icon(Icons.add_outlined, size: 18),
                    label: Text('أضف إعلان جديد',
                        style: t(13, weight: FontWeight.w800)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.orange,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => showAppSnack(
                      context, 'دوّر على عربية، لبس، موبايل...',
                      icon: Icons.search_outlined),
                  borderRadius: BorderRadius.circular(12),
                  child: Ink(
                    height: 46,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.search_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text('دوّر على عربية، لبس، موبايل...',
                                style: t(13, color: AppColors.muted))),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            height: 44,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              children: [
                _marketTabButton('السوق', 0),
                _marketTabButton('المحلات', 1),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_tab == 0)
          SizedBox(
            height: 40,
            child: Row(
              children: [
                Expanded(
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: chips.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final selected = _chip == chips[i];
                      return ChoiceChip(
                        label: Text(chips[i],
                            style: t(13,
                                weight: FontWeight.w700,
                                color: selected
                                    ? Colors.white
                                    : AppColors.ink)),
                        selected: selected,
                        showCheckmark: false,
                        selectedColor: AppColors.orange,
                        backgroundColor: Colors.white,
                        side: BorderSide(
                            color: selected
                                ? AppColors.orange
                                : AppColors.line),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20)),
                        onSelected: (_) => setState(() => _chip = chips[i]),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 4),
                FilledButton.tonalIcon(
                  onPressed: _openFilterSheet,
                  icon: const Icon(Icons.tune_outlined, size: 18),
                  label:
                      Text('ترتيب', style: t(13, weight: FontWeight.w700)),
                  style: FilledButton.styleFrom(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20)),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            ),
          ),
        const SizedBox(height: 12),
        Expanded(
          child: _tab == 1
              ? _shopsList()
              : _loading
              ? GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 0.78,
                  ),
                  itemCount: 6,
                  itemBuilder: (_, __) => const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBox(height: 130),
                      SizedBox(height: 10),
                      SkeletonBox(height: 14, width: 110),
                      SizedBox(height: 6),
                      SkeletonBox(height: 14, width: 70),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  color: AppColors.orange,
                  backgroundColor: Colors.white,
                  child: GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 110),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 12,
                      crossAxisSpacing: 12,
                      childAspectRatio: 0.78,
                    ),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final ad = list[i];
                      final fav = _favs.contains(ad.title);
                      return AppCard(
                        padding: EdgeInsets.zero,
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                                builder: (_) =>
                                    ProductPage(ad: ad, cart: widget.cart))),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Hero(
                                tag: 'ad-${ad.title}',
                                child: FoodPhoto(
                                  asset: ad.photo,
                                  seed: ad.title,
                                  icon: ad.icon,
                                  iconSize: 46,
                                  radius: const BorderRadius.only(
                                    topLeft: Radius.circular(16),
                                    topRight: Radius.circular(16),
                                  ),
                                  child: Stack(
                                    children: [
                                      if (ad.badge != null)
                                        Positioned(
                                          top: 8,
                                          right: 8,
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: AppColors.green,
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(ad.badge!,
                                                style: t(10,
                                                    weight: FontWeight.w800,
                                                    color: Colors.white)),
                                          ),
                                        ),
                                      Positioned(
                                        top: 8,
                                        left: 8,
                                        child: Material(
                                          color: Colors.transparent,
                                          child: InkWell(
                                            onTap: () {
                                              setState(() {
                                                fav
                                                    ? _favs.remove(ad.title)
                                                    : _favs.add(ad.title);
                                              });
                                              showAppSnack(
                                                  context,
                                                  fav
                                                      ? 'تمت إزالة "${ad.title}" من المفضلة'
                                                      : 'تمت إضافة "${ad.title}" للمفضلة',
                                                  icon:
                                                      Icons.favorite_outlined);
                                            },
                                            borderRadius:
                                                BorderRadius.circular(15),
                                            child: Ink(
                                              width: 30,
                                              height: 30,
                                              decoration: const BoxDecoration(
                                                color: Colors.white,
                                                shape: BoxShape.circle,
                                              ),
                                              child: Icon(
                                                  fav
                                                      ? Icons.favorite_outlined
                                                      : Icons.favorite_border,
                                                  size: 16,
                                                  color: fav
                                                      ? AppColors.red
                                                      : AppColors.muted),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            // Long-press hint handled by the card itself:
                            InkWell(
                              onLongPress: () => _openQuickView(ad),
                              child: Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    Text(ad.title,
                                        style: t(13, weight: FontWeight.w800),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        const Icon(
                                            Icons.location_on_outlined,
                                            size: 12,
                                            color: AppColors.muted),
                                        Text(ad.area, style: caption),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    priceText(ad.price,
                                        size: 14, color: AppColors.orange),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }
}

/// Screen 4b — Product details page (Hero target).
class ProductPage extends StatelessWidget {
  final MarketAd ad;
  final CartModel cart;
  const ProductPage({super.key, required this.ad, required this.cart});

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      floatingBottom: OrangeButton(
        label: 'تواصل واتساب مع البائع',
        icon: Icons.chat_outlined,
        color: AppColors.green,
        onTap: () => showAppSnack(context, 'جاري فتح واتساب مع البائع...',
            icon: Icons.chat_outlined),
      ),
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 260,
            child: Hero(
              tag: 'ad-${ad.title}',
              child: FoodPhoto(
                asset: ad.photo,
                seed: ad.title,
                icon: ad.icon,
                iconSize: 110,
                radius: const BorderRadius.only(
                  bottomLeft: Radius.circular(24),
                  bottomRight: Radius.circular(24),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: 48,
                      right: 16,
                      child: IconButton(
                        icon: const Icon(Icons.arrow_back_outlined),
                        color: Colors.white,
                        style: IconButton.styleFrom(
                          backgroundColor:
                              Colors.white.withValues(alpha: 0.2),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () =>
                            Navigator.of(context).maybePop(),
                      ),
                    ),
                    if (ad.badge != null)
                      Positioned(
                        top: 48,
                        left: 16,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.green,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(ad.badge!,
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(ad.title, style: titleXl)),
                    priceText(ad.price, size: 20, color: AppColors.orange),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(Icons.location_on_outlined,
                        size: 14, color: AppColors.muted),
                    Text(ad.area, style: caption),
                    const SizedBox(width: 12),
                    const Icon(Icons.access_time_outlined,
                        size: 14, color: AppColors.muted),
                    Text('منذ ساعتين', style: caption),
                    const SizedBox(width: 12),
                    const Icon(Icons.visibility_outlined,
                        size: 14, color: AppColors.muted),
                    Text('1,240 مشاهدة', style: caption),
                  ],
                ),
                const SizedBox(height: 16),
                Text('تفاصيل الإعلان', style: titleMd),
                const SizedBox(height: 8),
                Text(
                  'حالة ممتازة، استخدام خفيف، السعر قابل للتفاوض البسيط. المعاينة في ${ad.area} والتواصل واتساب في أي وقت. البائع موثّق من لاقينو.',
                  style: body,
                ),
                const SizedBox(height: 16),
                AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: AppColors.cream,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: const Icon(Icons.person_outlined,
                            color: AppColors.orange, size: 28),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('أحمد م. — بائع موثّق', style: titleSm),
                            Row(
                              children: [
                                const Icon(Icons.star_outlined,
                                    size: 13, color: AppColors.amber),
                                Text(' 4.8 • 36 عملية ناجحة',
                                    style: caption),
                              ],
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.greenSoft,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text('موثّق',
                            style: t(11,
                                weight: FontWeight.w800,
                                color: AppColors.green)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OrangeButton(
                        label: 'أضف للسلة',
                        icon: Icons.shopping_cart_outlined,
                        onTap: () {
                          if (live.active) {
                            showAppSnack(context, 'إعلانات السوق بتتواصل فيها مع البائع، مش بتتضاف للسلة',
                                icon: Icons.info_outline);
                            return;
                          }
                          cart.addAd(ad);
                          showAppSnack(
                              context, 'تمت إضافة "${ad.title}" للسلة',
                              icon: Icons.shopping_cart_outlined);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => showAppSnack(
                            context, 'تمت إضافة "${ad.title}" للمفضلة',
                            icon: Icons.favorite_outlined),
                        borderRadius: BorderRadius.circular(12),
                        child: Ink(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.line),
                          ),
                          child: const Icon(Icons.favorite_border,
                              color: AppColors.red),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 110),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
