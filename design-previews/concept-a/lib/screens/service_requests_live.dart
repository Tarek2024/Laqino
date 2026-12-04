import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

String _err(Object e) => e is api.ApiError ? e.message : 'تعذّر الاتصال بالسيرفر';

/// طلبات الخدمات (عميل): قايمة طلباتي + طلب جديد + تفاصيل (عروض الأسعار، اختيار، إلغاء، نزاع، تقييم).
class ServiceRequestsPage extends StatefulWidget {
  const ServiceRequestsPage({super.key});
  @override
  State<ServiceRequestsPage> createState() => _ServiceRequestsPageState();
}

class _ServiceRequestsPageState extends State<ServiceRequestsPage> {
  List _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final r = await live.client.myServiceRequests();
      if (mounted) setState(() { _items = r; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = _err(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'طلبات الخدمات'),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: OrangeButton(
            label: 'طلب خدمة جديد',
            icon: Icons.add,
            onTap: () async {
              final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const NewServiceRequestPage()));
              if (ok == true) _load();
            },
          ),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Column(children: [Text(_error!, style: t(13, color: AppColors.muted)), const SizedBox(height: 8), TonalButton(label: 'جرّب تاني', onTap: _load)])),
        if (!_loading && _error == null && _items.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('لسه ما طلبتش أي خدمة', style: t(13, color: AppColors.muted)))),
        for (final m in _items.whereType<Map>())
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppCard(
              key: Key('svc_req_${m['id']}'),
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ServiceRequestDetailPage(id: m['id'] as int)));
                _load();
              },
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${m['type']}', style: titleSm)),
                  Text('${m['status_label'] ?? m['status']}', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                ]),
                const SizedBox(height: 4),
                Text('${m['description']}', style: caption, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ),
      ]),
    );
  }
}

class NewServiceRequestPage extends StatefulWidget {
  const NewServiceRequestPage({super.key});
  @override
  State<NewServiceRequestPage> createState() => _NewServiceRequestPageState();
}

class _NewServiceRequestPageState extends State<NewServiceRequestPage> {
  List _types = [];
  int? _type;
  final _desc = TextEditingController();
  final _addr = TextEditingController();
  final _bmin = TextEditingController();
  final _bmax = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    live.client.serviceTypes().then((l) {
      if (mounted) setState(() => _types = l.whereType<Map>().where((x) => x['is_active'] != 0 && x['is_active'] != false).toList());
    }).catchError((e) {
      if (mounted) setState(() => _error = _err(e));
    });
  }

  Future<void> _send() async {
    final rid = live.currentRegion?.id ?? live.userRegionId;
    if (_type == null) { setState(() => _error = 'اختار نوع الخدمة'); return; }
    if (rid == null) { setState(() => _error = 'اختار منطقتك الأول'); return; }
    if (_desc.text.trim().length < 10) { setState(() => _error = 'اكتب وصف الطلب (10 حروف على الأقل)'); return; }
    final bmin = _bmin.text.trim().isEmpty ? null : num.tryParse(_bmin.text.trim());
    final bmax = _bmax.text.trim().isEmpty ? null : num.tryParse(_bmax.text.trim());
    if ((_bmin.text.trim().isNotEmpty && bmin == null) || (_bmax.text.trim().isNotEmpty && bmax == null)) {
      setState(() => _error = 'الميزانية لازم تكون رقم');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await live.client.createServiceRequest(typeId: _type!, regionId: rid, description: _desc.text.trim(), address: _addr.text.trim(), budgetMin: bmin, budgetMax: bmax);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) setState(() { _busy = false; _error = _err(e); });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const PageHeader(title: 'طلب خدمة جديد'),
        DropdownButtonFormField<int>(
          key: const Key('svc_type'),
          decoration: const InputDecoration(labelText: 'نوع الخدمة'),
          items: [for (final x in _types.whereType<Map>()) DropdownMenuItem(value: x['id'] as int, child: Text('${x['name_ar']}'))],
          onChanged: (v) => setState(() => _type = v),
        ),
        const SizedBox(height: 8),
        TextField(key: const Key('svc_desc'), controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'وصف الطلب')),
        TextField(controller: _addr, decoration: const InputDecoration(labelText: 'العنوان (اختياري)')),
        Row(children: [
          Expanded(child: TextField(controller: _bmin, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ميزانية من'))),
          const SizedBox(width: 8),
          Expanded(child: TextField(controller: _bmax, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'ميزانية لحد'))),
        ]),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: t(13, color: AppColors.red))),
        const SizedBox(height: 12),
        OrangeButton(label: 'ابعت الطلب', onTap: _busy ? null : _send),
      ]),
    );
  }
}

