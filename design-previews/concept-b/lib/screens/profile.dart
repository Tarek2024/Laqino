import 'package:flutter/material.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';
import 'notifications.dart';
import 'tracking.dart';

class ProfileTab extends StatelessWidget {
  final VoidCallback onLogout;
  const ProfileTab({super.key, required this.onLogout});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          decoration: const BoxDecoration(
            color: AppColors.cream,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(24)),
          ),
          child: Row(
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.orange,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Center(
                    child: Text('م',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 32,
                            fontWeight: FontWeight.w900))),
              ),
              const SizedBox(width: 16),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(userName,
                        style: TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w900)),
                    SizedBox(height: 4),
                    Text(userPhone,
                        style: TextStyle(
                            color: AppColors.muted, fontSize: 13)),
                    SizedBox(height: 6),
                    _RoleBadge(),
                  ],
                ),
              ),
              IconButton(
                onPressed: () {},
                icon: const Icon(Icons.edit_outlined),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              _stat('48', 'طلب'),
              _stat('4.9', 'تقييمك'),
              _stat('320', 'نقطة'),
            ],
          ),
        ),
        const SectionHeader('طلباتي'),
        _tile(context, Icons.receipt_long_outlined, 'طلباتي السابقة',
            '12 طلب', () {}),
        _tile(context, Icons.delivery_dining_outlined, 'تتبع طلب حالي',
            'طلب #4821 في الطريق', () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const TrackingScreen()));
        }),
        _tile(context, Icons.notifications_outlined, 'الإشعارات',
            '3 غير مقروءة', () {
          Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const NotificationsScreen()));
        }),
        const SectionHeader('حسابي'),
        _tile(context, Icons.location_on_outlined, 'عناويني',
            'البيت • الشغل', () {}),
        _tile(context, Icons.payment_outlined, 'طرق الدفع',
            'كاش • فيزا • محفظة', () {}),
        _tile(context, Icons.favorite_outline, 'المفضلة',
            '8 مطاعم ومنتجات', () {}),
        _tile(context, Icons.support_agent_outlined, 'الدعم والمساعدة',
            'واتساب • 24 ساعة', () {}),
        _tile(context, Icons.settings_outlined, 'الإعدادات', '', () {}),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          child: OutlinedButton.icon(
            onPressed: onLogout,
            icon: const Icon(Icons.logout, color: AppColors.red),
            label: const Text('تسجيل الخروج',
                style: TextStyle(color: AppColors.red)),
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: Color(0xFFF6D5D5)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stat(String value, String label) => Expanded(
        child: Container(
          margin: const EdgeInsetsDirectional.only(end: 8),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: AppTheme.cardDecoration,
          child: Column(
            children: [
              Text(value,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 2),
              Text(label,
                  style: const TextStyle(
                      color: AppColors.muted, fontSize: 12)),
            ],
          ),
        ),
      );

  Widget _tile(BuildContext context, IconData icon, String title,
      String sub, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: AppTheme.cardDecoration,
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.cream,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: AppColors.orange, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14.5)),
                    if (sub.isNotEmpty)
                      Text(sub,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_left, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleBadge extends StatelessWidget {
  const _RoleBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.verified_outlined,
              size: 13, color: AppColors.orange),
          SizedBox(width: 4),
          Text('عميل موثّق',
              style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.orange)),
        ],
      ),
    );
  }
}
