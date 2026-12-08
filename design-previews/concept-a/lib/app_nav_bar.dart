import './ui.dart';
import 'cart.dart';
import 'theme.dart';
import 'screens/cart_page.dart';

/// شريط التنقل السفلي (الحبة): الرئيسية / بحث / السلة — نفس الشكل والترتيب
/// والسلوك في كل شاشة فيها سلة (صفحة المطعم، صفحة الصيدلية وشبكة منتجاتها).
/// أيقونة السلة بتفتح شاشة السلة وبتوري عدد الأصناف.
class AppNavBar extends StatelessWidget {
  final CartModel cart;
  final VoidCallback? onSearch;
  const AppNavBar({super.key, required this.cart, this.onSearch});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(33),
        boxShadow: [
          BoxShadow(
            color: (AppColors.isDark ? Colors.black : AppColors.navy)
                .withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _item(Key('nav_home'), Icons.home_outlined, true,
              () => Navigator.of(context).popUntil((r) => r.isFirst)),
          _item(
              Key('nav_search'),
              Icons.search_outlined,
              false,
              onSearch ??
                  () => showAppSnack(context, 'دوّر في المنيو',
                      icon: Icons.search_outlined)),
          ListenableBuilder(
            listenable: cart,
            builder: (_, __) => _item(
                Key('nav_cart'),
                Icons.shopping_cart_outlined,
                false,
                () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => CartPage(cart: cart))),
                badge: cart.totalCount),
          ),
        ],
      ),
    );
  }

  Widget _item(Key key, IconData icon, bool active, VoidCallback onTap,
      {int badge = 0}) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: active ? AppColors.orange : Colors.transparent,
            shape: BoxShape.circle,
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(child: Icon(icon, color: Colors.white, size: 22)),
              if (badge > 0)
                Positioned(
                  top: 2,
                  left: 2,
                  child: Container(
                    key: const Key('nav_cart_badge'),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AppColors.orange,
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.navy, width: 1.5),
                    ),
                    child: Text('$badge',
                        style: t(9,
                            weight: FontWeight.w800, color: Colors.white)),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
