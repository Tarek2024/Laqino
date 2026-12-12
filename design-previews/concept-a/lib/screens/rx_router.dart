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
  // قرار هندسي (12 ديسمبر 2026): لو تحميل /me أو طلبات الصيدلية فشل (شبكة أو 5xx)
  // فالدور أو حالة الصيدلية مش معروفة — ممنوع نفتح شاشة عميل أو نبعت نداء روشتات
  // بدور مجهول. بنعرض حالة محايدة مع إعادة محاولة، من غير أي لمس لمنطق التوزيع.
  if (live.accountLoadFailed || live.pharmacyAppsLoadFailed) {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => AppDirectionality(child: RxPharmacyStatusUnknown(rxId: rxId))));
    return;
  }
  Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => AppDirectionality(child: RxDetailScreen(id: rxId))));
}

/// شاشة «الحالة مش معروفة»: بتظهر لما نداء /me أو /my/applications يفشل (شبكة/5xx).
/// الرسالة محايدة لأي حساب — مش بتفترض إن الحساب صيدلية. زر «إعادة المحاولة» بيعيد
/// تحميل الحساب: لو صيدلية → لوحة الصيدلية على نفس الروشتة، لو عميل → شاشة روشتته،
/// ولو لسه مش معروف بيفضل على الشاشة دي مع إعادة تمكين الزر (مفيش دوسة من غير نتيجة).
class RxPharmacyStatusUnknown extends StatefulWidget {
  const RxPharmacyStatusUnknown({super.key, required this.rxId});
  final int rxId;

  @override
  State<RxPharmacyStatusUnknown> createState() =>
      _RxPharmacyStatusUnknownState();
}

class _RxPharmacyStatusUnknownState extends State<RxPharmacyStatusUnknown> {
  bool _busy = false;

  Future<void> _retry() async {
    if (_busy) return; // الدوسة المزدوجة ما تكررش النداء
    setState(() => _busy = true);
    try {
      await live.refreshAccount();
      if (!mounted) return;
      if (live.canPharmacy) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(
            builder: (_) => AppDirectionality(
                child: PharmacyDashboardScreen(
                    initialTab: 2, focusRxId: widget.rxId))));
        return;
      }
      if (!live.accountLoadFailed && !live.pharmacyAppsLoadFailed) {
        Navigator.of(context).pushReplacement(MaterialPageRoute(
            builder: (_) =>
                AppDirectionality(child: RxDetailScreen(id: widget.rxId))));
        return;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context); // dependency: النصوص بتمشي على اللغة الحالية
    return Scaffold(
      appBar: AppBar(title: Text(tr('الروشتة'))),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr('مش قادرين نحمّل بياناتك'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(tr('الاتصال بالسيرفر فشل. جرّب تاني.'),
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _retry,
                style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                child: _busy
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(tr('إعادة المحاولة')),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
