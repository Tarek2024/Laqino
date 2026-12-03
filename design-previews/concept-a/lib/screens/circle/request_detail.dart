import 'package:flutter/material.dart';
import '../../page.dart';
import '../../theme.dart';
import '../../live.dart';
import 'delivery_code.dart';
import 'request_detail_live.dart';

/// Circle a9 — request details + neighbours' replies (demo only).
/// Demo data inline; no API calls. Viewed as the request owner, who
/// can accept a reply and close the request.
class _DemoReply {
  final String neighbour;
  final String text;
  final String time;
  const _DemoReply({
    required this.neighbour,
    required this.text,
    required this.time,
  });
}

const _demoReplies = [
  _DemoReply(
    neighbour: 'جدعة 482',
    text: 'عندي واحد، تقدر تاخده بكرة الصبح من عند البيت.',
    time: 'من 40 دقيقة',
  ),
  _DemoReply(
    neighbour: 'ابن بلد 107',
    text: 'موجود عندي، بس محتاجه بعد بكرة لو يناسبك.',
    time: 'من ساعة',
  ),
];

/// a11: 7 أسباب للبلاغ — سبب واحد بس في كل بلاغ (تجريبي).
const _reportReasons = [
  'محتوى غير لائق',
  'طلب مخالف للقواعد',
  'سلوك غير محترم',
  'معلومات مضللة',
  'طلب مكرر',
  'إزعاج',
  'سبب آخر',
];

class CircleRequestDetailPage extends StatefulWidget {
  final int? requestId;
  const CircleRequestDetailPage({super.key, this.requestId});

  @override
  State<CircleRequestDetailPage> createState() =>
      _CircleRequestDetailPageState();
}

class _CircleRequestDetailPageState extends State<CircleRequestDetailPage> {
  String? _acceptedReply;
  bool _confirmClose = false;
  bool _closed = false;
  bool _confirmCancel = false;
  bool _cancelled = false;
  String? _reportReason;
  bool _reportSent = false;

  /// a11: الإلغاء متاح قبل القبول بس — بعد القبول بيختفي.
  bool get _accepted => _acceptedReply != null;

  Future<void> _showReportSheet() async {
    String? picked = _reportReason;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 16,
                  right: 16,
                  top: 16,
                  bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.flag_outlined,
                            color: AppColors.orange),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('بلّغ عن الطلب', style: titleMd),
                        ),
                        const DemoBadge(),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('اختار سبب واحد بس.', style: caption),
                    const SizedBox(height: 12),
                    RadioGroup<String>(
                      groupValue: picked,
                      onChanged: (value) =>
                          setSheetState(() => picked = value),
                      child: Column(
                        children: [
                          for (final reason in _reportReasons)
                            RadioListTile<String>(
                              value: reason,
                              title: Text(reason, style: t(14)),
                              activeColor: AppColors.orange,
                              contentPadding: EdgeInsets.zero,
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    OrangeButton(
                      label: 'أرسل البلاغ',
                      icon: Icons.send_outlined,
                      onTap: picked == null
                          ? null
                          : () {
                              setState(() {
                                _reportReason = picked;
                                _reportSent = true;
                              });
                              Navigator.of(sheetContext).pop();
                              showAppSnack(context, 'تم إرسال البلاغ');
                            },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (live.active && widget.requestId != null) {
      return CircleRequestLivePage(requestId: widget.requestId!);
    }
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'تفاصيل الطلب',
            subtitle: 'إنت صاحب الطلب ده',
            action: DemoBadge(),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text('محتاج شنيور ليوم واحد',
                                style: titleMd),
                          ),
                          _statusChip(_closed ? 'مقفول' : 'جديد'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'عايز شنيور أعلق بيه رف في أوضة النوم، وهرجعه في نفس اليوم.',
                        style: body,
                      ),
                      const SizedBox(height: 12),
                      Text('جدع 215 • أدوات • من ساعة',
                          style: t(12, color: AppColors.muted)),
                      const SizedBox(height: 8),
                      priceText(20),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const SectionHeader(title: 'ردود الجيران'),
                const SizedBox(height: 12),
                for (final r in _demoReplies) ...[
                  _replyCard(r),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 16),
                if (_cancelled)
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.cancel_outlined,
                            color: AppColors.muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('الطلب اتلغى.', style: titleSm),
                        ),
                      ],
                    ),
                  )
                else if (_closed)
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.lock_outlined,
                            color: AppColors.muted),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('الطلب اتقفل.', style: titleSm),
                        ),
                      ],
                    ),
                  )
                else ...[
                  OrangeButton(
                    label: _confirmClose
                        ? 'متأكد؟ اضغط تاني للقفل'
                        : 'اقفل الطلب',
                    icon: Icons.lock_outlined,
                    color: _confirmClose ? AppColors.red : null,
                    onTap: () {
                      if (_confirmClose) {
                        setState(() => _closed = true);
                      } else {
                        setState(() => _confirmClose = true);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  // a11: الإلغاء قبل القبول بس؛ بعده بيختفي مع سبب مكتوب.
                  if (_accepted)
                    Text(
                      'مش هينفع تلغي بعد ما الجار قبل الطلب — كلم أمين الدايرة لو في مشكلة.',
                      style: t(13,
                          weight: FontWeight.w700,
                          color: AppColors.muted),
                    )
                  else
                    TonalButton(
                      label: _confirmCancel
                          ? 'متأكد؟ اضغط تاني للإلغاء'
                          : 'إلغاء الطلب',
                      icon: Icons.cancel_outlined,
                      onTap: () {
                        if (_confirmCancel) {
                          setState(() => _cancelled = true);
                        } else {
                          setState(() => _confirmCancel = true);
                        }
                      },
                    ),
                ],
                const SizedBox(height: 12),
                TonalButton(
                  label: 'بلّغ عن الطلب',
                  icon: Icons.flag_outlined,
                  onTap: _showReportSheet,
                ),
                if (_reportSent) ...[
                  const SizedBox(height: 12),
                  AppCard(
                    child: Row(
                      children: [
                        const Icon(Icons.check_circle_outlined,
                            color: AppColors.green),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'تم إرسال البلاغ — السبب: $_reportReason.',
                            style: titleSm,
                          ),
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
    );
  }

  Widget _replyCard(_DemoReply r) {
    final accepted = _acceptedReply == r.neighbour;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.account_circle_outlined,
                  color: AppColors.orange),
              const SizedBox(width: 8),
              Expanded(
                child: Text(r.neighbour, style: titleSm),
              ),
              Text(r.time, style: caption),
            ],
          ),
          const SizedBox(height: 6),
          Text(r.text, style: body),
          if (!_closed) ...[
            const SizedBox(height: 10),
            if (accepted) ...[
              Row(
                children: [
                  const Icon(Icons.check_circle_outlined,
                      color: AppColors.green, size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                        'قبلت الرد ده — كود التسليم جاهز.',
                        style: t(12,
                            weight: FontWeight.w700,
                            color: AppColors.green)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TonalButton(
                label: 'افتح كود التسليم',
                icon: Icons.qr_code_outlined,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const CircleDeliveryCodePage()),
                ),
              ),
            ] else
              TonalButton(
                label: 'اقبل الرد',
                icon: Icons.check_outlined,
                onTap: () => setState(() => _acceptedReply = r.neighbour),
              ),
          ],
        ],
      ),
    );
  }

  Widget _statusChip(String status) {
    final color = status == 'مقفول' ? AppColors.muted : AppColors.orange;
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
