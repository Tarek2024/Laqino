import 'package:flutter/services.dart';

import '../crash.dart';
import '../theme.dart';
import '../ui.dart';

/// «تقرير مشكلة»: آخر الأخطاء اللي اتسجلت على الجهاز، والعميل ينسخها
/// ويبعتها للدعم (مفيش سيرفر لتقارير الأخطاء).
class CrashReportScreen extends StatefulWidget {
  const CrashReportScreen({super.key});

  @override
  State<CrashReportScreen> createState() => _CrashReportScreenState();
}

class _CrashReportScreenState extends State<CrashReportScreen> {
  List<String> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await CrashLog.read();
    if (!mounted) return;
    setState(() {
      _entries = rows;
      _loading = false;
    });
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(
        text: _entries.isEmpty ? tr('مفيش أخطاء مسجلة') : _entries.join('\n\n')));
    if (!mounted) return;
    showAppSnack(context, 'التقرير اتنسخ', icon: Icons.copy_outlined);
  }

  Future<void> _clear() async {
    await CrashLog.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return AppDirectionality(
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.navy,
          foregroundColor: AppColors.card,
          title: Text(tr('تقرير مشكلة'),
              style: t(18, weight: FontWeight.w800, color: Colors.white)),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
                children: [
                  Text(tr('آخر الأخطاء على الجهاز'),
                      style: titleSm),
                  const SizedBox(height: 8),
                  Text(
                      tr('لو حاجة وقعت، التفاصيل بتتسجل هنا. انسخها وابعتلنا بيها عشان نعرف السبب.'),
                      style: caption),
                  const SizedBox(height: 12),
                  if (_entries.isEmpty)
                    AppCard(
                      child: Text(tr('مفيش أخطاء مسجلة'),
                          key: const Key('crash_report_empty'),
                          style: body),
                    )
                  else
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < _entries.length; i++) ...[
                            if (i > 0) const Divider(height: 20),
                            Text(_entries[i],
                                key: Key('crash_entry_$i'),
                                style: t(11,
                                    weight: FontWeight.w500,
                                    color: AppColors.heading)),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TonalButton(
                            label: tr('نسخ التقرير'),
                            icon: Icons.copy_outlined,
                            onTap: _copy),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TonalButton(
                            label: tr('مسح السجل'),
                            icon: Icons.delete_outline,
                            onTap: _clear),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}
