import '../theme.dart';
import '../ui.dart';

/// شارة «من <اسم المنطقة>» على أي عنصر جاي من محافظة تانية (منطقة الأب) مش
/// من منطقة العميل. السيرفر بيبعت `out_of_region` + `region_name`؛ لو الحقل
/// مش موجود (نسخة سيرفر قديمة) الشارة ما تظهرش خالص.
///
/// الألوان من بالِت التطبيق (برتقالي بتدرّج شفاف) فبتشتغل في الفاتح والداكن.
class RegionBadge extends StatelessWidget {
  const RegionBadge({super.key, required this.name, this.compact = false});

  final String name;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return Container(
      key: const Key('out_of_region_badge'),
      padding: EdgeInsets.symmetric(
          horizontal: compact ? 6 : 8, vertical: compact ? 1 : 3),
      decoration: BoxDecoration(
        color: AppColors.orange.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.orange.withValues(alpha: 0.45)),
      ),
      child: Text(
        trArgs('من {0}', [name]),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t(compact ? 10 : 11,
            weight: FontWeight.w700, color: AppColors.orange),
      ),
    );
  }
}

/// الشارة جاهزة من صف السيرفر، أو null لو العنصر من منطقة العميل أو مفيش حقل.
Widget? outOfRegionBadge(Map row, {bool compact = false}) {
  final flag = row['out_of_region'];
  if (flag != true && flag != 1) return null;
  final name = pickName(row, 'region_name');
  if (name.isEmpty) return null;
  return RegionBadge(name: name, compact: compact);
}
