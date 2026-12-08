import 'package:flutter/material.dart';

import '../api.dart';
import '../labels.dart';
import '../theme.dart';
import '../models.dart';

/// مركز العمليات (طلب المالك 8 ديسمبر 2026): ليستة واحدة للروشتات وطلبات الدليفري وطلبات المندوب
/// من صيدلية/محل وطلبات المنتجات، بفلاتر فوقها وصفوف بتتوسّع في مكانها. كل البيانات من
/// `GET /api/admin/notifications` وكل إجراء من الـendpoints الموجودة.
/// كل النصوص العربية للحالات في `labels.dart` — مفيش خرايط ترجمة جوه الشاشة.
class OpsHubScreen extends StatefulWidget {
  const OpsHubScreen({
    super.key,
    required this.api,
    required this.onSessionExpired,
    this.canAct = true,
    this.onOpenRx,
    this.onOpenOrder,
  });
  final AdminApi api;
  final VoidCallback onSessionExpired;

  /// الأدوار: الموظف (staff) بيشوف قراءة بس — السيرفر بيرفض أزرار التدخل عليه 403.
  final bool canAct;

  /// فتح تاب الروشتات من صف روشتة (الإجراءات الكاملة هناك).
  final VoidCallback? onOpenRx;

  /// فتح تاب الطلبات (سبب الاعتراض وتفاصيله الكاملة هناك).
  final VoidCallback? onOpenOrder;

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
    ['cart', 'طلبات سلة'],
    ['courier', 'طلبات مندوب'],
    ['product', 'طلبات منتجات'],
    ['partial', 'ردود جزئية'],
    ['needs', 'محتاج تدخل'],
  ];

  List<String> get _statusValues {
    if (_kind == 'delivery' || _kind == 'courier') {
      return const ['all', 'searching', 'assigned', 'heading_pickup', 'picked_up', 'collecting', 'heading_customer', 'arrived', 'awaiting_confirmation', 'disputed', 'completed', 'cancelled'];
    }
    if (_kind == 'cart') {
      return const ['all', 'new', 'searching', 'assigned', 'collecting', 'heading_customer', 'arrived', 'completed', 'cancelled'];
    }
    if (_kind == 'rx') {
      // حالات الروشتة + «بحث نواقص» (prescriptions.kind='item')
      return const ['all', 'pending', 'forwarded', 'closed', 'items'];
    }
    if (_kind == 'product') {
      return const ['all', 'new'];
    }
    return const ['all'];
  }

  /// الحالات اللي بنعرضها كفلاتر: اللي موجودة فعلًا في الصفحة (+ المختارة حاليًا)
  /// عشان الصف يفضل قصير ومفيش فلتر بيوعد بحاجة مش موجودة.
  List<String> get _shownStatuses {
    final all = _statusValues;
    if (all.length <= 1) return all;
    final present = <String>{};
    for (final i in (_feed?.items ?? const <FeedItem>[])) {
      if (_matchesKind(i)) present.add(_statusKey(i));
    }
    if (_status != 'all') present.add(_status);
    return all.where((s) => s == 'all' || present.contains(s)).toList();
  }

  /// مفتاح الحالة اللي بيتفلتر بيه — «بحث نواقص» مش حالة في السيرفر لكنه نوع روشتة.
  static String _statusKey(FeedItem i) => (i.isRx && i.rxKind == 'item') ? 'items' : i.status;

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
        return i.isDelivery;
      case 'cart':
        return i.isCart;
      case 'courier':
        return i.isCourierRequest;
      case 'product':
        return i.isProduct;
      case 'partial':
        return i.partial;
      case 'needs':
        return i.needs != null;
      default:
        return true;
    }
  }

  bool _matchesStatus(FeedItem i, String s) {
    if (s == 'all') return true;
    if (s == 'items') return i.isRx && i.rxKind == 'item';
    return i.status == s;
  }

  List<FeedItem> get _visible => (_feed?.items ?? const <FeedItem>[])
      .where(_matchesKind)
      .where((i) => _matchesStatus(i, _status))
      .toList();

  /// عدّاد الفلتر: من `counts` بتاع السيرفر (نفس شرط الفلتر)، ولو المفتاح مش موجود
  /// في الرد بيتحسب من الصفوف بدل ما يبان صفر غلط.
  int _count(String key) {
    final c = _feed?.counts;
    if (c != null && c.containsKey(key)) return c[key]!;
    return (_feed?.items ?? const <FeedItem>[]).where((i) => _matchesCount(i, key)).length;
  }

  static bool _matchesCount(FeedItem i, String key) {
    switch (key) {
      case 'all':
        return true;
      case 'partial':
        return i.partial;
      case 'needs':
        return i.needs != null;
      default:
        return i.kind == key;
    }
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

  /// رقم نسخة الطلب: من الفيد نفسه، ولو مش موجود (سيرفر قديم) بنجيبه من ليستة الطلبات.
  Future<int> _versionOf(FeedItem item) async {
    if (item.version > 0) return item.version;
    try {
      for (final x in await widget.api.orders()) {
        if (x.id == item.id) return x.version;
      }
    } catch (_) {}
    return 0;
  }

  /// تعيين مندوب لطلب دليفري (searching) أو تبديل المندوب (assigned/heading_pickup).
  /// التبديل بياخد رقم نسخة الطلب عشان يمنع تعارض أدمنين — نفس اللي بيبعته تطبيق الطلبات.
  Future<void> _assignCourier(FeedItem item, {required bool transfer}) async {
    setState(() => _working = item.id);
    try {
      final version = await _versionOf(item);
      if (version == 0) {
        _toast('حدّث الصفحة — مفيش رقم نسخة للطلب');
        return;
      }
      var couriers = await widget.api.orderCouriers(item.id);
      if (transfer) {
        // مندوب الطلب الحالي مش اختيار صالح — السيرفر بيرفضه 409
        couriers = couriers
            .where((c) => !(item.courierId > 0 ? c.id == item.courierId : c.name == item.courier))
            .toList();
      }
      if (!mounted) return;
      if (couriers.isEmpty) {
        _toast('مفيش مندوب تاني متاح للطلب #${item.id}');
        return;
      }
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
        () => widget.api.assignOrder(item.id, picked.id, expectedVersion: version, reason: reason),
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

  /// إلغاء: طلب السلة له جدول وأرقام مستقلة عن طلبات التوصيل، فكل نوع بياخد الـendpoint بتاعه.
  /// (خلط الاتنين كان بيلغي طلب توصيل تاني بنفس الرقم.)
  Future<void> _cancel(FeedItem item) async {
    final why = await _askText(
      title: 'إلغاء ${item.isCart ? 'طلب السلة' : 'الطلب'} #${item.id}',
      hint: 'سبب الإلغاء (هيوصل للعميل والمندوب)',
    );
    if (why == null || why.length < 3) {
      _toast('الإلغاء محتاج سبب مكتوب');
      return;
    }
    await _run(
      () => item.isCart ? widget.api.cartCancel(item.id, why) : widget.api.cancelOrder(item.id, why),
      'تم إلغاء الطلب #${item.id}',
    );
  }

  /// إكمال يدوي لطلب توصيل بانتظار تأكيد العميل.
  /// مش متاح على الطلب اللي عليه اعتراض: ده بيتحسم بـ«حسم الاعتراض» عشان يتسجل القرار والعمولة.
  Future<void> _completeManual(FeedItem item) async {
    final why = await _askText(title: 'إكمال يدوي للطلب #${item.id}', hint: 'سبب الإكمال اليدوي (هيتسجل في الأوديت)');
    if (why == null || why.length < 3) {
      _toast('الإكمال اليدوي محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.completeOrder(item.id, why), 'تم إكمال الطلب #${item.id}');
  }

  /// حسم اعتراض العميل: لصالح العميل (العمولة ترجع للمندوب) أو لصالح المندوب (العمولة تفضل).
  Future<void> _resolveDispute(FeedItem item) async {
    final outcome = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('حسم اعتراض الطلب #${item.id}'),
        content: const Text('لصالح العميل = العمولة ترجع للمندوب. لصالح المندوب = العمولة تفضل مخصومة.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          OutlinedButton(onPressed: () => Navigator.pop(ctx, 'customer'), child: const Text('لصالح العميل')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'courier'), child: const Text('لصالح المندوب')),
        ],
      ),
    );
    if (outcome == null || !mounted) return;
    final why = await _askText(title: 'سبب القرار للطلب #${item.id}', hint: 'السبب (هيتسجل في الأوديت)');
    if (why == null || why.length < 3) {
      _toast('حسم الاعتراض محتاج سبب مكتوب');
      return;
    }
    await _run(() => widget.api.resolveDispute(item.id, outcome, why),
        'اتحسم اعتراض الطلب #${item.id} — ${outcome == 'customer' ? 'لصالح العميل' : 'لصالح المندوب'}');
  }

  /// تسليم من المحل: طلب سلة لسه بيتحث عن مندوب والمحل سلّمه بنفسه — إغلاق بدون عمولة.
  Future<void> _shopDelivery(FeedItem item) async {
    final why = await _askText(title: 'تسليم من المحل للطلب #${item.id}', hint: 'ملاحظة التسليم (المحل سلّم الطلب بنفسه)');
    if (why == null || why.length < 3) {
      _toast('تسليم المحل محتاج ملاحظة مكتوبة');
      return;
    }
    await _run(() => widget.api.cartShopDelivery(item.id, reason: why), 'تم تسجيل تسليم الطلب #${item.id} من المحل');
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
              ...couriers.map((c) {
                // نفس منطق شيت طلب التوصيل: الممنوع بيبان وسببه ومش بيتداس عليه.
                // (١) منطقة مش مغطاة (٢) رصيده المتاح أقل من عمولة الطلب
                var blocked = '';
                if (c.coversKnown && !c.coversOrder) {
                  blocked = 'مش بيغطي منطقة الطلب';
                } else if (c.available != null && item.commission > 0 && c.available! < item.commission) {
                  blocked = 'رصيده ${money(c.available)} أقل من عمولة الطلب ${money(item.commission)}';
                }
                return ListTile(
                  dense: true,
                  leading: const Icon(Icons.shopping_basket_outlined),
                  title: Text(c.name),
                  subtitle: Text([
                    if (c.region.isNotEmpty) c.region,
                    if (c.available != null) 'الرصيد المتاح ${money(c.available)}',
                    if (blocked.isNotEmpty) blocked,
                  ].join(' · ')),
                  enabled: blocked.isEmpty,
                  onTap: blocked.isEmpty ? () => Navigator.pop(ctx, c) : null,
                );
              }),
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
    final items = _visible;
    final feed = _feed;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مركز العمليات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    // «محتاج تدخل» هنا نفس رقم حبته بالظبط (نفس الليستة ونفس الشرط)
                    Text(
                      'إجمالي ${feed?.total ?? 0} · معروض ${feed?.items.length ?? 0} · محتاج تدخل ${_count('needs')}',
                      style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                    ),
                    if (feed?.truncated == true)
                      const Text(
                        'فيه أحداث أقدم من آخر 200 لكل نوع — الأرقام على اللي في الصفحة بس',
                        style: TextStyle(fontSize: 11, color: Color(0xFFB26A00)),
                      ),
                  ],
                ),
              ),
              IconButton(onPressed: _busy ? null : _load, icon: const Icon(Icons.refresh), tooltip: 'تحديث'),
            ],
          ),
        ),
        // الفلاتر كلها في Wrap: بتلفّ على سطرين بدل التمرير الأفقي اللي بيقطع الكلام.
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 0),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: _kindFilters.map((f) {
              final sel = _kind == f[0];
              return _Pill(
                label: '${f[1]} (${_count(f[0])})',
                selected: sel,
                onTap: () => setState(() {
                  _kind = f[0];
                  _status = 'all';
                }),
              );
            }).toList(),
          ),
        ),
        if (_shownStatuses.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _shownStatuses.map((s) {
                final sel = _status == s;
                final label = s == 'all' ? 'كل الحالات' : (s == 'items' ? kRxKindAr['item']! : statusLabel(s));
                final n = (_feed?.items ?? const <FeedItem>[]).where(_matchesKind).where((i) => _matchesStatus(i, s)).length;
                return _Pill(
                  label: '$label ($n)',
                  selected: sel,
                  onTap: () => setState(() => _status = s),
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

  /// اسم الجهة في الكارت: طلب السلة محطات (مش محل واحد)، وطلب المنتجات صيدلية.
  static String _partyLabel(FeedItem i) {
    if (i.isCart) return 'المحطات';
    if (i.isProduct) return 'الصيدلية';
    if (i.isCourierRequest) return 'الطلب من';
    return 'المحل';
  }

  /// الأجرة: «لسه ما اتحددتش» غير «بلا أجرة داخل التطبيق» (طلب مندوب من مؤسسة بأجرة صفر معتمدة).
  static String _fareLabel(FeedItem i) {
    if (i.fare != null) return money(i.fare);
    if (i.noFeeInApp) return 'بلا أجرة داخل التطبيق';
    return 'لسه ما اتحددتش';
  }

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
                : i.isProduct
                    ? const Color(0xFF6A1B9A)
                    : const Color(0xFF1B3A6B);
    final kindText = i.isRx && i.rxKind == 'item'
        ? kRxKindAr['item']!
        : (i.isCourierRequest && i.originLabel.isNotEmpty) ? i.originLabel : (kKindAr[i.kind] ?? i.kind);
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
                    child: Text(
                      kindText,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: kindColor),
                    ),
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
                  if (i.phone.isNotEmpty) _row('تليفون العميل', i.phone),
                  _row('صيدليات', i.party.isEmpty ? '—' : i.party),
                  _row('الحالة', statusLabel(i.status)),
                  if (kSearchAr[i.searchState] != null) _row('البحث', kSearchAr[i.searchState]!),
                ] else ...[
                  _row(i.isCourierRequest ? 'صاحب الطلب' : 'العميل', i.customer.isEmpty ? '—' : i.customer),
                  if (i.phone.isNotEmpty) _row('تليفون العميل', i.phone),
                  _row(_partyLabel(i), (i.originName.isNotEmpty ? i.originName : (i.party.isNotEmpty ? i.party : '—'))),
                  _row('الحالة', i.pre ? 'مستني قبول الصيدلية' : statusLabel(i.status)),
                  if (!i.isProduct)
                    _row('المندوب', i.accepted ? (i.courier.isEmpty ? 'اتعيّن' : i.courier) : 'لسه محدش اتعيّن'),
                  if (i.isCart || i.isProduct) _row('قيمة الطلب', money(i.amount)),
                  if (!i.isProduct) _row('الأجرة', _fareLabel(i)),
                  if (i.isCourierRequest && i.pdPrice != null && i.pdPrice! >= 0) _row('السعر المعروض', money(i.pdPrice)),
                ],
                if (i.pre)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text('مستني قبول الصيدلية — مفيش مندوب ولا أزرار تدخل لسه',
                        style: TextStyle(fontSize: 12, color: Color(0xFF6A1B9A), fontWeight: FontWeight.w600)),
                  ),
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
                                  color: p.state.startsWith('رد') ? const Color(0xFFE4F6EA) : const Color(0xFFFCECEA),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(p.state, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                              ),
                            ]),
                            if (p.region.isNotEmpty || p.shape.isNotEmpty || p.at > 0)
                              Text(
                                [
                                  if (p.region.isNotEmpty) 'المنطقة: ${p.region}',
                                  if (p.shape.isNotEmpty) '${kShapeAr[p.shape] ?? p.shape} — ${p.available}/${p.total} صنف',
                                  if (p.price != null) money(p.price),
                                  if (p.review.isNotEmpty) kReviewAr[p.review] ?? p.review,
                                  if (p.pool.isNotEmpty) 'الحجز: ${poolLabel(p.pool)}',
                                  if (p.reservedUntil > 0) 'محجوزة لحد ${_time(p.reservedUntil)}',
                                  if (p.sentAt > 0) 'اتبعتت ${_time(p.sentAt)}',
                                  if (p.at > 0) 'آخر حدث ${_time(p.at)}',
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
                    _row('اطّلعت بلا رد', '${i.seenNoReply}'),
                    _row('انتهت مهلتها', '${i.expired}'),
                    if (i.flag.isNotEmpty) _row('تنبيه المرفق', i.flag),
                  ] else ...[
                    if (i.originLabel.isNotEmpty) _row('نوع الطلب', i.originLabel),
                    if (i.originName.isNotEmpty) _row(_partyLabel(i), i.originName)
                    else if (i.pickup.isNotEmpty) _row(_partyLabel(i), i.pickup)
                    else if (i.party.isNotEmpty) _row(_partyLabel(i), i.party),
                    if (i.acceptedAt > 0) _row('وقت التعيين', _time(i.acceptedAt)),
                    if (i.fare != null && i.fareStatus.isNotEmpty) _row('حالة الأجرة', kFareAr[i.fareStatus] ?? i.fareStatus),
                    if (i.offerFee != null) _row('عرض العميل', money(i.offerFee)),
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
                              if (s.total != null) ...[const SizedBox(width: 8), Text(money(s.total), style: const TextStyle(fontSize: 12))],
                            ]),
                          )),
                    ],
                  ],
                  if (i.farePending)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text('فيه قاومة أجرة معلقة — التعيين والتبديل مقفولين لحد ما تتقفل',
                          style: TextStyle(fontSize: 12, color: Color(0xFFB26A00), fontWeight: FontWeight.w600)),
                    ),
                  if (widget.canAct && !i.isProduct) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if (i.canCompleteManual)
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _completeManual(i),
                            icon: const Icon(Icons.task_alt, size: 18),
                            label: const Text('إكمال يدوي'),
                          ),
                        if (i.canResolveDispute)
                          FilledButton.tonalIcon(
                            onPressed: busy ? null : () => _resolveDispute(i),
                            icon: const Icon(Icons.gavel, size: 18),
                            label: const Text('حسم الاعتراض'),
                          ),
                        if (i.canShopDelivery)
                          OutlinedButton.icon(
                            onPressed: busy ? null : () => _shopDelivery(i),
                            icon: const Icon(Icons.storefront_outlined, size: 18),
                            label: const Text('تسليم من المحل'),
                          ),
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
                  ] else if (!i.isProduct)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text('دورك للقراءة بس — أزرار التدخل للإدارة', style: TextStyle(fontSize: 12, color: Colors.black54)),
                    ),
                  if (i.isRx && widget.onOpenRx != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: widget.onOpenRx,
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('افتح تاب الروشتات للإجراءات'),
                      ),
                    ),
                  if (i.status == 'disputed' && widget.onOpenOrder != null)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        onPressed: widget.onOpenOrder,
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: const Text('سبب الاعتراض في تفاصيل الطلب'),
                      ),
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

/// فلتر على شكل «حبة» مرسومة بإيدينا بدل Chip: بنتحكم في الحشو والارتفاع،
/// فمفيش أي حالة بيحصل فيها قص لنص عربي (ده اللي كان بيحصل مع Chip في المتصفح).
class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(20);
    return Material(
      color: selected ? kNavy : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: selected ? kNavy : const Color(0xFFB9C6DB), width: 1.1),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                const Icon(Icons.check, size: 15, color: Colors.white),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : kNavyDeep,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
