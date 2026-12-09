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
  /// فلتر «محتاج تدخل» — نفس قاعدة مركز العمليات بالظبط: الحكم من السيرفر
  /// (rx.rx_attention: ردود/حجز/حالة البحث/اعتماد إداري)، مش من عمر الروشتة ولا من status لوحده.
  /// قبل كده كانت هنا قاعدة تانية (مفتوحة + 20 دقيقة) فكانت نفس الروشتة تطلع «محتاجة تدخل»
  /// في التاب و«مش محتاجة» في المركز — قدام الأدمن في نفس التطبيق.
  static const String needsFilter = 'needs';

  static const Map<String, String> _statusLabels = {
    'pending': 'بانتظار التوزيع',
    'forwarded': 'عند الصيدليات',
    'closed': 'مغلقة',
    'archived': 'مؤرشفة',
  };

  final Map<String, List<RxItem>> _cache = {};
  String _filter = 'pending';
  bool _busy = true;
  String? _error;
  int? _workingId;

  /// أرقام الروشتات اللي السيرفر قال إنها محتاجة تدخل (من نفس فيد مركز العمليات).
  Set<int> _needsIds = <int>{};
  bool _needsReady = false;
  String? _needsError;

  @override
  void initState() {
    super.initState();
    reload();
  }

  /// روشتة محتاجة تدخل = السيرفر قال كده في فيد مركز العمليات (نفس القاعدة، نفس الرقم).
  /// القاعدة القديمة (مفتوحة + 20 دقيقة من غير رد) كانت بتتجاهل الردود والحجز وحالة البحث.
  bool needsAction(RxItem item) => _needsReady && _needsIds.contains(item.id);

  /// المفتوح كله (بانتظار التوزيع + عند الصيدليات) اللي السيرفر علّمه «محتاج تدخل»، الأقدم الأول.
  List<RxItem> get _needs {
    final all = <RxItem>[...?_cache['pending'], ...?_cache['forwarded']];
    return all.where((i) => _needsIds.contains(i.id)).toList()..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  List<RxItem> get _visible => _filter == needsFilter ? _needs : (_cache[_filter] ?? const <RxItem>[]);

  /// بتتنادى من شاشة التنبيهات لما حد يدوس على «N محتاج تدخل».
  void selectNeeds() => _changeFilter(needsFilter);

  Future<void> _ensure(String status) async {
    if (_cache.containsKey(status)) return;
    _cache[status] = await widget.api.prescriptions(status);
  }

  Future<void> reload() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _cache.clear();
      // المفتوح دايمًا عشان عدّاد «محتاج تدخل»، والمغلق بس لو الفلتر عليه.
      await _ensure('pending');
      await _ensure('forwarded');
      if (_filter == 'closed') await _ensure('closed');
      // قاعدة «محتاج تدخل» من نفس فيد مركز العمليات — مفيش قاعدة تانية هنا.
      try {
        final f = await widget.api.notifications(limit: 100);
        _needsIds = f.items.where((i) => i.isRx && i.needs != null).map((i) => i.id).toSet();
        _needsReady = true;
        _needsError = null;
      } on ApiException catch (e) {
        if (e.isAuthError) {
          widget.onSessionExpired();
          return;
        }
        _needsReady = false;
        _needsError = e.message;
      } catch (_) {
        _needsReady = false;
        _needsError = 'تعذّر تحميل حالة التدخل';
      }
      if (!mounted) return;
      setState(() => _busy = false);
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

  Future<void> _changeFilter(String filter) async {
    if (filter == _filter) return;
    final loaded = filter == needsFilter || _cache.containsKey(filter);
    setState(() {
      _filter = filter;
      _error = null;
      _busy = !loaded;
    });
    if (filter != needsFilter && !_cache.containsKey(filter)) {
      try {
        await _ensure(filter);
        if (!mounted) return;
        setState(() => _busy = false);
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

  /// أرشفة (soft): بتخفي الروشتة من كل القوايم، مش بتمسح صورها، وينفع ترجعها.
  Future<void> _archive(RxItem item) async {
    if (_workingId != null) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (context) => _ArchiveDialog(rxId: item.id),
    );
    if (reason == null || !mounted) return;
    if (reason.length < 3) {
      _toast('اكتب سبب الأرشفة (3 حروف على الأقل)');
      return;
    }
    setState(() => _workingId = item.id);
    try {
      await widget.api.archivePrescription(item.id, reason);
      _toast('تم أرشفة الروشتة #${item.id}');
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

  Future<void> _unarchive(RxItem item) async {
    if (_workingId != null) return;
    setState(() => _workingId = item.id);
    try {
      await widget.api.unarchivePrescription(item.id);
      _toast('رجّعت الروشتة #${item.id} للقوايم');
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
      final res = await widget.api.forwardPrescription(item.id, pharmacy.userId);
      final parts = <String>['تم تحويل الروشتة #${item.id} لـ${pharmacy.name}'];
      if (res.movedFrom.isNotEmpty) parts.add('اتسحبت من ${res.movedFrom.length} صيدلية');
      if (res.added == 0 && res.offersOpened == 0) parts.add('كانت عندها بالفعل');
      _toast(parts.join(' — '));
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
    final chips = <MapEntry<String, String>>[
      MapEntry(needsFilter, _needsReady ? 'محتاج تدخل (${_needs.length})' : 'محتاج تدخل (؟)'),
      ..._statusLabels.entries,
    ];
    return RefreshIndicator(
      onRefresh: reload,
      child: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              children: chips
                  .map((e) => Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          label: Text(e.value),
                          selected: _filter == e.key,
                          onSelected: (_) => _changeFilter(e.key),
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
    final items = _visible;
    if (_busy && items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_filter == needsFilter && !_needsReady) {
      return ErrorState(message: _needsError ?? 'تعذّر تحميل حالة التدخل', onRetry: reload);
    }
    if (_error != null && items.isEmpty) {
      return ErrorState(message: _error!, onRetry: reload);
    }
    if (items.isEmpty) {
      return EmptyState(text: _filter == needsFilter ? 'مفيش روشتات محتاجة تدخل دلوقتي' : 'مفيش روشتات في القسم ده');
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 18),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final item = items[i];
        return _RxCard(
          api: widget.api,
          item: item,
          busy: _workingId == item.id,
          archived: _filter == 'archived' || item.archived,
          onTap: () => _open(item),
          onForward: () => _forward(item),
          onReject: () => _reject(item),
          onArchive: () => _archive(item),
          onUnarchive: () => _unarchive(item),
        );
      },
    );
  }
}


/// تأكيد الأرشفة: نص واضح + سبب إلزامي.
class _ArchiveDialog extends StatefulWidget {
  const _ArchiveDialog({required this.rxId});

  final int rxId;

  @override
  State<_ArchiveDialog> createState() => _ArchiveDialogState();
}

class _ArchiveDialogState extends State<_ArchiveDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('أرشفة الروشتة #${widget.rxId}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'الأرشفة تخفي الروشتة من كل القوايم، مش بتمسح صورها، وينفع ترجعها.',
            style: TextStyle(fontSize: 13, color: Color(0xFF5B6B84)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(hintText: 'سبب الأرشفة (إلزامي)'),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
        FilledButton(
          onPressed: () => Navigator.pop(context, _controller.text.trim()),
          child: const Text('أرشفة'),
        ),
      ],
    );
  }
}

class _RxCard extends StatelessWidget {
  const _RxCard({
    required this.api,
    required this.item,
    required this.busy,
    this.archived = false,
    required this.onTap,
    required this.onForward,
    required this.onReject,
    required this.onArchive,
    required this.onUnarchive,
  });

  final AdminApi api;
  final RxItem item;
  final bool busy;
  final bool archived;
  final VoidCallback onTap;
  final VoidCallback onForward;
  final VoidCallback onReject;
  final VoidCallback onArchive;
  final VoidCallback onUnarchive;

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
              if (archived)
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: busy ? null : onUnarchive,
                        icon: const Icon(Icons.unarchive_outlined, size: 18),
                        label: const Text('استرجاع'),
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(42)),
                      ),
                    ),
                  ],
                )
              else ...[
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
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: busy ? null : onArchive,
                    icon: const Icon(Icons.archive_outlined, size: 18),
                    label: const Text('أرشفة'),
                    style: TextButton.styleFrom(foregroundColor: const Color(0xFF5B6B84)),
                  ),
                ),
              ],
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
