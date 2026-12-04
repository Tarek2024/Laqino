import 'package:flutter/material.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

String _err(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

/// إعلاناتي (main: GET /my/listings): الحالة، تعديل، حذف، وطريقة التواصل.
class MyListingsPage extends StatefulWidget {
  const MyListingsPage({super.key});
  @override
  State<MyListingsPage> createState() => _MyListingsPageState();
}

class _MyListingsPageState extends State<MyListingsPage> {
  List? _rows;
  String? _error;

  static const _st = {
    'pending': 'قيد المراجعة',
    'approved': 'منشور',
    'rejected': 'مرفوض',
    'hidden': 'مخفي بقرار إداري',
  };
  static const _modes = {'chat': 'شات فقط', 'phone': 'تليفون', 'both': 'الاتنين'};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.myListings();
      if (mounted) setState(() { _rows = r; _error = null; });
    } catch (e) {
      if (mounted) setState(() { _error = _err(e); _rows ??= const []; });
    }
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    try {
      await f();
      if (mounted) showAppSnack(context, ok);
      await _load();
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e));
    }
  }

  Future<void> _delete(Map r) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف الإعلان؟'),
          content: Text('«${r['title']}» هيتشال من السوق.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
            TextButton(key: const Key('ml_confirm_delete'), onPressed: () => Navigator.pop(c, true), child: const Text('احذف')),
          ],
        ),
      ),
    );
    if (yes != true) return;
    await _run(() => live.client.listingDelete((r['id'] as num).toInt()), 'اتحذف الإعلان');
  }

  Future<void> _edit(Map r) async {
    final title = TextEditingController(text: '${r['title'] ?? ''}');
    final desc = TextEditingController(text: '${r['description'] ?? ''}');
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('تعديل الإعلان'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(key: const Key('ml_title'), controller: title, decoration: const InputDecoration(labelText: 'العنوان')),
            TextField(key: const Key('ml_desc'), controller: desc, maxLines: 3, decoration: const InputDecoration(labelText: 'الوصف')),
            const SizedBox(height: 8),
            const Text('بعد التعديل الإعلان بيرجع للمراجعة قبل ما يظهر تاني.', style: TextStyle(fontSize: 12)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            TextButton(key: const Key('ml_save'), onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (go != true) return;
    await _run(
        () => live.client.listingEdit((r['id'] as num).toInt(), {'title': title.text.trim(), 'description': desc.text.trim()}),
        'اتبعت التعديل للمراجعة');
  }

  Future<void> _mode(Map r) async {
    final m = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final e in _modes.entries)
              ListTile(
                key: Key('ml_mode_${e.key}'),
                title: Text(e.value),
                trailing: '${r['contact_mode']}' == e.key ? const Icon(Icons.check, color: AppColors.orange) : null,
                onTap: () => Navigator.pop(c, e.key),
              ),
          ]),
        ),
      ),
    );
    if (m == null || m == '${r['contact_mode']}') return;
    await _run(() => live.client.listingContactMode((r['id'] as num).toInt(), m), 'اتغيّرت طريقة التواصل');
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'إعلاناتي', subtitle: 'إعلاناتك في السوق وحالتها'),
        if (rows == null)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else ...[
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: caption)),
          if (rows.isEmpty && _error == null)
            Padding(padding: const EdgeInsets.all(16), child: Text('لسه منشرتش إعلانات.', key: const Key('ml_empty'), style: caption)),
          for (final x in rows)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: AppCard(
                key: Key('ml_row_${(x as Map)['id']}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${x['title']}', style: titleSm)),
                    Text(_st['${x['status']}'] ?? '${x['status']}', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                  ]),
                  if (x['price'] != null) Text('${x['price']} ج', style: caption),
                  if ('${x['status']}' == 'rejected' && '${x['reject_reason'] ?? ''}'.isNotEmpty)
                    Text('سبب الرفض: ${x['reject_reason']}', style: t(12, color: AppColors.red)),
                  Text('التواصل: ${_modes['${x['contact_mode']}'] ?? x['contact_mode']}', style: caption),
                  Wrap(spacing: 4, children: [
                    TextButton(key: Key('ml_edit_${x['id']}'), onPressed: '${x['status']}' == 'hidden' ? null : () => _edit(x), child: const Text('تعديل')),
                    TextButton(key: Key('ml_modebtn_${x['id']}'), onPressed: () => _mode(x), child: const Text('طريقة التواصل')),
                    TextButton(key: Key('ml_del_${x['id']}'), onPressed: () => _delete(x), child: const Text('حذف')),
                  ]),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