class ServiceRequestDetailPage extends StatefulWidget {
  final int id;
  const ServiceRequestDetailPage({super.key, required this.id});
  @override
  State<ServiceRequestDetailPage> createState() => _ServiceRequestDetailPageState();
}

class _ServiceRequestDetailPageState extends State<ServiceRequestDetailPage> {
  Map? _r;
  Map? _q;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.serviceRequest(widget.id);
      Map? q;
      if (const {'awaiting_quotes', 'quotes_received', 'provider_selected'}.contains('${r['status']}')) {
        try { q = await live.client.serviceQuotes(widget.id); } catch (_) {}
      }
      if (mounted) setState(() { _r = r; _q = q; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Future<void> _do(Future<void> Function() fn, {String? ok}) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (ok != null && mounted) showAppSnack(context, ok);
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e));
    }
    if (mounted) setState(() => _busy = false);
    _load();
  }

  final _rateComment = TextEditingController();

  Future<void> _editRating(Map cur) async {
    var stars = ((cur['stars'] as num?)?.toInt() ?? 5);
    final tx = TextEditingController(text: '${cur['comment'] ?? ''}');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('تعديل التقييم'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 1; i <= 5; i++)
                IconButton(key: Key('svc_edit_star_$i'), icon: Icon(i <= stars ? Icons.star : Icons.star_border, color: AppColors.orange), onPressed: () => set(() => stars = i)),
            ]),
            TextField(key: const Key('svc_edit_comment'), controller: tx, maxLength: 300, decoration: const InputDecoration(hintText: 'تعليق')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
            TextButton(key: const Key('svc_edit_save'), onPressed: () => Navigator.pop(c, true), child: const Text('حفظ')),
          ],
        ),
      ),
    );
    if (ok == true) await _do(() => live.client.updateServiceRating(widget.id, stars, comment: tx.text.trim()), ok: 'اتعدّل التقييم');
  }

  Future<void> _addImage() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 4000000) {
      if (mounted) showAppSnack(context, 'الصورة كبيرة (الحد 4 ميجابايت)');
      return;
    }
    await _do(() => live.client.uploadServiceRequestImage(widget.id, base64Encode(bytes)), ok: 'اترفعت الصورة');
  }

  Widget _imagesCard(Map r) {
    final imgs = ((r['images'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
    final st = '${r['status']}';
    final canEdit = !const {'done', 'cancelled', 'disputed', 'rejected'}.contains(st);
    if (imgs.isEmpty && !canEdit) return const SizedBox.shrink();
    return AppCard(
      key: const Key('svc_images_card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('صور الطلب (${imgs.length}/3)', style: titleSm),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in imgs)
            Stack(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(live.client.serviceRequestImageUrl(widget.id, f),
                    key: Key('svc_img_$f'), width: 80, height: 80, fit: BoxFit.cover,
                    headers: {'Authorization': 'Bearer ${live.client.token}'},
                    errorBuilder: (_, __, ___) => Container(width: 80, height: 80, color: AppColors.bg, child: const Icon(Icons.image_outlined, color: AppColors.muted))),
              ),
              if (canEdit)
                Positioned(
                  top: 0, left: 0,
                  child: InkWell(
                    key: Key('svc_img_del_$f'),
                    onTap: _busy ? null : () => _do(() => live.client.deleteServiceRequestImage(widget.id, f), ok: 'اتحذفت الصورة'),
                    child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)),
                  ),
                ),
            ]),
          if (canEdit && imgs.length < 3)
            InkWell(
              key: const Key('svc_img_add'),
              onTap: _busy ? null : _addImage,
              child: Container(width: 80, height: 80, decoration: BoxDecoration(border: Border.all(color: AppColors.line), borderRadius: BorderRadius.circular(8)), child: const Icon(Icons.add_a_photo_outlined, color: AppColors.orange)),
            ),
        ]),
      ]),
    );
  }

  Future<bool> _confirm(String msg) async =>
      (await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(content: Text(msg), actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
          TextButton(key: const Key('confirm_yes'), onPressed: () => Navigator.pop(c, true), child: const Text('أيوه')),
        ]),
      )) == true;

  Future<void> _dispute() async {
    final tx = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('فتح نزاع'),
        content: TextField(controller: tx, maxLines: 3, decoration: const InputDecoration(labelText: 'سبب النزاع')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('ابعت')),
        ],
      ),
    );
    if (ok == true && tx.text.trim().isNotEmpty) {
      await _do(() => live.client.disputeServiceRequest(widget.id, tx.text.trim()), ok: 'اتفتح النزاع');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    final st = '${r?['status'] ?? ''}';
    return PageScaffold(
      child: ListView(padding: const EdgeInsets.all(16), children: [
        const PageHeader(title: 'تفاصيل الطلب'),
        if (_error != null) Text(_error!, style: t(13, color: AppColors.muted)),
        if (r == null && _error == null) const Center(child: CircularProgressIndicator()),
        if (r != null) ...[
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${r['type']}', style: titleMd)),
                Text('${r['status_label'] ?? st}', key: const Key('svc_status'), style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
              ]),
              const SizedBox(height: 6),
              Text('${r['description']}', style: body),
              if (r['address'] != null && '${r['address']}'.isNotEmpty) Text('العنوان: ${r['address']}', style: caption),
              if (r['budget_min'] != null || r['budget_max'] != null) Text('الميزانية: ${r['budget_min'] ?? ''} - ${r['budget_max'] ?? ''} ج', style: caption),
              if (r['accepted_by'] != null) Text('المقدم: ${r['accepted_by']}', style: titleSm),
              if (r['selected_provider'] != null) Text('اخترت: ${r['selected_provider']} (مستني قبوله)', style: titleSm),
            ]),
          ),
          const SizedBox(height: 12),
          _imagesCard(r),
          if (_q != null && ((_q!['quotes'] as List?) ?? const []).isNotEmpty) ...[
            Text('عروض الأسعار', style: titleSm),
            for (final x in (_q!['quotes'] as List).whereType<Map>())
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: AppCard(
                  child: Row(children: [
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${x['provider_name']} • ${x['price']} ج', style: titleSm),
                      if (x['note'] != null && '${x['note']}'.isNotEmpty) Text('${x['note']}', style: caption),
                    ])),
                    if (_q!['can_select'] == true)
                      TonalButton(label: 'اختار', onTap: _busy ? null : () => _do(() => live.client.selectServiceQuote(widget.id, x['id'] as int), ok: 'اخترت العرض'))
                    else if (x['selected'] == true)
                      Text('المختار', style: t(12, weight: FontWeight.w800, color: AppColors.green)),
                  ]),
                ),
              ),
            const SizedBox(height: 12),
          ],
          if (st == 'open' && r['can_request_quotes'] == true)
            OrangeButton(label: 'اطلب عروض أسعار', onTap: _busy ? null : () => _do(() => live.client.requestServiceQuotes(widget.id), ok: 'وصل طلبك للمقدمين')),
          if (r['can_dispute'] == true) ...[
            const SizedBox(height: 8),
            TonalButton(label: 'فتح نزاع', onTap: _busy ? null : _dispute),
          ],
          if (st == 'done' && r['rating'] is! Map) ...[
            const SizedBox(height: 8),
            Text('قيّم المقدم', style: titleSm),
            TextField(key: const Key('svc_rate_comment'), controller: _rateComment, maxLength: 300, decoration: const InputDecoration(hintText: 'تعليق (اختياري، من غير أرقام تليفون)')),
            Row(children: [
              for (var i = 1; i <= 5; i++)
                IconButton(key: Key('svc_rate_$i'), icon: const Icon(Icons.star_border, color: AppColors.orange), onPressed: _busy ? null : () => _do(() => live.client.rateServiceRequest(widget.id, i, comment: _rateComment.text.trim()), ok: 'شكرًا على تقييمك')),
            ]),
          ],
          if (st == 'done' && r['rating'] is Map) ...[
            const SizedBox(height: 8),
            Text('تقييمك: ${'★' * (((r['rating'] as Map)['stars'] as num?)?.toInt() ?? 0)}${'${(r['rating'] as Map)['comment'] ?? ''}'.isNotEmpty ? ' — ${(r['rating'] as Map)['comment']}' : ''}',
                key: const Key('svc_my_rating'), style: titleSm),
            if ((r['rating'] as Map)['hidden'] == true) Text('الإدارة أخفت تقييمك (تقدر تحذفه بس).', style: caption),
            Row(children: [
              TextButton(key: const Key('svc_rate_edit'), onPressed: _busy || (r['rating'] as Map)['hidden'] == true ? null : () => _editRating(r['rating'] as Map), child: const Text('عدّل التقييم')),
              TextButton(key: const Key('svc_rate_delete'), onPressed: _busy ? null : () async { if (await _confirm('تحذف تقييمك؟')) await _do(() => live.client.deleteServiceRating(widget.id), ok: 'اتحذف التقييم'); }, child: const Text('احذف التقييم')),
            ]),
          ],
          if (const {'open', 'awaiting_quotes', 'quotes_received', 'provider_selected'}.contains(st)) ...[
            const SizedBox(height: 8),
            TonalButton(
              key: const Key('svc_cancel'),
              label: 'إلغاء الطلب',
              icon: Icons.cancel_outlined,
              onTap: _busy ? null : () async { if (await _confirm('تلغي الطلب؟')) await _do(() => live.client.cancelServiceRequest(widget.id), ok: 'الطلب اتلغى'); },
            ),
          ],
        ],
      ]),
    );
  }
}

