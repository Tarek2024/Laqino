// مسار الطلب الصح لرد صيدلية: الرد يدخل سلة التطبيق (cartRxReply) والسلة
// بتتفتح، فأي أصناف تانية في السلة بتفضل معاه في نفس الطلب ونفس المندوب
// ونفس الأجرة. مفيش delivery_orders هنا: المسار القديم (POST /medical/delivery،
// server.py:3715) بيعمل طلب دليفري مستقل بأجرة 0 برّه السلة.
//
// الدالة دي مستخدمة في مكانين — نفس المسار، مش نسختين:
//   - كارت رد الصيدلية في تاب «الصحة» (pharmacy.dart: «اطلب المتاح»)
//   - شاشة رد الروشتة (rx_customer.dart: «اطلب توصيل» بعد «أضف للسلة»)
import 'package:laqino_api/laqino_api.dart' as api;
import 'cart.dart';
import 'live.dart';
import 'out_of_region.dart';
import 'theme.dart' show showAppSnack;
import 'ui.dart';
import 'screens/live_screens.dart' show LiveCartPage;

/// مرآة محطات الروشتات في السلة المحلية (CartModel.shared) بعد أي إضافة أو
/// إزالة للروشتة من شاشة الرد: نفس اللي بيتعمل لما شاشة السلة تتفتح
/// (live_screens)، عشان بادج السلة يعدّ الروشتة فورًا من غير ما العميل يفتحها.
/// فشل القراءة مش بيوقف الإضافة: البادج هيتحدّث لما السلة تتفتح.
Future<void> syncRxCartMirror() async {
  if (!live.active) return;
  try {
    final c = await live.client.cart();
    CartModel.shared.setRxReplies(c.rxReplies);
  } catch (_) {/* السلة على السيرفر مش متاحة */}
}

/// يفتح سلة التطبيق (CartModel.shared) — نفس اللي «اطلب توصيل» بيفتحه.
Future<void> openRxCartPage(BuildContext context) async {
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AppDirectionality(child: LiveCartPage(cart: CartModel.shared))));
}

/// يضيف رد الصيدلية للسلة ثم يفتح السلة. بيرجّع false لو الإضافة فشلت (السلة
/// مقفولة على السيرفر أو النت واقف) — والسلة مش بتتفتح في الحالة دي.
/// نفس معالجة الأخطاء بتاعة «أضف للسلة» في شاشة الرد: 403 OUT_OF_REGION
/// بياخد حوار التحويل ومحاولة واحدة تانية، و404 معناه مفتاح السلة مقفول.
Future<bool> rxOrderFromCart(BuildContext context,
    {required int rxId, required int providerId}) async {
  var retried = false;
  while (true) {
    try {
      await live.client.cartRxReply(rxId, providerId);
      break;
    } on api.ApiError catch (e) {
      if (!retried && context.mounted && await showOutOfRegionDialog(context, e)) {
        retried = true;
        continue;
      }
      if (context.mounted) {
        final msg = e.status == 404
            ? 'السلة مقفولة على السيرفر دلوقتي (مفتاح السلة أو سلة الروشتات مقفول) — الإدارة لازم تفتحها.'
            : e.message;
        showAppSnack(context, msg, icon: Icons.error_outline);
      }
      return false;
    } catch (_) {
      if (context.mounted) {
        showAppSnack(context, 'تعذّر الاتصال بالسيرفر', icon: Icons.error_outline);
      }
      return false;
    }
  }
  await syncRxCartMirror();
  if (!context.mounted) return false;
  await openRxCartPage(context);
  return true;
}
