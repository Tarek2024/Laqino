import 'package:flutter/material.dart';

import '../api.dart';
import '../models.dart';

/// مركز العمليات (طلب المالك 8 ديسمبر 2026): ليستة واحدة للروشتات وطلبات الدليفري وطلبات المندوب
/// من صيدلية/محل، بفلاتر فوقها وصفوف بتتوسّع في مكانها. كل البيانات من `GET /api/admin/notifications`
/// وكل إجراء من الـendpoints الموجودة — مفيش أي تغيير على السيرفر.
const Map<String, String> kStatusAr = {
  'searching': 'بندور على مندوب',
  'assigned': 'مندوب قبل الطلب',
  'heading_pickup': 'في الطريق للاستلام',
  'picked_up': 'مع المندوب',
  'heading_customer': 'في الطريق للعميل',
  'arrived': 'وصل',
  'awaiting_confirmation': 'بانتظار تأكيد',
  'disputed': 'عليه اعتراض',
  'completed': 'مكتمل',
  'cancelled': 'ملغي',
  'collecting': 'بيجمع من المحطات',
  // حالات الروشتة (prescriptions.status)
  'pending': 'مستنية التوزيع',
  'forwarded': 'اتبعتت للصيدليات',
  'closed': 'مقفولة',
};
const Map<String, String> kKindAr = {
  'rx': 'روشتة',
  'delivery': 'طلب دليفري',
  'cart': 'طلب سلة',
  'courier': 'طلب مندوب',
};
const Map<String, String> kShapeAr = {'full': 'رد كامل', 'partial': 'رد جزئي', 'refused': 'رفض'};
/// قيم fare_status في الباك إند (none/draft/proposed/approved) — بقت بالعربي بدل ما تطلع خام.
const Map<String, String> kFareAr = {
  'none': 'لسه محددة',
  'draft': 'المندوب بيحدد الأجرة',
  'proposed': 'مقترحة للعميل — مستنية موافقته',
  'approved': 'معتمدة',
};

const Map<String, String> kReviewAr = {
  'approved': 'معتمد',
  'pending': 'بانتظار اعتماد الإدارة',
  'rejected': 'مرفوض'
};
const Map<String, String> kSearchAr = {
  'searching': 'البحث شغال',
  'awaiting_partial_approval': 'رد بانتظار اعتماد الإدارة',
  'ended_partial': 'البحث انتهى — فيه أفضل رد جزئي',
  'partial_accepted': 'العميل قبل رد جزئي',
  'ended_none': 'البحث انتهى بلا رد',
  'complete': 'اكتمل',
  'not_enabled': 'توزيع يدوي — مستنية تحويل',
};
const Map<String, String> kStopAr = {
  'new': 'مستنية رد المحل',
  'accepted': 'المحل قبل',
  'ready': 'جاهز للاستلام',
  'picked': 'اتاخد من المحل',
  'rejected': 'اعتذر / انتهت المهلة',
};
const Map<String, String> kOriginAr = {
  'provider_pickup': 'صيدلية',
  'shop_order': 'محل',
  'product_order': 'منتجات صيدلية',
};

class OpsHubScreen extends StatefulWidget {
  const OpsHubScreen({super.key, required this.api, required this.onSessionExpired});
  final AdminApi api;
  final VoidCallback onSessionExpired;

  @override
  State<OpsHubScreen> createState() => OpsHubScreenState();
}

class OpsHubScreenState extends State<OpsHubScreen> {
  Feed? _feed;
  String? _error;
  bool _busy = false;
  int _working = 0;
  String _kind = 'all';
  String _status = 'all';
  final Set<String> _open = <String>{};

  static const List<List<String>> _kindFilters = [
    ['all', 'الكل'],
    ['rx', 'روشتات'],
    ['delivery', 'طلبات دليفري'],
    ['courier', 'طلبات مندوب'],
    ['partial', 'ردود جزئية'],
    ['needs', 'محتاج تدخل'],
  ];