/// شغل مقدم الخدمة: الطلبات المفتوحة المطابقة + طلباتي (عرض سعر، قبول، تقدّم، إنهاء).
class ServiceJobsPage extends StatefulWidget {
  const ServiceJobsPage({super.key});
  @override
  State<ServiceJobsPage> createState() => _ServiceJobsPageState();
}

class _ServiceJobsPageState extends State<ServiceJobsPage> {
  Map? _d;
  List _ratings = const [];
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await live.client.myServiceJobs();
      List rt = const [];
      try { rt = await live.client.myServiceRatings(); } catch (_) {}
      if (mounted) setState(() { _d = d; _ratings = rt; _error = null; });
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    }
  }

  Future<void> _do(Future<void> Function() fn) async {
    setState(() => _busy = true);
    try { await fn(); } catch (e) { if (mounted) showAppSnack(context, _err(e)); }
    if (mounted) setState(() => _busy = false);
    _load();
  }

  Future<void> _report(Map g) async {
    final tx = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('بلاغ على تقييم'),
        content: TextField(key: const Key('svc_report_reason'), controller: tx, maxLines: 3, maxLength: 300, decoration: const InputDecoration(hintText: 'سبب البلاغ (5 حروف على الأقل)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(key: const Key('svc_report_send'), onPressed: () => Navigator.pop(c, true), child: const Text('ابعت')),
        ],
      ),
    );
    if (ok == true) {
      await _do(() => live.client.reportServiceRating((g['id'] as num).toInt(), tx.text.trim()));
      if (mounted) showAppSnack(context, 'اتبعت البلاغ للإدارة');
    }
  }

  Future<void> _quote(Map j) async {
    final p = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('عرض سعر'),
        content: TextField(controller: p, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'السعر بالجنيه')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('ابعت')),
        ],
      ),
    );
    final price = num.tryParse(p.text.trim());
    if (ok == true) {
      if (price == null || price <= 0) { if (mounted) showAppSnack(context, 'اكتب سعر صحيح'); return; }
      await _do(() => live.client.serviceJobAction(j['id'] as int, 'quote', {'price': price}));
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobs = ((_d?['jobs'] as List?) ?? const []).whereType<Map>().toList();
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'شغل الخدمات'),
        if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, style: t(13, color: AppColors.muted))),
        if (_d == null && _error == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (_d != null && ((_d!['providers'] as List?) ?? const []).isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('حسابك مش مربوط بمقدم خدمة', style: t(13, color: AppColors.muted))),
        if (_d != null && ((_d!['providers'] as List?) ?? const []).isNotEmpty && jobs.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('مفيش طلبات دلوقتي', style: t(13, color: AppColors.muted))),
        for (final j in jobs)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppCard(
              key: Key('svc_job_${j['id']}'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${j['type']} • ${j['region_name'] ?? ''}', style: titleSm)),
                  if (j['status_label'] != null) Text('${j['status_label']}', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                ]),
                Text('${j['description']}', style: caption),
                if (j['mine'] == true && j['customer_name'] != null) Text('العميل: ${j['customer_name']} ${j['customer_phone'] ?? ''}', style: caption),
                if (j['address'] != null && '${j['address']}'.isNotEmpty) Text('العنوان: ${j['address']}', style: caption),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (j['mine'] != true && j['quote_mode'] != true)
                    TonalButton(label: 'اقبل الطلب', onTap: _busy ? null : () => _do(() => live.client.serviceJobAction(j['id'] as int, 'accept'))),
                  if (j['mine'] != true && j['quote_mode'] == true)
                    TonalButton(label: j['my_quote'] == null ? 'ابعت عرض سعر' : 'عدّل عرضك', onTap: _busy ? null : () => _quote(j)),
                  if (j['mine'] != true && j['quote_mode'] == true && j['my_quote'] != null)
                    TonalButton(label: 'اسحب العرض', onTap: _busy ? null : () => _do(() => live.client.serviceJobAction(j['id'] as int, 'withdraw'))),
                  if (j['selected'] == true) TonalButton(label: 'اقبل (اختارك العميل)', onTap: _busy ? null : () => _do(() => live.client.serviceJobAction(j['id'] as int, 'accept'))),
                  if (const {'accepted', 'on_the_way'}.contains('${j['status']}'))
                    TonalButton(label: j['status'] == 'accepted' ? 'في الطريق' : 'بدأت الشغل', onTap: _busy ? null : () => _do(() => live.client.serviceJobAction(j['id'] as int, 'progress', {'status': j['status'] == 'accepted' ? 'on_the_way' : 'in_progress'}))),
                  if (j['status'] == 'in_progress') TonalButton(label: 'خلّصت', onTap: _busy ? null : () => _do(() => live.client.serviceJobAction(j['id'] as int, 'progress', {'status': 'done'}))),
                ]),
              ]),
            ),
          ),
        if (_ratings.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 6), child: Text('تقييمات خدماتي', style: titleSm)),
          for (final g in _ratings.whereType<Map>())
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: AppCard(
                key: Key('svc_rating_${g['id']}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${g['provider_name']} • ${'★' * ((g['stars'] as num?)?.toInt() ?? 0)}', style: titleSm),
                  if ('${g['comment'] ?? ''}'.isNotEmpty) Text('${g['comment']}', style: caption),
                  if (g['hidden'] == true) Text('مخفي بقرار الإدارة', style: caption),
                  if (g['my_report'] != null)
                    Text('بلّغت عنه (${g['my_report']})', style: caption)
                  else if (g['hidden'] != true)
                    TextButton(key: Key('svc_rating_report_${g['id']}'), onPressed: () => _report(g), child: const Text('بلّغ عن التقييم')),
                ]),
              ),
            ),
        ],
      ]),
    );
  }
}
