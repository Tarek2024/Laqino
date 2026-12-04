import '../ui.dart';
import '../cart.dart';
import 'live_screens.dart';

/// السلة: شاشة واحدة بس هي [LiveCartPage]، ومربوطة بطلبات السلة الحقيقية على السيرفر
/// (إنشاء الطلب، حالته، المندوب، الإلغاء). مفيش مسار ديمو: لا رقم أوردر ثابت ولا أجرة ولا حالات وهمية.
/// لو مفيش حساب مسجّل، الشاشة بتعرض السلة المحلية وبتطلب تسجيل الدخول قبل إرسال الطلب.
class CartPage extends StatelessWidget {
  final CartModel cart;
  const CartPage({super.key, required this.cart});

  @override
  Widget build(BuildContext context) => LiveCartPage(cart: cart);
}
