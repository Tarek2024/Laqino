import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data.dart';
import '../theme.dart';
import '../widgets.dart';

class PharmacyTab extends StatelessWidget {
  const PharmacyTab({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text('الصيدلية والرعاية',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: SearchBarFake(hint: 'ابحث عن دواء أو صيدلية...'),
        ),
        _prescriptionCard(context),
        _whatsappCard(),
        const SectionHeader('دكاترة متاحين دلوقتي', action: 'كل الدكاترة'),
        ...doctors.map((d) => _doctorCard(context, d)),
        const SectionHeader('صيدليات قريبة'),
        _pharmacyRow(),
      ],
    );
  }

  Widget _prescriptionCard(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.orange,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ابعت الروشتة',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w900)),
                  SizedBox(height: 6),
                  Text('صوّر الروشتة وهنجهز لك الدواء ونوصله لباب البيت',
                      style: TextStyle(
                          color: Colors.white, fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            ElevatedButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('ارفع صورة الروشتة من الكاميرا أو المعرض',
                        textAlign: TextAlign.center),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              icon: const Icon(Icons.camera_alt_outlined, size: 18),
              label: const Text('ارفع صورة'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppColors.orange,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _whatsappCard() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: InkWell(
        onTap: () async {
          final uri =
              Uri.parse('https://wa.me/$whatsappNumber?text=مرحبا، محتاج مساعدة في طلب دواء');
          if (await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: AppTheme.cardDecoration,
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.whatsapp,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(Icons.chat_outlined,
                    color: Colors.white, size: 24),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('دعم واتساب',
                        style: TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w800)),
                    SizedBox(height: 3),
                    Text('اسأل الصيدلي عن أي دواء — رد سريع',
                        style: TextStyle(
                            color: AppColors.muted, fontSize: 12.5)),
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

  Widget _doctorCard(BuildContext context, Doctor d) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.cardDecoration,
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: NetImage(d.img, width: 64, height: 64),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(d.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 15)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: d.online
                              ? const Color(0xFFE6F7ED)
                              : const Color(0xFFF1F3F5),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(d.online ? 'متاح' : 'مشغول',
                            style: TextStyle(
                                color: d.online
                                    ? AppColors.green
                                    : AppColors.muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(d.spec,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      RatingChip(d.rating),
                      const SizedBox(width: 10),
                      Text('كشف ${d.price} ج.م',
                          style: const TextStyle(
                              color: AppColors.orange,
                              fontWeight: FontWeight.w800,
                              fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pharmacyRow() {
    final items = [
      ('صيدلية الشفاء', '2.1 كم • مفتوحة', u('1587854692152-cbe660dbde88')),
      ('صيدلية النور', '3.4 كم • مفتوحة', u('1576671081837-49000212a370')),
      ('صيدلية الحياة', '4.0 كم • 24 ساعة', u('1584308666744-24d5c474f2ae')),
    ];
    return SizedBox(
      height: 150,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final (name, meta, img) = items[i];
          return Container(
            width: 190,
            margin: const EdgeInsetsDirectional.only(end: 12),
            decoration: AppTheme.cardDecoration,
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NetImage(img, height: 82, width: double.infinity),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 13.5)),
                      const SizedBox(height: 2),
                      Text(meta,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 11.5)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
