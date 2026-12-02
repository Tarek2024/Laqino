import 'package:flutter/material.dart';
import '../theme.dart';

/// A page whose content is constrained to a phone-width column (max 480)
/// centered on wide screens. Used by all pushed detail pages.
class PageScaffold extends StatelessWidget {
  final Widget child;
  final Widget? floatingBottom;
  final Color background;
  const PageScaffold(
      {super.key,
      required this.child,
      this.floatingBottom,
      this.background = AppColors.bg});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          color: background,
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
      decoration: const BoxDecoration(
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
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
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
