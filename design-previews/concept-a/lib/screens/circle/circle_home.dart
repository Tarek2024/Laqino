import 'package:flutter/material.dart';
import '../../page.dart';
import '../../theme.dart';
import 'invite.dart';
import 'members.dart';
import 'new_request.dart';
import 'penalties.dart';
import 'request_detail.dart';
import 'trust_points.dart';
import 'verification.dart';

/// Circle a9 — circle home (demo only, not wired in yet).
/// Demo data inline; no API calls. Trust points live in the header.

class _DemoRequest {
  final String title;
  final String neighbour;
  final String category;
  final int price;
  final String time;
  final String status;
  const _DemoRequest({
    required this.title,
    required this.neighbour,
    required this.category,
    required this.price,
    required this.time,
    required this.status,
  });
}

const _demoRequests = [
  _DemoRequest(
    title: 'محتاج شنيور ليوم واحد',
    neighbour: 'جدع 215',
    category: 'أدوات',
    price: 20,
    time: 'من ساعة',
    status: 'جديد',
  ),
  _DemoRequest(
    title: 'عايز حد يجيب لي دوا من الصيدلية',
    neighbour: 'جدعة 482',
    category: 'مشوار',
    price: 15,
    time: 'من ساعتين',
    status: 'جاري',
  ),
  _DemoRequest(
    title: 'كرسي خشب عايز تصليح',
    neighbour: 'ابن بلد 107',
    category: 'تصليح',
    price: 50,
    time: 'من 3 ساعات',
    status: 'جديد',
  ),
  _DemoRequest(
    title: 'عايز كيلو طماطم وبصل من السوق',
    neighbour: 'جدعة 350',
    category: 'تسوق',
    price: 30,
    time: 'من 5 ساعات',
    status: 'تم',
  ),
];

class _DemoNews {
  final String title;
  final String text;
  final String time;
  const _DemoNews(
      {required this.title, required this.text, required this.time});
}

const _demoNews = [
  _DemoNews(
    title: 'تطعيمات مجانية في الوحدة الصحية',
    text:
        'الوحدة الصحية بتعمل تطعيمات مجانية للأطفال يوم الخميس من 9 ص لـ 1 م.',
    time: 'من ساعة',
  ),
  _DemoNews(
    title: 'قطع مياه متوقع بكرة',
    text: 'هيتقطع المياه بكرة من 10 ص لـ 2 م بسبب صيانة في الشبكة.',
    time: 'من 3 ساعات',
  ),
  _DemoNews(
    title: 'سوق الجمعة هيتنقل',
    text:
        'سوق الجمعة هيتنقل للساحة اللي جنب المسجد ابتداءً من الأسبوع الجاي.',
    time: 'من 6 ساعات',
  ),
];

class CircleHomePage extends StatefulWidget {
  const CircleHomePage({super.key});

  @override
  State<CircleHomePage> createState() => _CircleHomePageState();
}

class _CircleHomePageState extends State<CircleHomePage> {
  int _tab = 0; // 0 = requests, 1 = news

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'الدايرة',
            subtitle: 'مركز الرياض — كفر الشيخ',
            action: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatPill(
                    icon: Icons.shield_outlined,
                    value: '120',
                    color: AppColors.green),
                SizedBox(width: 8),
                DemoBadge(),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppCard(
                  child: Row(
                    children: [
                      const Icon(Icons.verified_user_outlined,
                          color: AppColors.green),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('مستواك: جدع — 120 نقطة ثقة',
                                style: titleSm),
                            const SizedBox(height: 2),
                            Text(
                                'النقاط بتزيد لما تساعد جيرانك وتكمل طلباتك.',
                                style: t(12, color: AppColors.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: TonalButton(
                    label: 'كود دعوة',
                    icon: Icons.group_add_outlined,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const CircleInvitePage()),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'أقسام الدايرة'),
                const SizedBox(height: 12),
                _circleRow(
                  Icons.group_outlined,
                  'أعضاء الدايرة',
                  'شوف مين في دايرتك وادعُ جيران جدد',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const MembersScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.gavel_outlined,
                  'الجزاءات',
                  'عقوباتك وحقك في الاعتراض',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const PenaltiesScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.emoji_events_outlined,
                  'نقاط الثقة',
                  'رصيدك وسجل النقاط',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const TrustPointsScreen())),
                ),
                const SizedBox(height: 10),
                _circleRow(
                  Icons.verified_user_outlined,
                  'التوثيق',
                  'أكّد إنك جار حقيقي في منطقتك',
                  () => Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const VerificationScreen())),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                        child: _tabButton(
                            0, 'طلبات الجيران', Icons.handshake_outlined)),
                    const SizedBox(width: 8),
                    Expanded(
                        child: _tabButton(
                            1, 'أخبار المنطقة', Icons.newspaper_outlined)),
                  ],
                ),
                const SizedBox(height: 16),
                if (_tab == 0) ...[
                  OrangeButton(
                    label: 'طلب جديد',
                    icon: Icons.add_outlined,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                          builder: (_) => const NewCircleRequestPage()),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const SectionHeader(title: 'طلبات الجيران'),
                  const SizedBox(height: 12),
                  for (final r in _demoRequests) ...[
                    _requestCard(r),
                    const SizedBox(height: 10),
                  ],
                ] else ...[
                  const SectionHeader(title: 'أخبار المنطقة'),
                  const SizedBox(height: 12),
                  for (final n in _demoNews) ...[
                    _newsCard(n),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabButton(int index, String label, IconData icon) {
    final selected = _tab == index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 46,
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.orange : AppColors.line),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 18,
                  color: selected ? Colors.white : AppColors.muted),
              const SizedBox(width: 6),
              Text(label,
                  style: t(13,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink)),
            ],
          ),
        ),
      ),
    );
  }

  // asm2 — entry row to one of the a10 circle screens.
  Widget _circleRow(
      IconData icon, String title, String subtitle, VoidCallback onTap) {
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          IconTile(
            icon: icon,
            from: AppColors.navy2,
            to: AppColors.navy,
            size: 48,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleSm),
                const SizedBox(height: 2),
                Text(subtitle, style: t(12, color: AppColors.muted)),
              ],
            ),
          ),
          const Icon(Icons.chevron_left_outlined, color: AppColors.muted),
        ],
      ),
    );
  }

  Widget _requestCard(_DemoRequest r) {
    // Demo note: every card opens the same demo detail screen (the
    // detail page shows the first demo request's data).
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => const CircleRequestDetailPage())),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.title, style: titleSm)),
              _statusChip(r.status),
            ],
          ),
          const SizedBox(height: 6),
          Text('${r.neighbour} • ${r.category} • ${r.time}',
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 8),
          priceText(r.price),
        ],
      ),
    );
  }

  Widget _newsCard(_DemoNews n) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(n.title, style: titleSm),
          const SizedBox(height: 4),
          Text(n.text, style: t(13, color: AppColors.muted)),
          const SizedBox(height: 6),
          Text(n.time, style: caption),
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final color = status == 'جديد'
        ? AppColors.orange
        : status == 'جاري'
            ? const Color(0xFFB45309)
            : AppColors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(status,
          style: t(11, weight: FontWeight.w800, color: color)),
    );
  }
}
