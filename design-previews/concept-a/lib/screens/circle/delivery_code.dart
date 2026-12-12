import 'dart:math';

import '../../ui.dart';
import 'package:flutter/services.dart';
import '../../live.dart';
import '../../page.dart';
import 'delivery_code_live.dart';
import '../../theme.dart';

/// Circle a9 + a11 — delivery code (demo only, not wired in yet).
/// Demo data inline; no API calls.
///
/// a11: the delivery code is 4 digits (was 6). The owner's demo code
/// is 4821 (shown on screen for the demo). The recipient enters the
/// code: correct → success, wrong → error with attempts left,
/// 3 wrong tries → locked. «جدّد الكود» regenerates a new demo code
/// at most 3 times, with a remaining-count line. After a successful
/// delivery the recipient confirms receipt within 72 hours.
class CircleDeliveryCodePage extends StatefulWidget {
  final int? requestId;
  final bool isOwner;
  const CircleDeliveryCodePage({super.key, this.requestId, this.isOwner = true});

  @override
  State<CircleDeliveryCodePage> createState() =>
      _CircleDeliveryCodePageState();
}

class _CircleDeliveryCodePageState extends State<CircleDeliveryCodePage> {
  final _codeCtl = TextEditingController();
  int _attemptsLeft = 3;
  bool _success = false;
  bool _wrong = false;
  bool _receiptConfirmed = false;

  /// كود تجريبي للعرض بس: بيتولّد عشوائيًا في الجلسة (4 أرقام) بدل قيمة
  /// ثابتة ممكن تتلخبط مع كود طلب حقيقي. «جدّد الكود» بيلف على الأربعة.
  static String _randomCode() =>
      List.generate(4, (_) => Random().nextInt(10)).join();
  final List<String> _demoCodes = List.generate(4, (_) => _randomCode());
  int _codeIndex = 0;
  int _refreshesUsed = 0;

  static const _maxRefreshes = 3;

  String get _currentCode => _demoCodes[_codeIndex];
  int get _refreshesLeft => _maxRefreshes - _refreshesUsed;
  bool get _locked => _attemptsLeft <= 0;

  @override
  void dispose() {
    _codeCtl.dispose();
    super.dispose();
  }

  void _confirm() {
    if (_locked || _success) return;
    final code = _codeCtl.text.trim();
    if (code == _currentCode) {
      setState(() {
        _success = true;
        _wrong = false;
      });
    } else {
      setState(() {
        _attemptsLeft -= 1;
        _wrong = true;
      });
    }
  }

  void _refreshCode() {
    if (_refreshesUsed >= _maxRefreshes || _success) return;
    setState(() {
      _codeIndex = (_codeIndex + 1) % _demoCodes.length;
      _refreshesUsed += 1;
      _attemptsLeft = 3;
      _wrong = false;
      _codeCtl.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    if (live.active && widget.requestId != null) {
      return CircleDeliveryCodeLive(requestId: widget.requestId!, isOwner: widget.isOwner);
    }
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'كود التسليم',
            subtitle: 'تأكيد استلام الطلب',
            action: null,
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SectionHeader(title: 'كود طلبك'),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: AppColors.navy,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    children: [
                      Text(tr('كود التسليم'),
                          style: t(13,
                              weight: FontWeight.w600,
                              color: Colors.white70)),
                      const SizedBox(height: 10),
                      Text(_currentCode,
                          style: t(34,
                              weight: FontWeight.w900,
                              color: Colors.white)),
                      const SizedBox(height: 10),
                      TonalButton(
                        label: 'انسخ الكود',
                        icon: Icons.copy_outlined,
                        onTap: () async {
                          await Clipboard.setData(
                              ClipboardData(text: _currentCode));
                          if (context.mounted) {
                            showAppSnack(context, 'الكود اتنسخ');
                          }
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TonalButton(
                        label: 'جدّد الكود',
                        icon: Icons.refresh_outlined,
                        onTap: (_refreshesUsed >= _maxRefreshes || _success)
                            ? null
                            : _refreshCode,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _refreshesUsed >= _maxRefreshes
                          ? 'خلصت مرات التجديد'
                          : trArgs('متبقي {0}', [_refreshesLeft]),
                      style: t(13,
                          weight: FontWeight.w700,
                          color: AppColors.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                const SectionHeader(title: 'إدخال الكود'),
                const SizedBox(height: 12),
                TextField(
                  controller: _codeCtl,
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  enabled: !_locked && !_success,
                  decoration: InputDecoration(
                    hintText: tr('اكتب كود التسليم (4 أرقام)'),
                    hintStyle: t(14, color: AppColors.muted),
                    counterText: '',
                    filled: true,
                    fillColor: AppColors.card,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            BorderSide(color: AppColors.line)),
                    focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide:
                            const BorderSide(color: AppColors.orange)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(trArgs('الكود الصح: {0}.', [_currentCode]), style: caption),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'تأكيد الاستلام',
                  icon: Icons.check_outlined,
                  onTap: (_locked || _success) ? null : _confirm,
                ),
                const SizedBox(height: 16),
                if (_wrong && !_success && !_locked)
                  _stateCard(
                    icon: Icons.error_outlined,
                    color: AppColors.red,
                    title: 'الكود غلط',
                    text:
                        trArgs('اتأكد من الكود وحاول تاني. محاولات متبقية: {0}.', [_attemptsLeft]),
                  ),
                if (_locked)
                  _stateCard(
                    icon: Icons.lock_outlined,
                    color: AppColors.red,
                    title: 'خلصت المحاولات',
                    text:
                        'حاولت 3 مرات بكود غلط. كلم أمين الدايرة عشان يساعدك.',
                  ),
                if (_success) ...[
                  _stateCard(
                    icon: Icons.check_circle_outlined,
                    color: AppColors.green,
                    title: 'تم التسليم بنجاح',
                    text: 'الطلب اتقفل، ونقاط الثقة اتضافت للطرفين.',
                  ),
                  const SizedBox(height: 12),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.fact_check_outlined,
                                color: AppColors.orange),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text('تأكيد الاستلام',
                                  style: titleSm),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'أكد إنك استلمت الطلب خلال 72 ساعة.',
                          style: body,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'متبقي 48 ساعة على مهلة التأكيد.',
                          style: t(13,
                              weight: FontWeight.w700,
                              color: AppColors.muted),
                        ),
                        const SizedBox(height: 12),
                        if (_receiptConfirmed)
                          Row(
                            children: [
                              const Icon(Icons.check_circle_outlined,
                                  color: AppColors.green, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'أكدت الاستلام — شكرًا.',
                                  style: t(13,
                                      weight: FontWeight.w700,
                                      color: AppColors.green),
                                ),
                              ),
                            ],
                          )
                        else
                          OrangeButton(
                            label: 'أكدت الاستلام',
                            icon: Icons.check_outlined,
                            onTap: () => setState(
                                () => _receiptConfirmed = true),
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

  Widget _stateCard({
    required IconData icon,
    required Color color,
    required String title,
    required String text,
  }) {
    return AppCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleSm),
                const SizedBox(height: 4),
                Text(text, style: t(13, color: AppColors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
