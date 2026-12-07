import 'package:flutter/material.dart';

import '../api.dart';
import '../labels.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/auth_image.dart';
import '../widgets/common.dart';
import 'rx_image_screen.dart';

class PrescriptionsScreen extends StatefulWidget {
  const PrescriptionsScreen({super.key, required this.api, required this.onSessionExpired});

  final AdminApi api;
  final VoidCallback onSessionExpired;

  @override
  PrescriptionsScreenState createState() => PrescriptionsScreenState();
}

class PrescriptionsScreenState extends State<PrescriptionsScreen> {
  static const Map<String, String> _filters = {
    'pending': 'بانتظار التوزيع',
    'forwarded': 'عند الصيدليات',
    'closed': 'مغلقة',
  };

  String _status = 'pending';
  List<RxItem> _items = const [];
  bool _busy = true;
  String? _error;
  int? _workingId;

  @override
  void initState() {
    super.initState();
    reload();
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      _busy = _items.isEmpty;
      _error = null;
    });
    try {
      final list = await widget.api.prescriptions(_status);
      if (!mounted) return;
      setState(() {
        _items = list;
        _busy = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'حصل خطأ غير متوقع، حاول تاني';
      });
    }
  }

  void _changeStatus(String status) {
    if (status == _status) return;
    setState(() {
      _status = status;
      _items = const [];
      _busy = true;
    });
    reload();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _open(RxItem item) {
    if (item.images.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => RxImageScreen(api: widget.api, images: item.images, title: 'روشتة #${item.id}'),
    ));
  }

  /// توجيه الروشتة لصيدلية: متاح في الوضع اليدوي والتلقائي، وفي أي وقت قبل الإغلاق.
  Future<void> _forward(RxItem item) async {
    if (_workingId != null) return;
    final pharmacy = await showModalBottomSheet<Pharmacy>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _PharmacySheet(api: widget.api, onSessionExpired: widget.onSessionExpired),
    );
    if (pharmacy == null || !mounted) return;
    setState(() => _workingId = item.id);
    try {
      await widget.api.forwardPrescription(item.id, pharmacy.userId);
      _toast('تم توجيه الروشتة #${item.id} لـ${pharmacy.name}');
      await reload();
    } on ApiException catch (e) {
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (_) {
      _toast('حصل خطأ، حاول تاني');
    } finally {
      if (mounted) setState(() => _workingId = null);
    }
  }

  /// إغلاق الروشتة بسبب مكتوب — متاح كمان في أي وضع.
  Future<void> _reject(RxItem item) async {
    if (_workingId != null) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => _ReasonDialog(rxId: item.id),
    );
    if (reason == null || !mounted) return;
    setState(() => _workingId = item.id);
    try {
      await widget.api.rejectPrescription(item.id, reason);
      _toast('تم إغلاق الروشتة #${item.id}');
      await reload();
    } on ApiException catch (e) {
      if (e.isAuthError) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (_) {
      _toast('حصل خطأ، حاول تاني');
    } finally {
      if (mounted) setState(() => _workingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: _filters.entries
                  .map((e) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: _status == e.key,
                          onSelected: (_) => _changeStatus(e.key),
                        ),
                      ))
                  .toList(),
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_busy && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return ErrorState(message: _error!, onRetry: reload);
    }
    if (_items.isEmpty) {
      return const EmptyState(text: 'مفيش روشتات في القسم ده');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      itemCount: _items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final item = _items[i];
        return _RxCard(
          api: widget.api,
          item: item,
          busy: _workingId == item.id,
          onTap: () => _open(item),
          onForward: () => _forward(item),
          onReject: () => _reject(item),
        );
      },
    );
  }
}

class _RxCard extends StatelessWidget {
  const _RxCard({
    required this.api,
    required this.item,
    required this.busy,
    required this.onTap,
    required this.onForward,
    required this.onReject,
  });

  final AdminApi api;
  final RxItem item;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onForward;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final thumbs = item.images.take(3).toList();
    final closed = item.status == 'closed';
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('روشتة #${item.id}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                  const Spacer(),
                  StatusChip(status: item.status),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.person_outline, size: 16, color: Color(0xFF5B6B84)),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      item.customer.isEmpty ? 'عميل غير معروف' : item.customer,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const Icon(Icons.schedule, size: 16, color: Color(0xFF5B6B84)),
                  const SizedBox(width: 4),
                  Text(timeAgo(item.createdAt), style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84))),
                ],
              ),
              if (item.note.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  item.note,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Color(0xFF5B6B84)),
                ),
              ],
              if (thumbs.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final id in thumbs)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: AuthImage(api: api, fileId: id, width: 72, height: 72),
                      ),
                    if (item.images.length > thumbs.length)
                      Text(
                        '+${item.images.length - thumbs.length}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: (busy || closed) ? null : onForward,
                      icon: const Icon(Icons.send_outlined, size: 18),
                      label: const Text('توجيه لصيدلية'),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: (busy || closed) ? null : onReject,
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('إغلاق'),
                      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                    ),
                  ),
                ],
              ),
              if (busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(minHeight: 2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// اختيار صيدلية معتمدة للتوجيه.
class _PharmacySheet extends StatefulWidget {
  const _PharmacySheet({required this.api, required this.onSessionExpired});

  final AdminApi api;
  final VoidCallback onSessionExpired;

  @override
  State<_PharmacySheet> createState() => _PharmacySheetState();
}

class _PharmacySheetState extends State<_PharmacySheet> {
  late final Future<List<Pharmacy>> _future = widget.api.pharmacies();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Align(
              alignment: Alignment.centerRight,
              child: Text('اختار صيدلية للتوجيه', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: const InputDecoration(
                hintText: 'دوّر باسم الصيدلية',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<List<Pharmacy>>(
              future: _future,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snap.hasError) {
                  final error = snap.error;
                  final message = error is ApiException ? error.message : 'تعذّر تحميل الصيدليات';
                  return Center(child: Text(message, style: const TextStyle(fontSize: 14)));
                }
                final all = snap.data ?? const <Pharmacy>[];
                final list = _query.isEmpty
                    ? all
                    : all.where((p) => p.name.contains(_query) || p.region.contains(_query)).toList();
                if (list.isEmpty) {
                  return const Center(child: Text('مفيش صيدليات معتمدة مطابقة', style: TextStyle(fontSize: 14)));
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final p = list[i];
                    return ListTile(
                      leading: CircleAvatar(
                        backgroundColor: kNavy.withValues(alpha: 0.1),
                        child: const Icon(Icons.local_pharmacy_outlined, color: kNavy, size: 20),
                      ),
                      title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      subtitle: Text(
                        [
                          if (p.region.isNotEmpty) p.region,
                          if (p.isOpen) 'مفتوحة' else 'مقفولة',
                          if (p.inDistribution) 'مشاركة في التوزيع',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12),
                      ),
                      onTap: () => Navigator.of(context).pop(p),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ReasonDialog extends StatefulWidget {
  const _ReasonDialog({required this.rxId});

  final int rxId;

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('إغلاق الروشتة #${widget.rxId}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('السبب مطلوب (3 حروف على الأقل) وهيظهر في سجل الإدارة.', style: TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 200,
            decoration: const InputDecoration(labelText: 'سبب الإغلاق'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final reason = _controller.text.trim();
            if (reason.length < 3) return;
            Navigator.pop(context, reason);
          },
          child: const Text('إغلاق الروشتة'),
        ),
      ],
    );
  }
}
