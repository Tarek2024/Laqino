import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

String _err(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

/// استفسار عن دوا (عميل): تسأل، الصيدليات القريبة ترد بالسعر، وتقدر تلغي.
class MedicineInquiriesPage extends StatefulWidget {
  const MedicineInquiriesPage({super.key});
  @override
  State<MedicineInquiriesPage> createState() => _MedicineInquiriesPageState();
}

class _MedicineInquiriesPageState extends State<MedicineInquiriesPage> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  List _items = [];
  bool _loading = true, _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.myMedicineInquiries();
      if (mounted) setState(() { _items = r; _loading = false; _error = null; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = _err(e); });
    }
  }

  Future<void> _send() async {
    final rid = live.currentRegion?.id ?? live.userRegionId;
    if (_name.text.trim().length < 2) { setState(() => _error = 'اكتب اسم الدوا'); return; }
    if (rid == null) { setState(() => _error = 'اختار منطقتك الأول'); return; }
    setState(() { _busy = true; _error = null; });
    try {
      await live.client.createMedicineInquiry(_name.text.trim(), rid, note: _note.text.trim());
      _name.clear();
      _note.clear();
      await _load();
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(int id) async {
    try {
      await live.client.cancelMedicineInquiry(id);
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e));
    }
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'اسأل عن دوا'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(children: [
            TextField(key: const Key('inq_name'), controller: _name, decoration: const InputDecoration(labelText: 'اسم الدوا')),
            TextField(controller: _note, decoration: const InputDecoration(labelText: 'ملاحظة (اختياري)')),
            const SizedBox(height: 8),
            OrangeButton(label: 'اسأل الصيدليات', onTap: _busy ? null : _send),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: t(13, color: AppColors.red))),
          ]),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        for (final m in _items.whereType<Map>())
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppCard(
              key: Key('inq_${m['id']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${m['medicine_name']}', style: titleSm)),
                  Text('${const {'open': 'مفتوح', 'cancelled': 'اتلغى', 'expired': 'انتهى', 'closed': 'اتقفل'}[m['status']] ?? m['status']}', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                ]),
                if (((m['responses'] as List?) ?? const []).isEmpty && m['status'] == 'open') Text('مستني ردود الصيدليات', style: caption),
                for (final r in ((m['responses'] as List?) ?? const []).whereType<Map>())
                  Text('${r['pharmacy']}: ${r['status'] == 'available' ? 'متاح' : (r['status'] == 'unavailable' ? 'مش متاح' : r['status'])}${r['price'] != null ? ' • ${r['price']} ج' : ''}', style: body),
                if (m['status'] == 'open') TextButton(onPressed: () => _cancel(m['id'] as int), child: const Text('إلغاء')),
              ]),
            ),
          ),
      ]),
    );
  }
}
