import '../../ui.dart';
import '../../live.dart';
import '../../page.dart';
import 'new_request_live.dart';
import '../../theme.dart';

/// Circle a9 — new request (demo only, not wired in yet).
/// Demo data inline; no API calls. The image is a local placeholder
/// (no upload, no network). The rules + penalties alert is shown
/// before publishing, not after.
const _categories = ['تسوق', 'مشوار', 'أدوات', 'تصليح', 'تانية'];

class NewCircleRequestPage extends StatefulWidget {
  const NewCircleRequestPage({super.key});

  @override
  State<NewCircleRequestPage> createState() => _NewCircleRequestPageState();
}

class _NewCircleRequestPageState extends State<NewCircleRequestPage> {
  final _titleCtl = TextEditingController();
  final _detailsCtl = TextEditingController();
  String _category = 'تسوق';
  bool _imageAdded = false;
  bool _published = false;

  @override
  void dispose() {
    _titleCtl.dispose();
    _detailsCtl.dispose();
    super.dispose();
  }

  void _publish() {
    if (_titleCtl.text.trim().isEmpty) {
      showAppSnack(context, 'اكتب عنوان للطلب الأول');
      return;
    }
    setState(() => _published = true);
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    if (live.active) return const NewCircleRequestLive();
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'طلب جديد',
            subtitle: 'اطلب من جيرانك في الدايرة',
            action: null,
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_published) ...[
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outlined,
                            color: AppColors.green),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('طلبك اتنشر — جيرانك هيردوا عليك.',
                              style: titleSm),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const SectionHeader(title: 'عنوان الطلب'),
                const SizedBox(height: 12),
                _field(_titleCtl, 'مثال: محتاج شنيور ليوم واحد'),
                const SizedBox(height: 16),
                const SectionHeader(title: 'التفاصيل'),
                const SizedBox(height: 12),
                _field(_detailsCtl, 'اشرح اللي محتاجه بالتفصيل...',
                    maxLines: 4),
                const SizedBox(height: 16),
                const SectionHeader(title: 'النوع'),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final c in _categories) _chip(c),
                  ],
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'صورة (اختياري)'),
                const SizedBox(height: 12),
                if (_imageAdded)
                  Stack(
                    children: [
                      WarmVisual(
                        seed: 'circle-req',
                        icon: Icons.handyman_outlined,
                        height: 160,
                        width: double.infinity,
                      ),
                      Positioned(
                        left: 8,
                        top: 8,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => setState(() => _imageAdded = false),
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.card,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text('إزالة',
                                  style: t(12,
                                      weight: FontWeight.w800,
                                      color: AppColors.red)),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                else
                  AppCard(
                    onTap: () => setState(() => _imageAdded = true),
                    child: Row(
                      children: [
                        const Icon(Icons.add_a_photo_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('ضيف صورة للطلب',
                              style: t(14, weight: FontWeight.w700)),
                        ),
                        Text('اختياري', style: caption),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.amber.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: AppColors.amber.withValues(alpha: 0.5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.warning_amber_outlined,
                              color: Color(0xFFB45309)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text('القواعد قبل النشر', style: titleSm),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'الطلب الصغير بس (أقل من 500 ج)، الدفع كاش عند الاستلام، وممنوع الأدوية والفلوس.',
                        style: t(13, color: AppColors.ink),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'المخالفة بتخصم من نقاط الثقة، وتكرارها بيوقف حسابك في الدايرة.',
                        style: t(13, color: AppColors.ink),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'طلب واحد في اليوم — تقدر تنشر طلب واحد بس كل يوم.',
                        style: t(13,
                            weight: FontWeight.w800,
                            color: AppColors.ink),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                OrangeButton(
                  label: _published ? 'اتنشر' : 'انشر الطلب',
                  icon: Icons.send_outlined,
                  onTap: _published ? null : _publish,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController ctl, String hint, {int maxLines = 1}) {
    return TextField(
      controller: ctl,
      maxLines: maxLines,
      decoration: InputDecoration(
        hintText: tr(hint),
        hintStyle: t(14, color: AppColors.muted),
        filled: true,
        fillColor: AppColors.card,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.line)),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.line)),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.orange)),
      ),
    );
  }

  Widget _chip(String label) {
    final selected = _category == label;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _category = label),
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.navy : AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: selected ? AppColors.navy : AppColors.line),
          ),
          child: Text(label,
              style: t(13,
                  weight: FontWeight.w800,
                  color: selected ? Colors.white : AppColors.ink)),
        ),
      ),
    );
  }
}
