import './ui.dart';
import '../theme.dart';

/// A page whose content is constrained to a phone-width column (max 480)
/// centered on wide screens. Used by all pushed detail pages.
class PageScaffold extends StatelessWidget {
  final Widget child;
  final Widget? floatingBottom;
  final Color? background;
  PageScaffold(
      {super.key,
      required this.child,
      this.floatingBottom,
      this.background});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          color: background ?? AppColors.bg,
          child: Stack(
            children: [
              child,
              if (floatingBottom != null)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: floatingBottom!,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Navy header used on pushed pages: back button + title + optional action.
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? action;
  const PageHeader({super.key, required this.title, this.subtitle, this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 18),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(24),
          bottomRight: Radius.circular(24),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_outlined, size: 20),
                color: Colors.white,
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.card.withValues(alpha: 0.12),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: t(20, weight: FontWeight.w800, color: Colors.white)),
              ),
              if (action != null) action!,
            ],
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!,
                style: t(13, weight: FontWeight.w600, color: Colors.white70)),
          ],
        ],
      ),
    );
  }
}

/// زر رجوع غامق بسهم أبيض — نفس زر صفحة المنتج (دايرة/مربع غامق + ظل) عشان
/// يبان على أي خلفية، والصفحات اللي هيدرها كحلي تاخده كـleading.
class DarkBackButton extends StatelessWidget {
  const DarkBackButton({super.key});

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return IconButton(
      // arrow_back_outlined بيتقلب لوحده في RTL (matchTextDirection)،
      // فسهم الرجوع بيشاور صح في العربي والإنجليزي من غير شرط لغة.
      icon: const Icon(Icons.arrow_back_outlined),
      color: Colors.white,
      tooltip: tr('رجوع'),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.6),
        elevation: 3,
        shadowColor: Colors.black54,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () => Navigator.of(context).maybePop(),
    );
  }
}