  List<String> get _statusValues {
    if (_kind == 'delivery' || _kind == 'courier') {
      return const ['all', 'searching', 'assigned', 'heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation', 'disputed', 'completed', 'cancelled'];
    }
    if (_kind == 'cart') {
      return const ['all', 'searching', 'assigned', 'collecting', 'heading_customer', 'arrived', 'completed', 'cancelled'];
    }
    return const ['all'];
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final f = await widget.api.notifications(limit: 100);
      if (!mounted) return;
      setState(() => _feed = f);
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _matchesKind(FeedItem i) {
    switch (_kind) {
      case 'rx':
        return i.kind == 'rx';
      case 'delivery':
        return i.isDelivery || i.isCart;
      case 'courier':
        return i.isCourierRequest;
      case 'partial':
        return i.partial;
      case 'needs':
        return i.needs != null;
      default:
        return true;
    }
  }

  List<FeedItem> get _visible {
    final items = (_feed?.items ?? const <FeedItem>[]).where(_matchesKind).toList();
    if (_status == 'all') return items;
    return items.where((i) => i.status == _status).toList();
  }

  /// تاريخ/وقت بالعربي من غير أي اعتماد على بيانات لغة intl (اللي مش محمّلة في التطبيق).
  String _time(int at) {
    if (at == 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year}، $h:$m ${d.hour < 12 ? 'ص' : 'م'}';
  }

  void _toast(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<String?> _askText({required String title, required String hint}) async {
    final ctl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: const Text('تنفيذ')),
        ],
      ),
    );
    return v;
  }

  Future<void> _run(Future<void> Function() job, String okText) async {
    try {
      setState(() => _busy = true);
      await job();
      _toast(okText);
      await _load();
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// تعيين مندوب لطلب دليفري (searching) أو تبديل المندوب (assigned/heading_pickup).
  /// التبديل بياخد رقم نسخة الطلب من /api/admin/orders عشان يمنع تعارض أدمنين — نفس اللي بيبعته تطبيق الطلبات.
  Future<void> _assignCourier(FeedItem item, {required bool transfer}) async {
    setState(() => _working = item.id);
    try {
      final orders = await widget.api.orders();
      DeliveryOrder? o;
      for (final x in orders) {
        if (x.id == item.id) {
          o = x;
          break;
        }
      }
      if (o == null) {
        _toast('الطلب مش موجود في ليستة الطلبات — حدّث الصفحة');
        return;
      }
      final couriers = await widget.api.orderCouriers(item.id);
      if (!mounted) return;
      final picked = await showModalBottomSheet<OrderCourier>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(12),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(transfer ? 'اختار المندوب الجديد للطلب #${item.id}' : 'اختار مندوب للطلب #${item.id}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              ...couriers.map((c) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.delivery_dining_outlined),
                    title: Text(c.name),
                    subtitle: Text([
                      if (c.region.isNotEmpty) c.region,
                      'الرصيد المتاح ${(c.availableBalance ?? 0).toStringAsFixed(0)} ج',
                      if (c.blockedText.isNotEmpty) c.blockedText,
                    ].join(' · ')),
                    enabled: c.blocked == null,
                    onTap: c.blocked == null ? () => Navigator.pop(ctx, c) : null,
                  )),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      String? reason;
      if (transfer) {
        reason = await _askText(title: 'سبب تغيير المندوب للطلب #${item.id}', hint: 'السبب (هيوصل للمندوب القديم)');
        if (reason == null || reason.length < 3) {
          _toast('التبديل محتاج سبب مكتوب');
          return;
        }
      }
      await _run(
        () => widget.api.assignOrder(item.id, picked.id, expectedVersion: o!.version, reason: reason),
        transfer ? 'الطلب #${item.id} اتحوّل لـ${picked.name}' : 'تم تعيين ${picked.name} على الطلب #${item.id}',
      );
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _working = 0);
    }
  }

  Future<void> _reassign(FeedItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('إرجاع الطلب #${item.id} للبحث؟'),
        content: const Text('المندوب هيتشال والطلب يرجع لحلقة البحث من أول وجديد.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إرجاع للبحث')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() => widget.api.reassignOrder(item.id), 'الطلب #${item.id} رجع للبحث');
  }

  Future<void> _cancel(FeedItem item) async {
    final why = await _askText(title: 'إلغاء الطلب #${item.id}', hint: 'سبب الإلغاء (هيوصل للعميل والمندوب)');
    if (why == null || why.length < 3) {
      _toast('الإلغاء محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.cancelOrder(item.id, why), 'تم إلغاء الطلب #${item.id}');
  }

  Future<void> _cartAssign(FeedItem item) async {
    setState(() => _working = item.id);
    try {
      final couriers = await widget.api.cartCouriers(orderId: item.id);
      if (!mounted) return;
      final picked = await showModalBottomSheet<Courier>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(12),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('اختار مندوب لطلب السلة #${item.id}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              ...couriers.map((c) => ListTile(
                    dense: true,
                    leading: const Icon(Icons.shopping_basket_outlined),
                    title: Text(c.name),
                    onTap: () => Navigator.pop(ctx, c),
                  )),
            ],
          ),
        ),
      );
      if (picked == null || !mounted) return;
      await _run(() => widget.api.cartAssign(item.id, picked.id), 'تم تعيين ${picked.name} على طلب السلة #${item.id}');
    } on ApiException catch (e) {
      if (e.status == 401) {
        widget.onSessionExpired();
        return;
      }
      _toast(e.message);
    } catch (e) {
      _toast('$e');
    } finally {
      if (mounted) setState(() => _working = 0);
    }
  }

  Future<void> _cartComplete(FeedItem item) async {
    final why = await _askText(title: 'إكمال يدوي للطلب #${item.id}', hint: 'سبب الإغلاق كـ«تم التسليم يدوي»');
    if (why == null || why.length < 3) {
      _toast('الإكمال اليدوي محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.cartComplete(item.id, why), 'تم إكمال الطلب #${item.id}');
  }

  @override
  Widget build(BuildContext context) {
    final counts = _feed?.counts ?? const <String, int>{};
    final items = _visible;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              const Expanded(child: Text('مركز العمليات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
              IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            children: _kindFilters.map((f) {
              final sel = _kind == f[0];
              final n = counts[f[0]] ?? 0;
              return Padding(
                padding: const EdgeInsets.only(left: 6),
                child: ChoiceChip(
                  label: Text('${f[1]} ($n)'),
                  selected: sel,
                  onSelected: (_) => setState(() {
                    _kind = f[0];
                    _status = 'all';
                  }),
                ),
              );
            }).toList(),
          ),
        ),
        if (_statusValues.length > 1)
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              children: _statusValues.map((s) {
                final sel = _status == s;
                final label = s == 'all' ? 'كل الحالات' : (kStatusAr[s] ?? s);
                final n = (_feed?.items ?? const <FeedItem>[]).where(_matchesKind).where((i) => s == 'all' || i.status == s).length;
                return Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: FilterChip(
                    label: Text('$label ($n)'),
                    selected: sel,
                    onSelected: (_) => setState(() => _status = s),
                  ),
                );
              }).toList(),
            ),
          ),
        Expanded(child: _body(items)),
      ],
    );
  }

  Widget _body(List<FeedItem> items) {
    if (_busy && _feed == null) return const Center(child: CircularProgressIndicator());
    if (_error != null && _feed == null) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          FilledButton(onPressed: _load, child: const Text('إعادة المحاولة')),
        ]),
      );
    }
    if (items.isEmpty) return const Center(child: Text('مفيش أحداث في الفلتر ده'));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) => _card(items[i]),
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: RichText(
          text: TextSpan(
            style: DefaultTextStyle.of(context).style.copyWith(fontSize: 13),
            children: [
              TextSpan(text: '$label: ', style: const TextStyle(color: Colors.black54)),
              TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );

  Widget _card(FeedItem i) {
    final key = '${i.kind}${i.id}';
    final open = _open.contains(key);
    final busy = _working == i.id;
    final kindColor = i.isRx
        ? const Color(0xFF1B7F3B)
        : i.isCourierRequest
            ? const Color(0xFF8A5A00)
            : i.isCart
                ? const Color(0xFF0B5FA5)
                : const Color(0xFF1B3A6B);
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: open ? const Color(0xFF9DB8E0) : Colors.transparent, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => open ? _open.remove(key) : _open.add(key)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: kindColor.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                    child: Text(kKindAr[i.kind] ?? i.kind, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kindColor)),
                  ),
                  const SizedBox(width: 8),
                  Text('#${i.id}', style: const TextStyle(fontWeight: FontWeight.bold)),
                  const Spacer(),
                  Text(_time(i.at), style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  Icon(open ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down, size: 20),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (i.isRx) ...[
                  _row('العميل', i.customer.isEmpty ? '—' : i.customer),
                  _row('صيدليات', i.party.isEmpty ? '—' : i.party),
                  _row('الحالة', kStatusAr[i.status] ?? i.status),
                  if (kSearchAr[i.searchState] != null) _row('البحث', kSearchAr[i.searchState]!),
                ] else ...[
                  _row(i.isCourierRequest ? 'صاحب الطلب' : 'العميل', i.customer.isEmpty ? '—' : i.customer),
                  _row(i.isCourierRequest ? 'الطلب من' : 'المحل', (i.originName.isNotEmpty ? i.originName : (i.party.isNotEmpty ? i.party : '—'))),
                  _row('الحالة', kStatusAr[i.status] ?? i.status),
                  _row('المندوب', i.accepted ? (i.courier.isEmpty ? 'اتعيّن' : i.courier) : 'لسه محدش قبل'),
                  _row('الأجرة', i.fare != null ? '${i.fare} ج' : 'لسه محددة'),
                  if (i.isCourierRequest && i.pdPrice != null && i.pdPrice! >= 0) _row('السعر المعروض', '${i.pdPrice} ج'),
                ],
                if (i.needs != null)
                  Container(
                    margin: const EdgeInsets.only(top: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: const Color(0xFFFDECEA), borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline, size: 16, color: Color(0xFF9C2520)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(i.needs!, style: const TextStyle(color: Color(0xFF9C2520), fontWeight: FontWeight.bold, fontSize: 13)),
                        ),
                      ],
                    ),
                  ),
                if (i.isRx && i.pharmacies.isNotEmpty) ...[
                  const Divider(height: 14),
                  ...i.pharmacies.map((p) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(child: Text(p.pharmacy, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13))),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: p.state.contains('رد') ? const Color(0xFFE4F6EA) : const Color(0xFFFCECEA),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(p.state, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                            ]),
                            if (p.region.isNotEmpty || p.shape.isNotEmpty)
                              Text(
                                [
                                  if (p.region.isNotEmpty) 'المنطقة: ${p.region}',
                                  if (p.shape.isNotEmpty) '${kShapeAr[p.shape] ?? p.shape} — ${p.available}/${p.total} صنف',
                                  if (p.price != null) '${p.price} ج',
                                  if (p.review.isNotEmpty) kReviewAr[p.review] ?? p.review,
                                ].join(' · '),
                                style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                              ),
                          ],
                        ),
                      )),
                ],
              ],
            ),
          ),
          if (open) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (i.isRx) ...[
                    _row('اتبعتت لـ', '${i.sent} صيدلية'),
                    _row('ردّت', '${i.replied}'),
                    _row('رد جزئي', '${i.partialCount}'),
                    _row('رفض', '${i.refused}'),
                    _row('سكتت', '${i.silent}'),
                    _row('انتهت مهلتها', '${i.expired}'),
                    if (i.flag.isNotEmpty) _row('تنبيه المرفق', i.flag),
                  ] else ...[
                    if (i.originLabel.isNotEmpty) _row('نوع الطلب', i.originLabel),
                    _row('المحل / الصيدلية', i.originName.isNotEmpty ? i.originName : (i.pickup.isNotEmpty ? i.pickup : (i.party.isNotEmpty ? i.party : '—'))),
                    if (i.acceptedAt > 0) _row('وقت القبول', _time(i.acceptedAt)),
                    if (i.fareStatus.isNotEmpty) _row('حالة الأجرة', kFareAr[i.fareStatus] ?? i.fareStatus),
                    if (i.offerFee != null) _row('عرض العميل', '${i.offerFee} ج'),
                    if (i.dropoff.isNotEmpty) _row('عنوان التسليم', i.dropoff),
                    if (i.details.isNotEmpty) _row('تفاصيل الطلب', i.details),
                    if (i.pdNote.isNotEmpty) _row('ملاحظة صاحب الطلب', i.pdNote),
                    if (i.region.isNotEmpty) _row('المنطقة', i.region),
                    if (i.stops.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      const Text('محطات الطلب', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                      ...i.stops.map((s) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(children: [
                              Expanded(child: Text(s.shop, style: const TextStyle(fontSize: 12.5))),
                              Text(kStopAr[s.state] ?? s.state, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                              if (s.total != null) ...[const SizedBox(width: 8), Text('${s.total} ج', style: const TextStyle(fontSize: 12))],
                            ]),
                          )),
                    ],
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (i.canAssignCourier)
                        FilledButton.tonalIcon(
                          onPressed: busy ? null : () => _assignCourier(i, transfer: false),
                          icon: const Icon(Icons.person_add_alt_1, size: 18),
                          label: const Text('تعيين مندوب'),
                        ),
                      if (i.canTransferCourier)
                        FilledButton.tonalIcon(
                          onPressed: busy ? null : () => _assignCourier(i, transfer: true),
                          icon: const Icon(Icons.swap_horiz, size: 18),
                          label: const Text('تبديل المندوب'),
                        ),
                      if (i.canReassignCourier)
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => _reassign(i),
                          icon: const Icon(Icons.restart_alt, size: 18),
                          label: const Text('إرجاع للبحث'),
                        ),
                      if (i.canCartAssign)
                        FilledButton.tonalIcon(
                          onPressed: busy ? null : () => _cartAssign(i),
                          icon: const Icon(Icons.person_add_alt_1, size: 18),
                          label: const Text('تعيين مندوب'),
                        ),
                      if (i.canCartComplete)
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => _cartComplete(i),
                          icon: const Icon(Icons.done_all, size: 18),
                          label: const Text('إكمال يدوي'),
                        ),
                      if (i.canCancel)
                        OutlinedButton.icon(
                          onPressed: busy ? null : () => _cancel(i),
                          style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFFB3261E)),
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: const Text('إلغاء'),
                        ),
                      if (i.status == 'completed' || i.status == 'cancelled')
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('الطلب مقفول — للقراءة بس', style: TextStyle(fontSize: 12, color: Colors.black54)),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
