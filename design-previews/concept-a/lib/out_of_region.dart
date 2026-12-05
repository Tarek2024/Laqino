import 'package:laqino_api/laqino_api.dart' as api;

import 'live.dart';
import 'theme.dart';
import 'i18n.dart';
import 'ui.dart';

/// رد السيرفر OUT_OF_REGION (403): العميل بيحاول يطلب من محل في منطقة تانية.
/// الرد فيه نص عربي جاهز + shop_region_name + shop_region_id.
///
/// بنعرض النص في حوار واضح، وفيه زرار بيحوّل منطقة العميل لمنطقة المحل بنفس
/// مسار التحويل (resolve + saveRegion) عشان يقدر يكمّل. بيرجّع true لو
/// المنطقة اتحولت.
Future<bool> showOutOfRegionDialog(BuildContext context, Object error) async {
  if (error is! api.ApiError) return false;
  // العقد: code = OUT_OF_REGION (403). بنمسك الكود الأول زي ما المستند بيقول،
  // والـ403 لوحده احتياطي.
  final byCode = error.code == 'OUT_OF_REGION';
  if (!byCode && error.status != 403) return false;
  final d = error.data;
  if (d == null) return false;
  final name = '${d['shop_region_name'] ?? ''}'.trim();
  final rawId = d['shop_region_id'];
  final id = rawId is num ? rawId.toInt() : int.tryParse('$rawId');
  if (name.isEmpty || id == null) return false;

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('out_of_region_dialog'),
      title: Text(tr('المحل في منطقة تانية')),
      // العربي: نص السيرفر زي ما هو. الإنجليزي: جملة مركّبة من اسم منطقة
      // المحل (shop_region_name، واللي السيرفر بيبعته إنجليزي كمان) — مفيش
      // نص عربي ثابت في واجهة إنجليزية.
      content: Text(AppSettings.instance.isArabic
          ? error.message
          : trArgs('المحل في {0}. حوّل منطقتك عشان تطلب منه.', [name])),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('إلغاء'))),
        FilledButton(
          key: const Key('out_of_region_switch'),
          onPressed: () => Navigator.pop(ctx, true),
          style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
          child: Text(trArgs('حوّل منطقتي لـ{0}', [name])),
        ),
      ],
    ),
  );
  if (ok != true) return false;

  final region = await live.lookupRegion(id);
  if (region == null) return false;
  await live.saveRegion(region);
  return true;
}
