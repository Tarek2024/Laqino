import './ui.dart';
import 'cart.dart';
import 'theme.dart';
import 'screens/cart_page.dart';

/// شريط السلة العايم (البرتقالي): بيظهر أول ما يتحط صنف، وعليه عدد الأصناف
/// وإجمالي المنتجات، وبيفتح شاشة السلة. نفس الودجت بيستخدمه المطعم والصيدلية
/// — مكان واحد وشكل واحد وسلوك واحد.
class CartBar extends StatelessWidget {
  final CartModel cart;
  const CartBar({super.key, required this.cart});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cart,
      builder: (_, __) {
        // العدد والإجمالي شاملين محطات الروشتات، عشان الشريط يظهر لو السلة
        // فيها رد صيدلية بس.
        final count = cart.count + cart.rxCount;
        if (count == 0) return const SizedBox.shrink();
        return Material(
          color: Colors.transparent,
          child: InkWell(
            key: const Key('cart_bar'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CartPage(cart: cart))),
            borderRadius: BorderRadius.circular(12),
            child: Ink(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: AppColors.orange,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.orange.withValues(alpha: 0.4),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                children: [
                  Badge.count(
                    count: count,
                    backgroundColor: AppColors.card,
                    textColor: AppColors.orange,
                    textStyle: t(11,
                        weight: FontWeight.w800, color: AppColors.orange),
                    child: const Icon(Icons.shopping_cart_outlined,
                        color: Colors.white, size: 22),
                  ),
                  const SizedBox(width: 12),
                  Text('عرض السلة',
                      style: t(15,
                          weight: FontWeight.w800, color: Colors.white)),
                  const Spacer(),
                  priceText(cart.payableAllTotal + cart.rxTotal,
                      size: 15, color: Colors.white),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
