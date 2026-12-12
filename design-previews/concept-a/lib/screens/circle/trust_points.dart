import '../../ui.dart';
import '../../live.dart';
import '../../theme.dart';
import 'circle_live.dart';

/// شاشة نقاط الثقة — دائرة الجيران.
/// إجمالي النقاط مع سجل بالسبب والتاريخ والزيادة أو الخصم.
/// لابل اللقب في سلّم الألقاب.
/// النص المركّب «جار • لقبك الحالي» مش مفتاح قاموس، فلو اتبعت للـText كوحدة
/// واحدة «جار» بيفضل عربي في وضع en. بنترجم كل جزء لوحده قبل التركيب.
String trustTitleLabel(String title, bool isCurrent) =>
    tr(title) + (isCurrent ? ' • ${tr('لقبك الحالي')}' : '');

class TrustPointsScreen extends StatefulWidget {
  const TrustPointsScreen({super.key});
  @override
  State<TrustPointsScreen> createState() => _TrustPointsScreenState();
}

class _TrustPointsScreenState extends State<TrustPointsScreen> {
  int _total = 245;
  List<(String, String, int, bool)> _events = _log;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (live.active) {
      _total = 0;
      _events = [];
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final r = await live.client.circleTrust();
      final ev = ((r['events'] as List?) ?? const []).cast<Map>();
      final list = <(String, String, int, bool)>[];
      for (final e in ev) {
        final d = ((e['delta'] ?? 0) as num).toInt();
        final ts = e['created_at'];
        final dt = ts is int && ts > 0 ? DateTime.fromMillisecondsSinceEpoch(ts * 1000) : null;
        list.add(('${e['reason'] ?? ''}', dt == null ? '' : '${dt.day}/${dt.month}/${dt.year}', d.abs(), d >= 0));
      }
      if (mounted) setState(() { _total = ((r['total'] ?? 0) as num).toInt(); _events = list; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = circleErr(e));
    }
  }

  static const _log = [
    ('شاركت في حملة نظافة الحي', '28/11/2026', 30, true),
    ('ساعدت جار في توصيل طلب', '25/11/2026', 25, true),
    ('دعوت جار جديد انضم للدائرة', '22/11/2026', 20, true),
    ('أكملت طلب توصيل لجيران', '19/11/2026', 15, true),
    ('ألغيت طلب بعد تأكيده', '17/11/2026', 15, false),
    ('تأخرت في استلام طلب', '10/11/2026', 10, false),
  ];

  /// a11: سلّم الألقاب — (اللقب، النقاط المطلوبة، حد الدعوات).
  /// حد الدعوات من المواصفة: 2 / 5 / 10 / 10. عتبات ابن بلد وسَنَد
  /// ديمو (100 و200 نقطة) لأن المواصفة حددت عتبة جدع بس (30 نقطة).
  static const _titles = [
    ('جار', 0, 2),
    ('جدع', 30, 5),
    ('ابن بلد', 100, 10),
    ('سَنَد', 200, 10),
  ];

  /// لقب الرصيد الحالي (245 نقطة → سَنَد).
  String get _currentTitle {
    var title = _titles.first.$1;
    for (final t in _titles) {
      if (_total >= t.$2) title = t.$1;
    }
    return title;
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return AppDirectionality(child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: AppColors.card,
          title: Text(
            'نقاط الثقة',
            style: t(18, weight: FontWeight.w800, color: Colors.white),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Row(
              children: [
                const IconTile(
                  icon: Icons.emoji_events_outlined,
                  from: AppColors.orange,
                  to: AppColors.orangeDark,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('نقاط الثقة', style: titleSm),
                      const SizedBox(height: 2),
                      Text('نقاطك بتزيد بمساعدة جيرانك', style: caption),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: const LinearGradient(
                  colors: [AppColors.navy2, AppColors.navy],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'رصيدك الحالي',
                    style: t(
                      13,
                      weight: FontWeight.w700,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '$_total',
                        style: t(
                          36,
                          weight: FontWeight.w900,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'نقطة',
                        style: t(
                          16,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (live.active && _error != null) Text(_error!, style: t(12, color: Colors.white70)),
                  if (!live.active) Text(
                    'كسبت 320 نقطة • اتخصم 75 نقطة',
                    style: t(
                      12,
                      weight: FontWeight.w700,
                      color: Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'سلّم الألقاب'),
            const SizedBox(height: 4),
            Text(
              'بتترقى لجدع تلقائي عند 30 نقطة.',
              style: t(13,
                  weight: FontWeight.w700, color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            ..._titles.map(
              (row) {
                final isCurrent = row.$1 == _currentTitle;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: (isCurrent
                                    ? AppColors.orange
                                    : AppColors.navy)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.emoji_events_outlined,
                            color: isCurrent
                                ? AppColors.orange
                                : AppColors.navy,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(trustTitleLabel(row.$1, isCurrent),
                                  style: titleSm),
                              const SizedBox(height: 2),
                              Text(trArgs('من {0} نقطة', [row.$2]), style: caption),
                            ],
                          ),
                        ),
                        Text(
                          trArgs('{0} دعوات', [row.$3]),
                          style: t(13,
                              weight: FontWeight.w800,
                              color: AppColors.orange),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'سجل النقاط'),
            const SizedBox(height: 12),
            if (live.active && _events.isEmpty && _error == null)
              Text('مفيش حركة نقاط لسه', style: t(13, color: AppColors.muted)),
            ..._events.map(
              (e) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: (e.$4 ? AppColors.green : AppColors.red)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          e.$4
                              ? Icons.add_circle_outlined
                              : Icons.remove_circle_outlined,
                          color: e.$4 ? AppColors.green : AppColors.red,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e.$1, style: titleSm),
                            const SizedBox(height: 2),
                            Text(e.$2, style: caption),
                          ],
                        ),
                      ),
                      Text(
                        '${e.$4 ? '+' : '-'}${e.$3}',
                        style: t(
                          16,
                          weight: FontWeight.w900,
                          color: e.$4 ? AppColors.green : AppColors.red,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// شارة "تجريبي" — نفس نمط شارة الديمو المستخدمة في باقي الشاشات.
