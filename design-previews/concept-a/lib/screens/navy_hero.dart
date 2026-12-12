import '../i18n.dart';
import '../ui.dart';
import '../live.dart';
import '../theme.dart';
import 'region.dart';

/// a19 navy hero used by the health tab and the market hub: avatar with
/// the first letter of the name + greeting, bell, region pill, then a
/// title and a one-line subtitle (spec: gradient 160deg 12285A -> 0C1A30,
/// bottom radius 26, padding 14/16/24).
class NavyHero extends StatelessWidget {
  final String title;
  final String subtitle;
  final double titleSize;
  final VoidCallback? onBell;
  final VoidCallback? onUnauthorized;
  final double bottomPad;
  const NavyHero({
    super.key,
    required this.title,
    required this.subtitle,
    this.titleSize = 19,
    this.onBell,
    this.onUnauthorized,
    this.bottomPad = 24,
  });

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return Container(
      padding: EdgeInsets.fromLTRB(16, 14 + (top > 0 ? top : 24), 16, bottomPad),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment(0.34, -1),
          end: Alignment(-0.34, 1),
          colors: [AppColors.navy2, AppColors.navy],
        ),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
        // الدارك: الخلفية غامقة زي الكارت النيفي فبيضيع حرفه، فبنرسم له حافة خفيفة.
        border: AppColors.isDark ? Border.all(color: AppColors.line) : null,
      ),
      child: ListenableBuilder(
        listenable: live,
        builder: (ctx, __) {
          AppLangScope.of(ctx);
          // اسم حقيقي للحساب بس — الزائر ميشوفش اسم وهمي (قرار المالك 8 ديسمبر).
          final name = live.active ? (live.userName ?? '') : '';
          // حرف الأفاتار: اسم عربي في واجهة إنجليزية بيرسم أيقونة بدل حرف عربي.
          final initial = name.isEmpty
              ? (AppSettings.instance.isArabic ? 'ل' : 'M')
              : avatarInitialOrNull(name);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                      color: AppColors.orange, shape: BoxShape.circle),
                  child: initial == null
                      ? const Icon(Icons.person_outline,
                          size: 22, color: Colors.white)
                      : Text(initial,
                          style: t(17,
                              weight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('صباح الخير',
                        style: t(12.5, color: const Color(0xFFC7D2E6))),
                    Text(name.isEmpty ? 'أهلاً بك' : name,
                        style: t(16, weight: FontWeight.w800, color: Colors.white)),
                  ],
                ),
                const Spacer(),
                // الجرس + شارة عدد الإشعارات غير المقروءة (بتتحدث من live).
                ValueListenableBuilder<int>(
                  valueListenable: live.notifUnread,
                  builder: (_, unread, __) => Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Material(
                        color: AppColors.card.withValues(alpha: .12),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: onBell,
                          child: const SizedBox(
                            width: 40,
                            height: 40,
                            child: Icon(Icons.notifications_none_outlined,
                                color: Colors.white, size: 19),
                          ),
                        ),
                      ),
                      if (unread > 0)
                        PositionedDirectional(
                          top: -2,
                          end: -2,
                          child: Container(
                            constraints: const BoxConstraints(
                                minWidth: 18, minHeight: 18),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 4),
                            decoration: BoxDecoration(
                              color: AppColors.orange,
                              borderRadius: BorderRadius.circular(99),
                              border:
                                  Border.all(color: AppColors.heading, width: 1.5),
                            ),
                            alignment: Alignment.center,
                            child: Text(unread > 9 ? '9+' : '$unread',
                                style: t(10,
                                    weight: FontWeight.w800,
                                    color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
              ]),
              const SizedBox(height: 13),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Material(
                  color: AppColors.card.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(99),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => RegionScreen(
                              changeMode: true,
                              onSaved: () => Navigator.of(context).maybePop(),
                              onUnauthorized: () {
                                Navigator.of(context).maybePop();
                                onUnauthorized?.call();
                              },
                            ))),
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.location_on_outlined,
                            size: 13, color: Color(0xFFFFB020)),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(live.regionDisplay,
                              overflow: TextOverflow.ellipsis,
                              style: t(12,
                                  weight: FontWeight.w700, color: Colors.white)),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              Text(title,
                  style: t(titleSize,
                      weight: FontWeight.w800, color: Colors.white, height: 1.5)),
              const SizedBox(height: 6),
              Text(subtitle,
                  style: t(12.5, color: const Color(0xFFC7D2E6), height: 1.65)),
            ],
          );
        },
      ),
    );
  }
}
