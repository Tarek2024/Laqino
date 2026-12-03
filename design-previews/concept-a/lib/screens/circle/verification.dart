import 'package:flutter/material.dart';
import '../../theme.dart';

/// شاشة التحقق بالهوية — دائرة الجيران (تجريبي).
/// توضح ليه التحقق مطلوب، وتعرض واجهة كل حالة من حالات التحقق،
/// مع زر رفع مستند تجريبي (لا يوجد رفع فعلي).
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key});

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

enum _VerificationState {
  none,
  notRequired,
  pending,
  accepted,
  rejected,
  retry,
}

class _VerificationScreenState extends State<VerificationScreen> {
  _VerificationState _state = _VerificationState.pending;

  /// a11: 3 مرفوعات بدل مستند واحد — وش + ضهر + سيلفي (تجريبي).
  final _picked = <String>{};

  static const _stateLabels = {
    _VerificationState.none: 'مطلوب التحقق',
    _VerificationState.notRequired: 'غير مطلوب',
    _VerificationState.pending: 'قيد المراجعة',
    _VerificationState.accepted: 'مقبول',
    _VerificationState.rejected: 'مرفوض',
    _VerificationState.retry: 'محتاج إعادة رفع',
  };

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          title: Text(
            'التحقق بالهوية',
            style: t(18, weight: FontWeight.w800, color: Colors.white),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Row(
              children: [
                const IconTile(
                  icon: Icons.verified_user_outlined,
                  from: AppColors.navy2,
                  to: AppColors.navy,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('التحقق بالهوية', style: titleSm),
                      const SizedBox(height: 2),
                      Text('تأكيد إنك جار حقيقي في منطقتك', style: caption),
                    ],
                  ),
                ),
                const DemoBadge(),
              ],
            ),
            const SizedBox(height: 16),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ليه بنطلب التحقق؟', style: titleSm),
                  const SizedBox(height: 8),
                  _reason(
                    'التحقق بيأكد إنك جار حقيقي ساكن في المنطقة، مش حساب وهمي.',
                  ),
                  _reason(
                    'بيحمي الجيران من النصب والطلبات الوهمية داخل الدائرة.',
                  ),
                  _reason(
                    'بيفتح لك مميزات الدائرة: دعوة جيران جدد ونقاط الثقة.',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'بنطلب 3 مرفوعات: وش البطاقة + ضهرها + سيلفي، وبياناتك مش بتتشارك مع أي جار.',
                    style: caption,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'حالة التحقق'),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _VerificationState.values.map((s) {
                final selected = s == _state;
                return ChoiceChip(
                  label: Text(
                    _stateLabels[s]!,
                    style: t(
                      12,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink,
                    ),
                  ),
                  selected: selected,
                  selectedColor: AppColors.orange,
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: AppColors.line),
                  onSelected: (_) => setState(() => _state = s),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            _stateCard(),
            const SizedBox(height: 20),
            const SectionHeader(title: 'ارفع مستنداتك'),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('بطاقة الرقم القومي + سيلفي', style: titleSm),
                  const SizedBox(height: 4),
                  Text(
                    '3 صور واضحة — دي نسخة تجريبية، مفيش رفع فعلي.',
                    style: caption,
                  ),
                  const SizedBox(height: 12),
                  _uploadSlot('front', 'وش البطاقة',
                      'صورة واضحة لوش بطاقة الرقم القومي'),
                  const SizedBox(height: 10),
                  _uploadSlot('back', 'ضهر البطاقة',
                      'صورة واضحة لضهر بطاقة الرقم القومي'),
                  const SizedBox(height: 10),
                  _uploadSlot('selfie', 'سيلفي',
                      'صورة سيلفي ليك وانت ماسك البطاقة'),
                  if (_picked.length == 3) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.check_circle_outlined,
                          color: AppColors.green,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'تم اختيار التلات صور (تجريبي) — لم يتم الرفع فعليًا',
                            style: t(
                              12,
                              weight: FontWeight.w700,
                              color: AppColors.green,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _reason(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.check_circle_outlined,
            color: AppColors.green,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: t(14))),
        ],
      ),
    );
  }

  Widget _stateCard() {
    switch (_state) {
      case _VerificationState.none:
        return _statusCard(
          icon: Icons.verified_user_outlined,
          color: AppColors.orange,
          title: 'مطلوب التحقق',
          body:
              'لازم تتحقق بالهوية قبل ما تدعو جيران جدد أو تاخد طلبات. ارفع التلات صور تحت.',
        );
      case _VerificationState.notRequired:
        return _statusCard(
          icon: Icons.info_outlined,
          color: AppColors.muted,
          title: 'التحقق غير مطلوب',
          body:
              'حسابك مش محتاج تحقق دلوقتي. لو انضميت لدائرة جديدة، ممكن نطلبه منك.',
        );
      case _VerificationState.pending:
        return _statusCard(
          icon: Icons.hourglass_top_outlined,
          color: AppColors.amber,
          title: 'طلبك قيد المراجعة',
          body:
              'أرسلت المستند في 28/11/2026. فريق لاقينو بيراجع الطلب، وهنرد عليك خلال يومين.',
        );
      case _VerificationState.accepted:
        return _statusCard(
          icon: Icons.verified_outlined,
          color: AppColors.green,
          title: 'تم قبول التحقق',
          body: 'أنت موثّق منذ 15/11/2026. علامة التوثيق ظاهرة لجيران دائرتك.',
        );
      case _VerificationState.rejected:
        return _statusCard(
          icon: Icons.cancel_outlined,
          color: AppColors.red,
          title: 'اترفض الطلب',
          body: 'سبب الرفض: صورة المستند مش واضحة. ارفع صورة أوضح وحاول تاني.',
        );
      case _VerificationState.retry:
        return _statusCard(
          icon: Icons.refresh_outlined,
          color: AppColors.amber,
          title: 'محتاج إعادة رفع',
          body:
              'الصور اللي رفعتها مش واضحة كفاية. ارفع التلات صور تاني: وش البطاقة + ضهرها + سيلفي.',
        );
    }
  }

  /// a11: خانة رفع واحدة من التلاتة (وش / ضهر / سيلفي) — تجريبي.
  Widget _uploadSlot(String key, String title, String hint) {
    final picked = _picked.contains(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              picked
                  ? Icons.check_circle_outlined
                  : Icons.upload_file_outlined,
              color: picked ? AppColors.green : AppColors.orange,
              size: 20,
            ),
            const SizedBox(width: 8),
            Expanded(child: Text(title, style: titleSm)),
          ],
        ),
        const SizedBox(height: 2),
        Text(hint, style: caption),
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          width: double.infinity,
          child: FilledButton(
            onPressed: () => setState(() => _picked.add(key)),
            style: FilledButton.styleFrom(
              backgroundColor:
                  picked ? AppColors.green : AppColors.orange,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              picked ? 'تم الاختيار (تجريبي)' : 'ارفع صورة (تجريبي)',
              style: t(14, weight: FontWeight.w800, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }

  Widget _statusCard({
    required IconData icon,
    required Color color,
    required String title,
    required String body,
  }) {
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleSm),
                const SizedBox(height: 4),
                Text(body, style: t(14)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// شارة "تجريبي" — نفس نمط شارة الديمو المستخدمة في باقي الشاشات.
