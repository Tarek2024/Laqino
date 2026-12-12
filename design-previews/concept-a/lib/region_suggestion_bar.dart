import 'live.dart';
import 'theme.dart';
import 'ui.dart';

/// شريط اقتراح المنطقة: الـGPS شاف إن العميل مستقر في منطقة تانية (3 دقايق
/// على الأقل) — بنقوله بالراحة ونسبه يختار. مفيش تحويل تلقائي: التحويل بيحصل
/// بس لما يضغط، وبيتحفظ.
class RegionSuggestionBar extends StatelessWidget {
  const RegionSuggestionBar({super.key, required this.suggested});

  final String suggested;

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final current = live.activeRegion?.localizedName ?? '';
    return Material(
      key: const Key('region_suggestion_banner'),
      color: AppColors.orange,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
            children: [
              const Icon(Icons.location_on_outlined,
                  color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trArgs('انت في {0}، شغالين على {1}', [suggested, current]),
                  key: const Key('region_suggestion_text'),
                  style: t(12, weight: FontWeight.w700, color: Colors.white),
                ),
              ),
              TextButton(
                key: const Key('region_suggestion_apply'),
                onPressed: () => live.applyRegionSuggestion(),
                child: Text(trArgs('حوّلني لـ{0}', [suggested]),
                    style: t(12, weight: FontWeight.w800, color: Colors.white)),
              ),
              TextButton(
                key: const Key('region_suggestion_dismiss'),
                onPressed: () => live.dismissRegionSuggestion(),
                child: Text(trArgs('ابقَ على {0}', [current]),
                    style: t(12, weight: FontWeight.w700, color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// بعد ما العميل يحوّل المنطقة باقتراح الـGPS: زرار واحد يرجّعه للمنطقة
/// اللي كان فيها قبل التحويل.
class RegionRevertBar extends StatelessWidget {
  const RegionRevertBar({super.key, required this.previous});

  final String previous;

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return Material(
      key: const Key('region_revert_banner'),
      color: AppColors.navy2,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
          child: Row(
            children: [
              const Icon(Icons.undo, color: Colors.white, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(trArgs('شغالين على {0}', [previous]),
                    key: const Key('region_revert_text'),
                    style: t(11, weight: FontWeight.w600, color: Colors.white)),
              ),
              TextButton(
                key: const Key('region_revert_apply'),
                onPressed: () => live.revertRegion(),
                child: Text(trArgs('رجّعني لـ{0}', [previous]),
                    style: t(12, weight: FontWeight.w800, color: Colors.white)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
