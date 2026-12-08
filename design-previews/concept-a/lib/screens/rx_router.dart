import '../ui.dart';
import '../live.dart';
import 'pharmacy_dashboard.dart';
import 'rx_customer.dart';

/// شاشة الروشتة وردود الصيدليات — نقطة واحدة يمر منها كل مدخل:
/// - الإشعار في شاشة الإشعارات (ref_type = 'prescription').
/// - البوش من FCM (kind = 'medical' مع oid_kind = 'prescription').
/// - قايمة «ردود على روشتتك» جوه تاب الصحة («التفاصيل والبحث»).
///
/// قبل كده كل مدخل كان بيعمل push بنفسه، والإشعار كان بيفتح صفحة من غير
/// الرد. دلوقتي المسار واحد: نفس الشاشة، نفس رقم الروشتة، ونفس اتجاه
/// الواجهة (AppDirectionality) اللي المسار الداخلي بيستخدمه.
///
/// حارس الدور (8 ديسمبر 2026): حساب صيدلية ما بيفتحش شاشة العميل.
/// شاشة العميل بتنادي GET /medical/prescriptions، والسيرفر بيرجّع روشتات
/// العميل الحالي بس (WHERE customer_id=?) — فحساب الصيدلية كان بيلاقي القايمة
/// فاضية ويعرض «غير موجود» بدل ما يشوف الروشتة اللي جاله إشعار عليها.
/// الصيدلية تروح لتاب «روشتات» (2) في لوحتها، على نفس الروشتة.
void openRxReplies(BuildContext context, int rxId) {
  if (rxId <= 0) return;
  if (live.canPharmacy) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AppDirectionality(
            child: PharmacyDashboardScreen(initialTab: 2, focusRxId: rxId))));
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AppDirectionality(child: RxDetailScreen(id: rxId))));
}
