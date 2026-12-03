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

enum _VerificationState { notRequired, pending, accepted, rejected }

class _VerificationScreenState extends State<VerificationScreen> {
  _VerificationState _state = _VerificationState.pending;
  bool _docPicked = false;

  static const _stateLabels = {
    _VerificationState.notRequired: 'غير مطلوب',
    _VerificationState.pending: 'قيد المراجعة',
    _VerificationState.accepted: 'مقبول',
    _VerificationState.rejected: 'مرفوض',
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
                    'بنطلب مستند واحد بس، وبياناتك مش بتتشارك مع أي جار.',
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
            const SectionHeader(title: 'ارفع مستندك'),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('بطاقة الرقم القومي أو رخصة القيادة', style: titleSm),
                  const SizedBox(height: 4),
                  Text(
                    'صورة واضحة للمستند من الأمام — دي نسخة تجريبية، مفيش رفع فعلي.',
                    style: caption,
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () => setState(() => _docPicked = true),
                      icon: const Icon(Icons.upload_file_outlined, size: 20),
                      label: Text(
                        'ارفع مستند (تجريبي)',
                        style: t(
                          15,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.orange,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  if (_docPicked) ...[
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
                            'تم اختيار مستند تجريبي: بطاقة الرقم القومي — لم يتم الرفع فعليًا',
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
    }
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
