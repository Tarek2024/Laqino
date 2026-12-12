import '../ui.dart';
import '../live.dart';
import '../theme.dart';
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
  // قرار المالك 12 ديسمبر 2026: لو تحميل طلبات الصيدلية فشل (شبكة أو 5xx) canPharmacy
  // بيفضل false، فالصيدلية كانت بتشوف شاشة العميل. هنا بنقول الحقيقة ونعرض إعادة
  // محاولة — من غير أي لمس لمنطق توزيع الروشتة.
  if (live.pharmacyAppsLoadFailed) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AppDirectionality(child: RxPharmacyStatusUnknown(rxId: rxId))));
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AppDirectionality(child: RxDetailScreen(id: rxId))));
}

/// شاشة الحالة الغير معروفة: بتظهر بس لما نداء /my/applications نفسه يفشل.
/// زر «إعادة المحاولة» بيعيد تحميل الحساب؛ لو الصيدلية اتأكدت بيفتح لوحة الصيدلية
/// على نفس الروشتة، ولو لسه فاشل بيفضل على نفس الشاشة (مفيش شاشة فاضية).
class RxPharmacyStatusUnknown extends StatelessWidget {
  const RxPharmacyStatusUnknown({super.key, required this.rxId});
  final int rxId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الروشتة')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('تعذّر تحميل حالة الصيدلية',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text('الاتصال بالسيرفر فشل، فمش قادرين نتأكد إن الحساب صيدلية. جرّب تاني.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton(
                onPressed: () async {
                  await live.refreshAccount();
                  if (!context.mounted) return;
                  if (live.canPharmacy) {
                    Navigator.of(context).pushReplacement(MaterialPageRoute(
                        builder: (_) => AppDirectionality(
                            child: PharmacyDashboardScreen(initialTab: 2, focusRxId: rxId))));
                  }
                },
                style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                child: const Text('إعادة المحاولة'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
