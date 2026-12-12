import '../../ui.dart';
import '../../live.dart';
import '../../theme.dart';
import 'circle_live.dart';

/// شاشة العقوبات والاستئناف — دائرة الجيران.
/// قائمة العقوبات، ونموذج تقديم استئناف مع حالة الاستئناف بعد الإرسال.
class PenaltiesScreen extends StatefulWidget {
  const PenaltiesScreen({super.key});

  @override
  State<PenaltiesScreen> createState() => _PenaltiesScreenState();
}

class _PenaltiesScreenState extends State<PenaltiesScreen> {
  final _appealController = TextEditingController();
  bool _appealSent = false;
  String _appealError = '';

  static const _penalties = [
    ('إلغاء طلب بعد تأكيده', '20/11/2026', 'سارية', 'خصم 15 نقطة'),
    ('تأخر في استلام طلب', '12/11/2026', 'منتهية', 'خصم 10 نقاط'),
    ('بلاغ غير صحيح عن جار', '02/11/2026', 'قيد الاستئناف', 'خصم 5 نقاط'),
  ];

  List<Map> _liveRows = [];
  List<Map> _appeals = [];
  /// «إبلاغاتي»: GET /community/reports/mine (circleReports).
  List<Map> _reports = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    if (live.active) _load();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.circlePenalties();
      List<Map> ap = const [];
      try { ap = (await live.client.circleAppeals()).cast<Map>(); } catch (_) {}
      List<Map> rp = const [];
      try { rp = (await live.client.circleReports()).cast<Map>(); } catch (_) {}
      if (mounted) setState(() { _liveRows = r.cast<Map>(); _appeals = ap; _reports = rp; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = circleErr(e));
    }
  }

  Map? get _appealable {
    for (final p in _liveRows) {
      if (p['appealable'] == true) return p;
    }
    return null;
  }

  List<(String, String, String, String)> get _rows {
    if (!live.active) return _penalties;
    return [
      for (final p in _liveRows)
        (
          '${p['reason'] ?? p['kind']}',
          circleAgo(p['created_at']),
          p['appealed'] == true ? 'قيد الاستئناف' : (p['status'] == 'active' ? 'سارية' : 'منتهية'),
          trArgs('{0} يوم', [p['days'] ?? 0]),
        )
    ];
  }

  Future<void> _sendLive() async {
    final p = _appealable;
    if (p == null) {
      setState(() => _appealError = 'مفيش عقوبة تقدر تستأنف عليها دلوقتي.');
      return;
    }
    final r = await circleRun(context, () => live.client.circleAppeal(p['id'] as int, _appealController.text.trim()));
    if (!mounted) return;
    if (r != null) {
      setState(() { _appealError = ''; _appealSent = true; });
      _load();
    }
  }

  @override
  void dispose() {
    _appealController.dispose();
    super.dispose();
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'سارية':
        return AppColors.red;
      case 'قيد الاستئناف':
        return AppColors.amber;
      default:
        return AppColors.green;
    }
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
            'العقوبات والاستئناف',
            style: t(18, weight: FontWeight.w800, color: Colors.white),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Row(
              children: [
                const IconTile(
                  icon: Icons.gavel_outlined,
                  from: AppColors.navy2,
                  to: AppColors.navy,
                  size: 56,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('العقوبات والاستئناف', style: titleSm),
                      const SizedBox(height: 2),
                      Text('عقوبات دائرتك وحقك في الاعتراض', style: caption),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const SectionHeader(title: 'العقوبات'),
            const SizedBox(height: 12),
            if (live.active && _error != null) Text(_error!, style: t(13, color: AppColors.muted)),
            if (live.active && _rows.isEmpty && _error == null) Text('مفيش عقوبات عليك', key: const Key('circle_no_pen'), style: t(13, color: AppColors.muted)),
            if (live.active && _appeals.isNotEmpty) ...[
              Text('تظلماتي', style: titleSm),
              const SizedBox(height: 6),
              for (final a in _appeals)
                Padding(
                  key: const Key('circle_appeal_row'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    child: Text(
                      '${tr(const {'open': 'قيد النظر', 'pending': 'قيد النظر', 'accepted': 'اتقبل', 'rejected': 'اترفض'}['${a['status']}'] ?? '${a['status']}')}'
                      '${'${a['decision_reason'] ?? ''}'.isNotEmpty ? ' — ${a['decision_reason']}' : ''}'
                      ' — ${circleAgo(a['created_at'])}',
                      style: caption,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
            ],
            if (live.active) ...[
              Text('إبلاغاتي', style: titleSm, key: const Key('circle_my_reports_title')),
              const SizedBox(height: 6),
              if (_reports.isEmpty)
                Text('ما بلّغتش عن حاجة لسه.',
                    key: const Key('circle_my_reports_empty'),
                    style: t(13, color: AppColors.muted))
              else
                for (final r in _reports)
                  Padding(
                    key: Key('circle_my_report_${r['id']}'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: AppCard(
                      child: Text(
                        '${tr(const {'fraud': 'نصب أو احتيال', 'harassment': 'مضايقة', 'fake_request': 'طلب وهمي', 'off_app_deal': 'اتفاق بره التطبيق', 'unsafe': 'غير آمن', 'medical': 'طلب طبي مخالف', 'other': 'سبب آخر'}['${r['reason']}'] ?? '${r['reason']}')}'
                        '${'${r['body'] ?? ''}'.isNotEmpty ? ' — ${r['body']}' : ''}'
                        ' — ${tr(const {'open': 'قيد المراجعة', 'resolved': 'اتحل', 'rejected': 'اترفض'}['${r['status']}'] ?? '${r['status']}')}'
                        ' — ${circleAgo(r['created_at'])}',
                        style: caption,
                      ),
                    ),
                  ),
              const SizedBox(height: 12),
            ],
            ..._rows.map(
              (p) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(p.$1, style: titleSm)),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _statusColor(p.$3).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              p.$3,
                              style: t(
                                11,
                                weight: FontWeight.w800,
                                color: _statusColor(p.$3),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text('${p.$2} • ${tr(p.$4)}', style: caption),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const SectionHeader(title: 'قدّم استئناف'),
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('اكتب سبب اعتراضك على العقوبة', style: titleSm),
                  const SizedBox(height: 4),
                  Text(
                    'فريق لاقينو بيراجع الاستئناف خلال 3 أيام.',
                    style: caption,
                  ),
                  const SizedBox(height: 6),
                  // a11: نافذة اعتراض 48 ساعة مع الوقت المتبقي.
                  Text(
                    'نافذة الاعتراض 48 ساعة — متبقي 32 ساعة.',
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.orange),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _appealController,
                    maxLines: 4,
                    enabled: !_appealSent,
                    style: t(14),
                    decoration: InputDecoration(
                      hintText: tr('مثال: ألغيت الطلب لأن المحل كان مغلق...'),
                      hintStyle: t(13, color: AppColors.muted),
                      filled: true,
                      fillColor: AppColors.bg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppColors.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: AppColors.line),
                      ),
                    ),
                  ),
                  if (_appealError.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      _appealError,
                      style: t(
                        12,
                        weight: FontWeight.w700,
                        color: AppColors.red,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 52,
                    width: double.infinity,
                    child: FilledButton(
                      // a11: الاستئناف مرة واحدة بس — بعدها الزرار يتقفل.
                      onPressed: _appealSent
                          ? null
                          : () {
                              if (_appealController.text.trim().isEmpty) {
                                setState(
                                  () => _appealError =
                                      'اكتب سبب الاستئناف الأول.',
                                );
                                return;
                              }
                              if (live.active) {
                                _sendLive();
                                return;
                              }
                              setState(() {
                                _appealError = '';
                                _appealSent = true;
                              });
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.orange,
                        foregroundColor: AppColors.card,
                        disabledBackgroundColor: AppColors.muted,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        _appealSent ? 'تم إرسال الاستئناف' : 'قدّم استئناف',
                        style: t(
                          15,
                          weight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (_appealSent) ...[
                    const SizedBox(height: 8),
                    Text(
                      'قدمت استئناف مرة واحدة — مش هينفع تقدم تاني على نفس العقوبة.',
                      style: t(12,
                          weight: FontWeight.w700, color: AppColors.muted),
                    ),
                  ],
                  if (_appealSent) ...[
                    const SizedBox(height: 12),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Icon(
                                Icons.check_circle_outlined,
                                color: AppColors.green,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'تم إرسال الاستئناف',
                                style: t(
                                  13,
                                  weight: FontWeight.w800,
                                  color: AppColors.green,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'الحالة: قيد المراجعة • أُرسل في 03/12/2026.',
                            style: t(14),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// شارة "تجريبي" — نفس نمط شارة الديمو المستخدمة في باقي الشاشات.
