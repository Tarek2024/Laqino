import '../square_image.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../polling.dart';
import '../ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../theme.dart';
import '../live.dart';
import '../cart.dart';
import '../rx_cart_flow.dart';
import 'pharmacy.dart' show rxDeliveryTap;
import '../drafts.dart';
import '../out_of_region.dart';

// Customer side of the prescription cycle, ported 1:1 from main's web
// (static/js/index.js: rx upload, quotes, accept-partial, remaining,
// missing-search, close, delete image, delivery from a reply).
// Every state and number comes from the server (GET /quotes); nothing is assumed.

const rxStageLabels = {
  'review': 'قيد مراجعة الإدارة',
  'at_pharmacies': 'عند الصيدليات',
  'quoted': 'وصلت ردود',
  'closed': 'مغلقة',
  'completed': 'اكتمل — وصلك الرد الكامل',
};
const rxSearchStateLabels = {
  'searching': 'جارٍ البحث لدى الصيدليات',
  'awaiting_partial_approval': 'بانتظار مراجعة الإدارة للردود قبل عرضها',
  'ended_partial': 'انتهى البحث دون عرض كامل',
  'partial_accepted': 'قبلت العرض الجزئي',
  'ended_none': 'انتهى البحث ولم يصل عرض صالح',
};
const rxItemIcons = {
  'available': ('✔', 'متوفر'),
  'needs_confirmation': ('!', 'يحتاج مراجعة'),
  'unavailable': ('✕', 'غير متوفر'),
};

String rxMoney(dynamic v) {
  if (v == null || v == '' || v is! num) return '—';
  final d = double.parse(v.toStringAsFixed(2));
  return d == d.roundToDouble() ? d.round().toString() : d.toString();
}

const rxPartialNote =
    'هذا رد جزئي: الصيدلية عندها بعض الأصناف فقط. تقدر تبحث بنفسك عن الأصناف الناقصة بكتابة اسم الصنف أو تصويره، وده يبدأ بحثًا جديدًا. '
    'ممكن صيدلية ترد بـ٤ أصناف وأخرى بـ٥ ويظهر الأكبر فقط، فتبحث عن الباقي على حدة.';

int _rk(Map x) => x['complete'] == true ? 0 : x['partial'] == true ? 1 : 2;
List<Map> rxSortedQuotes(List l) =>
    [for (final x in l) x as Map]..sort((a, b) => _rk(a).compareTo(_rk(b)));
int? rxBestProvider(List l) {
  final s = rxSortedQuotes(l);
  return s.length > 1 && _rk(s[0]) < 2 ? (s[0]['provider_id'] as num).toInt() : null;
}

Widget rxAuthImage(int fileId, {double? height, BoxFit fit = BoxFit.contain}) => Image.network(
      live.client.prescriptionImageUrl(fileId),
      height: height,
      fit: fit,
      headers: {'Authorization': 'Bearer ${live.client.token}'},
      errorBuilder: (_, __, ___) => Container(
          height: height ?? 80,
          width: height ?? 80,
          color: AppColors.bg,
          child: Icon(Icons.image_outlined, color: AppColors.muted)),
    );

String _err(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

Future<bool> _confirm(BuildContext c, String msg) async =>
    (await showDialog<bool>(
        context: c,
        builder: (ctx) => AppDirectionality(child: AlertDialog(content: Text(msg), actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('إلغاء')),
              FilledButton(
                  key: Key('rx_confirm_ok'),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('موافق')),
            ])))) ==
    true;

/// حد السيرفر للصورة الواحدة 4 ميجا (وبعد فك الترميز)، وبيقبل JPG أو PNG بس.
/// منتقي الصور بيصغّر عادةً، وده حزام أمان: لو الصورة أكبر من الحد أو صيغتها
/// مش من الاتنين، بنفكّها بمحرك فلاتر ونصغّرها ونعيد ترميزها PNG.
const _rxImageLimit = 3800000;

Future<String> _b64(XFile x) async => base64Encode(await _rxImageBytes(await x.readAsBytes()));

Future<Uint8List> _rxImageBytes(Uint8List raw) async {
  final isJpg = raw.length > 2 && raw[0] == 0xFF && raw[1] == 0xD8;
  final isPng = raw.length > 3 && raw[0] == 0x89 && raw[1] == 0x50;
  if ((isJpg || isPng) && raw.length <= _rxImageLimit) return raw;
  for (final w in const [1600, 1200, 900, 700]) {
    try {
      final codec = await ui.instantiateImageCodec(raw, targetWidth: w);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (png == null) continue;
      final out = png.buffer.asUint8List();
      if (out.length <= _rxImageLimit) return out;
    } catch (_) {
      // صيغة مش قادرين نفكّها هنا: بنرفع الأصل والسيرفر بيرد برسالته الواضحة.
      break;
    }
  }
  return raw;
}

// ───────────────────────── upload ─────────────────────────

class RxUploadScreen extends StatefulWidget {
  final String initialKind; // 'rx' | 'item'
  final List<XFile> initialFiles; // e.g. from the camera flow / tests
  const RxUploadScreen({super.key, this.initialKind = 'rx', this.initialFiles = const []});
  @override
  State<RxUploadScreen> createState() => _RxUploadScreenState();
}

class _RxUploadScreenState extends State<RxUploadScreen> {
  late String _kind = widget.initialKind;
  final List<XFile> _files = [];
  /// قراءة البايتات مرة لكل ملف — كانت بتتعمل في build فبتتكرر مع كل إعادة بناء.
  final Map<XFile, Future<Uint8List>> _fileBytes = {};
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _files.addAll(widget.initialFiles.take(5));
    // مسودة الروشتة: الملاحظة بترجع لو خرج ورجع قبل الإرسال.
    Draft.bind('rx_note', _note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_files.length >= 5) {
      showAppSnack(context, 'الحد الأقصى 5 صور للطلب الواحد');
      return;
    }
    final picked = await ImagePicker().pickMultiImage(maxWidth: 1600, imageQuality: 80);
    if (!mounted) return;
    setState(() {
      for (final x in picked) {
        if (_files.length >= 5) {
          showAppSnack(context, 'الحد الأقصى 5 صور للطلب الواحد');
          break;
        }
        _files.add(x);
      }
    });
  }

  /// Test hook / camera: add an already-picked file.
  void addFile(XFile x) => setState(() => _files.add(x));

  Future<void> _send() async {
    if (_busy) return;
    if (_files.isEmpty) {
      showAppSnack(context, 'اختر صورة أولًا', icon: Icons.info_outline);
      return;
    }
    final region = live.activeRegionId;
    if (region == null) {
      showAppSnack(context, 'اختر منطقتك من الصفحة الرئيسية أولًا', icon: Icons.info_outline);
      return;
    }
    setState(() => _busy = true);
    try {
      final ids = <int>[];
      for (final f in _files) {
        ids.add(await live.client.uploadFileBase64(await _b64(f)));
      }
      await live.client.createPrescription(
          fileIds: ids, regionId: region, note: _note.text.trim(), kind: _kind);
    } catch (e) {
      if (mounted) showAppSnack(context, _err(e), icon: Icons.error_outline);
      if (mounted) setState(() => _busy = false);
      return;
    }
    if (mounted) setState(() => _busy = false);
    // الطلب اتبعت خلاص (201): تحديث قايمة الروشتات مش جزء من الإرسال، وفشله
    // مايظهرش كأن الإرسال فشل — كان بيخلي المستخدم يبعت تاني ويتكرر الطلب.
    try {
      await live.loadPharmacy();
    } catch (_) {}
    if (!mounted) return;
    await Draft.clear(const ['rx_note']);
    if (!mounted) return;
    showAppSnack(context, 'تم إرسال الطلب.', icon: Icons.check_circle_outline);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final n = _files.length;
    final isItem = _kind == 'item';
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          foregroundColor: AppColors.navy,
          title: Text('ارفع روشتة', style: t(17, weight: FontWeight.w800, color: AppColors.heading))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          for (final k in const [('rx', 'روشتة'), ('item', 'صورة صنف')])
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: ChoiceChip(
                      key: Key('rx_kind_${k.$1}'),
                      label: Center(child: Text(k.$2)),
                      selected: _kind == k.$1,
                      onSelected: (_) => setState(() => _kind = k.$1),
                    ))),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (var i = 0; i < _files.length; i++)
            Stack(children: [
              ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FutureBuilder(
                      future: _fileBytes.putIfAbsent(_files[i], () => _files[i].readAsBytes()),
                      builder: (_, s) => s.hasData
                          ? SquareImage.memory(s.data!, width: 90, height: 90, )
                          : const SizedBox(width: 90, height: 90))),
              Positioned(
                  top: 0,
                  left: 0,
                  child: GestureDetector(
                      key: Key('rx_remove_$i'),
                      onTap: () => setState(() => _files.removeAt(i)),
                      child: const CircleAvatar(
                          radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 14, color: Colors.white)))),
            ]),
          OutlinedButton.icon(
              key: const Key('rx_add_image'),
              onPressed: n >= 5 ? null : _pick,
              icon: const Icon(Icons.add_a_photo_outlined),
              label: Text(n == 0 ? 'اختر صورة' : '+ صورة أخرى')),
        ]),
        const SizedBox(height: 12),
        TextField(
          key: const Key('rx_note'),
          controller: _note,
          maxLength: 300,
          maxLines: 3,
          decoration: InputDecoration(
              hintText: tr('ملاحظة اختيارية للصيدلية'),
              filled: true,
              fillColor: AppColors.card,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 52,
          child: FilledButton(
              key: const Key('rx_submit'),
              onPressed: _busy ? null : _send,
              style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
              child: Text(_busy
                  ? '...'
                  : trArgs('ابعت {0} ({1} {2})', [isItem ? 'صورة الصنف' : 'الروشتة', n, n == 1 ? 'صورة' : 'صور']))),
        ),
      ]),
    );
  }
}

// ───────────────────────── detail (quotes, search, actions) ─────────────────────────

class RxDetailScreen extends StatefulWidget {
  final int id;
  const RxDetailScreen({super.key, required this.id});
  @override
  State<RxDetailScreen> createState() => _RxDetailScreenState();
}

class _RxDetailScreenState extends State<RxDetailScreen> {
  api.Prescription? _rx;
  Map? _q;
  String? _loadErr;
  String _msg = '';
  bool _loading = true;
  AdaptivePoller? _poll;
  bool _lastOk = true;

  @override
  void initState() {
    super.initState();
    _load();
    // الروشتة المفتوحة بس هي اللي بتتسأل: ثانيتين، وبطء بعد الأخطاء.
    _poll = AdaptivePoller(
      tick: () async {
        await _load(silent: true);
        return _lastOk;
      },
      hasLive: _hasLive,
    )..start();
  }

  @override
  void dispose() {
    _poll?.dispose();
    super.dispose();
  }

  static const _doneStages = {'closed', 'expired', 'cancelled', 'canceled'};

  /// الروشتة لسه مفتوحة؟ لو اتقفلت مفيش داعي نسأل كل شوية.
  bool _hasLive() => _rx != null && !_doneStages.contains(_rx!.status);

  Future<void> _load({bool silent = false}) async {
    try {
      final all = await live.client.prescriptions();
      live.prescriptions = all;
      final rx = all.where((r) => r.id == widget.id).cast<api.Prescription?>().firstWhere((_) => true, orElse: () => null);
      Map? q;
      // الردود بنجيبها حتى لو الروشتة اتقفلت: الإشعار بيفتح الشاشة دي
      // مباشرةً، وكانت بتطلع فاضية من غير الرد لو الحالة closed.
      if (rx != null) {
        try {
          q = await live.client.prescriptionQuotes(widget.id);
        } catch (_) {}
      }
      if (!mounted) return;
      setState(() {
        _rx = rx;
        _q = q;
        _loadErr = rx == null ? 'غير موجود' : null;
        _loading = false;
      });
      _lastOk = true;
      if (_hasLive()) _poll?.kick();
    } catch (e) {
      _lastOk = false;
      if (mounted && !silent) setState(() {
        _loadErr = _err(e);
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<String?> Function() f) async {
    try {
      final m = await f();
      if (!mounted) return;
      setState(() => _msg = m ?? '');
    } catch (e) {
      if (!mounted) return;
      setState(() => _msg = _err(e));
      showAppSnack(context, _err(e), icon: Icons.error_outline);
    }
    await _load(silent: true);
  }

  Future<void> _acceptPartial(int pid) async {
    if (!await _confirm(context, 'قبول هذا العرض الجزئي؟ هذا لا يعني شراء الأدوية تلقائيًا، ولن يُغلق الطلب.')) return;
    await _run(() async => (await live.client.prescriptionAcceptPartial(widget.id, pid))['message']?.toString() ?? 'تم قبول العرض');
  }

  Future<void> _remaining() async {
    if (!await _confirm(context, 'إرسال الطلب لصيدلية أخرى للبحث عن باقي الأصناف؟')) return;
    await _run(() async => (await live.client.prescriptionRemaining(widget.id))['message']?.toString() ?? 'تم تحديث الطلب');
  }

  /// «أضف للسلة» من رد كامل في شاشة تفاصيل الروشتة (نفس اللي في شاشة
  /// الرد). السيرفر بيحط الرد كمحطة صيدلية جوه سلة الطلب.
  bool _cartBusy = false;
  Future<void> _addToCart(int rxId, int providerId) async {
    if (_cartBusy) return;
    setState(() => _cartBusy = true);
    var retried = false;
    while (true) {
      try {
        await live.client.cartRxReply(rxId, providerId);
        await syncRxCartMirror(); // بادج السلة يعدّ الروشتة من غير ما السلة تتفتح
        if (mounted) showAppSnack(context, 'الرد اتضاف للسلة', icon: Icons.check_circle_outline);
        break;
      } on api.ApiError catch (e) {
        // OUT_OF_REGION (403): الصيدلية في منطقة تانية — نفس حوار التحويل،
        // وبعد التحويل محاولة واحدة تانية.
        if (!retried && mounted && await showOutOfRegionDialog(context, e)) {
          retried = true;
          continue;
        }
        if (mounted) {
          showAppSnack(context,
              e.status == 404 ? 'سلة الروشتات مقفولة على السيرفر دلوقتي' : e.message,
              icon: Icons.error_outline);
        }
        break;
      } catch (_) {
        if (mounted) showAppSnack(context, 'تعذّر الاتصال بالسيرفر', icon: Icons.error_outline);
        break;
      }
    }
    if (mounted) setState(() => _cartBusy = false);
  }

  Future<void> _close() async {
    if (!await _confirm(context, 'إغلاق الروشتة؟ لن تصلك تسعيرات جديدة وستُسحب من الصيدليات (عدا من طلبت منها توصيلًا).')) return;
    await _run(() async {
      await live.client.prescriptionClose(widget.id);
      return null;
    });
  }

  Future<void> _deleteImage(int fileId) async {
    if (!await _confirm(context, 'حذف صورة الروشتة نهائيًا؟')) return;
    await _run(() async {
      await live.client.deleteFile(fileId);
      return null;
    });
  }

  Future<void> _missing() async {
    // قائمة الأصناف الناقصة جاية من أفضل عرض جزئي: غير المتوفر + اللي حالته
    // لسه ما اتحسمتش — نفس اللي الشاشة بتقوله فوق، بدل ما يكتبه بإيده تاني.
    final b = _q?['best_partial'] as Map?;
    final miss = <Map>[
      for (final k in const ['unavailable', 'undecided'])
        for (final i in ((b?[k] as List?) ?? const []))
          if (i is Map && '${i['name'] ?? ''}'.trim().length >= 2)
            {'name': '${i['name']}'.trim(), 'qty': i['qty'] ?? 1},
    ];
    final r = await showDialog<_MissingInput>(
        context: context,
        builder: (_) => _MissingDialog(missing: miss, pharmacy: b?['pharmacy']?.toString()));
    if (r == null || !mounted) return;
    await _run(() async {
      List<int>? fids;
      if (r.photo != null) fids = [await live.client.uploadFileBase64(await _b64(r.photo!))];
      final res = await live.client.prescriptionMissingSearch(widget.id,
          items: r.items.isEmpty ? null : r.items, note: r.extra, fileIds: fids);
      final n = r.items.length;
      return res['provider_assigned'] == true
          ? (n > 1
              ? trArgs('بدأ البحث عن {0} أصناف ناقصة — نفس نظام التوزيع والحجز والمهلة.', [n])
              : 'بدأ البحث عن الصنف الناقص — نفس نظام التوزيع والحجز والمهلة.')
          : 'تم إنشاء البحث، لكن لا توجد صيدلية متاحة حاليًا؛ يمكنك مراجعة سجل الطلب.';
    });
  }

  Widget _offerCard(int rxId, api.RxOffer o) => _card([
        Text(o.pharmacy, style: bodyBold),
        Text(
            '${tr(o.status == 'available' ? 'متوفر' : o.status == 'needs_confirmation' ? 'يحتاج تأكيد' : 'غير متوفر')}${o.price != null ? ' — ${rxMoney(o.price)}${moneySuffix()}' : ''}',
            style: caption),
        if (o.status == 'available') ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
                child: SizedBox(
                    height: 40,
                    child: FilledButton(
                        key: Key('rx_offer_cart_${o.providerId}'),
                        onPressed: _cartBusy ? null : () => _addToCart(rxId, o.providerId),
                        style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                        child: const Text('أضف للسلة')))),
            const SizedBox(width: 8),
            Expanded(
                child: SizedBox(
                    height: 40,
                    child: OutlinedButton(
                        key: Key('rx_offer_deliver_${o.providerId}'),
                        onPressed: () => rxDeliveryTap(context,
                            sourceId: rxId, providerId: o.providerId, pharmacy: o.pharmacy),
                        child: const Text('اطلب دليفري')))),
          ]),
        ],
      ]);

  Widget _card(List<Widget> c, {Color? color, Key? key}) => Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: color ?? AppColors.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c));

  Widget _badge(Map x) {
    final complete = x['complete'] == true, partial = x['partial'] == true;
    final txt = complete ? 'كامل' : partial ? 'جزئي' : ({'available': 'كامل', 'needs_confirmation': 'يحتاج تأكيد', 'unavailable': 'غير متوفر'}['${x['status']}'] ?? 'غير متوفر');
    final col = complete ? AppColors.green : partial ? AppColors.orange : AppColors.red;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        decoration: BoxDecoration(color: col.withValues(alpha: .12), borderRadius: BorderRadius.circular(999)),
        child: Text(txt, style: t(12, weight: FontWeight.w800, color: col)));
  }

  String _partialLine(List l) => [
        for (final i in l)
          '${(i as Map)['name']} ×${i['qty']}${i['unit_price'] != null ? ' = ${rxMoney((i['qty'] as num) * (i['unit_price'] as num))}${moneySuffix()}' : ''}'
      ].join(sep());

  Widget _searchBox(Map q, int id) {
    final st = q['search_state'];
    if (st == null || st == 'not_enabled' || st == 'complete') return const SizedBox.shrink();
    final b = q['best_partial'] as Map?;
    return _card([
      Text(trArgs('حالة البحث: {0}', [rxSearchStateLabels[st] ?? '']), style: bodyBold),
      if (b != null) ...[
        const SizedBox(height: 6),
        Text(trArgs('أفضل عرض جزئي: {0}{1}', [b['pharmacy'], b['price'] != null ? trArgs(' — إجمالي المؤكد {0} ج', [b['price']]) : '']), style: bodyBold),
        Text(trArgs('مؤكد التوافر: {0}', [(b['confirmed'] as List).isNotEmpty ? _partialLine(b['confirmed']) : '—']), style: caption),
        if ((b['unavailable'] as List).isNotEmpty) Text(trArgs('غير متوفر: {0}', [_partialLine(b['unavailable'])]), style: caption),
        if ((b['undecided'] as List).isNotEmpty) Text(trArgs('لم تُحسم حالته (يحتاج مراجعة): {0}', [_partialLine(b['undecided'])]), style: caption),
        Text('قبول العرض لا يعني شراء الأدوية تلقائيًا، ويمكنك متابعة البحث عن الأصناف الناقصة بعده.', style: caption),
        SizedBox(height: 6),
        if (st == 'partial_accepted')
          Text('✔ قبلت هذا العرض', style: t(13, weight: FontWeight.w800, color: AppColors.green))
        else
          SizedBox(
              width: double.infinity,
              child: FilledButton(
                  key: Key('rx_accept_partial'),
                  onPressed: () => _acceptPartial((b['provider_id'] as num).toInt()),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
                  child: const Text('قبول هذا العرض الجزئي'))),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final rx = _rx;
    final q = _q;
    final closed = rx?.status == 'closed';
    Widget content;
    if (_loading) {
      content = const Center(child: CircularProgressIndicator());
    } else if (rx == null) {
      content = Center(child: Text(_loadErr ?? 'غير موجود', style: bodyBold));
    } else {
      final quotes = (q?['quotes'] as List?) ?? const [];
      final pharmacies = (q?['pharmacies'] as List?) ?? const [];
      final routing = q?['routing_state'];
      final exhausted = routing == 'exhausted' || routing == 'unavailable';
      final best = rxBestProvider(quotes);
      // قرار المالك: البحث عن الناقص متاح دايمًا لما يكون فيه رد جزئي، مش بس بعد
      // ما البحث يقفل — الرد الجزئي نفسه معناه إن فيه أصناف ناقصة.
      final hasPartialQuote = quotes.any((x) => (x as Map)['partial'] == true && x['complete'] != true);
      // رد كامل = مفيش أصناف ناقصة، فمفيش «ابحث عن الناقص» ولا «إرسال
      // الأصناف الناقصة لصيدلية تانية». الحالة من السيرفر (complete على الرد
      // أو completed/aggregate_status) — مش من نص الرد.
      final hasCompleteQuote = quotes.any((x) => (x as Map)['complete'] == true) ||
          q?['completed'] == true ||
          q?['aggregate_status'] == 'complete';
      final awaitingReply = q?['awaiting_reply'] == true;
      final hasReply = q?['has_reply'] == true;
      final canMissing = q != null &&
          (exhausted || hasPartialQuote || const ['ended_partial', 'partial_accepted', 'ended_none'].contains(q['search_state'])) &&
          !hasCompleteQuote;
      final children = (q?['child_searches'] as List?) ?? const [];
      content = RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (_msg.isNotEmpty) _card([Text(_msg, key: const Key('rx_msg'), style: bodyBold)], color: AppColors.greenSoft),
          _card([
            Text('${tr(rx.kind == 'item' ? 'صورة صنف #' : 'روشتة #')}${rx.id}', style: titleSm),
            Text(rxStageLabels[rx.stage] ?? 'قيد مراجعة الإدارة', key: const Key('rx_stage'), style: bodyBold),
            if (rx.imageIds.length > 1) Text(trArgs('({0} صور)', [rx.imageIds.length]), style: caption),
            if (pharmacies.isNotEmpty)
              Text(
                  trArgs('أُرسلت إلى {0} صيدلية — اطّلعت {1} — ردّت {2}', [pharmacies.length, pharmacies.where((p) => (p as Map)['seen'] == true).length, pharmacies.where((p) => (p as Map)['quoted'] == true).length]),
                  style: caption),
          ]),
          if (closed)
            // الروشتة المقفولة: الردود المعتمدة بتظهر بنفس كارت الرد
            // (بالزراير) — الإشعار بيفتح الشاشة دي، فلازم تلاقي الرد هنا.
            for (final o in rx.offers) _offerCard(rx.id, o)
          else ...[
            if (quotes.isEmpty) ...[
              _card([
                Text(
                    hasReply
                        ? (rx.stage == 'completed'
                            ? 'وصل الرد الكامل'
                            : 'وصل رد على الروشتة — راجع الردود تحت')
                        : awaitingReply
                            ? 'بنستنى الرد'
                            : exhausted
                                ? 'تعذّر العثور على صيدلية مشاركة مناسبة لاستكمال الطلب.'
                                : q?['no_reply'] == true
                                    ? 'لم يصل رد خلال المهلة المحددة. يمكنك إغلاق الطلب أو المحاولة لاحقًا.'
                                    : q?['pending_review'] == true
                                        ? 'وصلت ردود وتُراجعها الإدارة قبل أن تظهر لك'
                                        : 'في انتظار تسعيرات الصيدليات',
                    key: const Key('rx_reply_state'),
                    style: body)
              ]),
              // الردود المعتمدة من قايمة السيرفر (rx.offers) بتتعرض هنا كمان:
              // لو quotes مرجعتش (بعد إغلاق الوصول) الشاشة ما تفضلش فاضية
              // والإشعار يفتح صفحة من غير رد.
              if (rx.offers.isNotEmpty)
                for (final o in rx.offers) _offerCard(rx.id, o),
            ] else ...[
              for (final x in rxSortedQuotes(quotes))
                InkWell(
                    key: Key('rx_quote_${x['provider_id']}'),
                    onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => AppDirectionality(child: RxQuoteDetailScreen(rxId: rx.id, quote: x)))).then((_) => _load(silent: true)),
                    child: _card([
                      if (best != null && x['provider_id'] == best) Text('★ الأكمل', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                      Row(children: [Expanded(child: Text('${x['pharmacy']}', style: bodyBold)), _badge(x)]),
                      Text('${rxMoney(x['price'])}${x['price'] != null ? moneySuffix() : ''}', style: titleSm),
                      Text('${x['scope_label'] ?? 'رد على الروشتة'}', style: caption),
                      if (x['delivery_order_id'] != null) Text(trArgs('تم طلب التوصيل (طلب #{0})', [x['delivery_order_id']]), style: caption),
                      if (x['partial'] == true && x['complete'] != true) ...[
                        const SizedBox(height: 4),
                        Text(rxPartialNote, key: Key('rx_partial_note_${x['provider_id']}'), style: caption),
                      ],
                      // رد كامل (complete=true من السيرفر): الطلب متاح من غير
                      // بحث عن ناقص — الزرارين دول بس.
                      if (x['complete'] == true) ...[
                        const SizedBox(height: 8),
                        Row(children: [
                          Expanded(
                              child: SizedBox(
                                  height: 40,
                                  child: FilledButton(
                                      key: Key('rx_add_cart_${x['provider_id']}'),
                                      onPressed: _cartBusy
                                          ? null
                                          : () => _addToCart(rx.id, (x['provider_id'] as num).toInt()),
                                      style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                                      child: const Text('أضف للسلة')))),
                          const SizedBox(width: 8),
                          Expanded(
                              child: SizedBox(
                                  height: 40,
                                  child: OutlinedButton(
                                      key: Key('rx_deliver_${x['provider_id']}'),
                                      onPressed: () => rxDeliveryTap(context,
                                          sourceId: rx.id,
                                          providerId: (x['provider_id'] as num).toInt(),
                                          pharmacy: '${x['pharmacy']}'),
                                      child: const Text('اطلب دليفري')))),
                        ]),
                      ],
                    ])),
              if (q?['aggregate_status'] == 'complete')
                Text('تأكد توافر جميع الأصناف عبر الردود المعتمدة. طلب التوصيل متاح من صيدلية أكدت الأصناف المطلوبة في رد واحد.', style: caption),
              if (exhausted)
                Text('تعذّر استكمال الأصناف الناقصة من الصيدليات المشاركة. الردود السابقة محفوظة.', style: t(13, color: AppColors.red)),
            ],
            if (q != null) _searchBox(q, rx.id),
          ],
          if (children.isNotEmpty)
            _card([
              Text('عمليات البحث السابقة عن النواقص', style: bodyBold),
              for (final c in children)
                Text(
                    trArgs('بحث #{0} — {1}{2}', [(c as Map)['id'], c['status'] == 'closed' ? 'مغلق' : c['status'] == 'forwarded' ? 'تم إرساله للصيدليات' : 'قيد المعالجة', c['search_kind'] == 'item_photo' ? ' — بصورة صنف' : ' — بأسماء مكتوبة']),
                    style: caption),
            ]),
          if (!closed && canMissing)
            OutlinedButton(
                key: Key('rx_missing'),
                onPressed: _missing,
                child: Text('ابحث عن الأصناف الناقصة (علّم من القائمة أو اكتب اسمه أو ارفع صورته)')),
          if (!closed && q?['remaining_enabled'] == true && !hasCompleteQuote)
            OutlinedButton(
                key: Key('rx_remaining'),
                onPressed: _remaining,
                child: Text('إرسال الأصناف الناقصة لصيدلية أخرى')),
          if (!closed)
            OutlinedButton(key: Key('rx_close'), onPressed: _close, child: const Text('إغلاق الروشتة')),
          const SizedBox(height: 8),
          for (var n = 0; n < rx.imageIds.length; n++) ...[
            SizedBox(height: 120, child: rxAuthImage(rx.imageIds[n])),
            TextButton(
                key: Key('rx_delimg_${rx.imageIds[n]}'),
                onPressed: () => _deleteImage(rx.imageIds[n]),
                child: Text(trArgs('حذف الصورة {0}', [rx.imageIds.length > 1 ? n + 1 : '']), style: t(13, weight: FontWeight.w700, color: AppColors.red))),
          ],
        ]),
      );
    }
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          foregroundColor: AppColors.navy,
          title: Text('تفاصيل الطلب', style: t(17, weight: FontWeight.w800, color: AppColors.heading))),
      body: content,
    );
  }
}

class _MissingInput {
  final List<Map> items;
  final String extra;
  final XFile? photo;
  _MissingInput(this.items, this.extra, this.photo);
}

class _MissingDialog extends StatefulWidget {
  /// أصناف الرد الجزئي الناقصة (غير متوفرة أو لسه محتاجة مراجعة): بتظهر
  /// كقائمة معلّمة جاهزة، فالعميل يعلّم على اللي عايزه بدل ما يكتب الأسماء تاني.
  final List<Map> missing;
  final String? pharmacy;
  _MissingDialog({this.missing = const [], this.pharmacy});
  @override
  State<_MissingDialog> createState() => _MissingDialogState();
}

class _MissingDialogState extends State<_MissingDialog> {
  late final List<bool> _pick = [for (final _ in widget.missing) true];
  late final List<TextEditingController> _pickQty = [
    for (final m in widget.missing) TextEditingController(text: '${m['qty'] ?? 1}')
  ];
  final _name = TextEditingController(), _qty = TextEditingController(text: '1'), _extra = TextEditingController();
  XFile? _photo;
  String? _err;

  @override
  void dispose() {
    for (final c in _pickQty) {
      c.dispose();
    }
    _name.dispose();
    _qty.dispose();
    _extra.dispose();
    super.dispose();
  }

  /// كل الأصناف اللي هيتبعتوا في طلب واحد: المعلّمة من القائمة + المكتوب بإيده.
  List<Map> _collect() {
    final out = <Map>[];
    for (var i = 0; i < widget.missing.length; i++) {
      if (!_pick[i]) continue;
      final nm = '${widget.missing[i]['name'] ?? ''}'.trim();
      if (nm.length < 2) continue;
      out.add({
        'name': nm,
        'qty': (int.tryParse(_pickQty[i].text.trim()) ?? 1).clamp(1, 99),
        'item_status': 'unavailable'
      });
    }
    final nm = _name.text.trim();
    if (nm.isNotEmpty) {
      out.add({
        'name': nm,
        'qty': (int.tryParse(_qty.text.trim()) ?? 1).clamp(1, 99),
        'item_status': 'unavailable'
      });
    }
    return out;
  }

  void _send() {
    final items = _collect();
    if (items.isEmpty && _photo == null) {
      setState(() => _err = 'علّم على صنف من القائمة أو اكتب اسمه أو ارفع صورته');
      return;
    }
    if (items.any((i) => '${i['name']}'.length < 2)) {
      setState(() => _err = 'اسم الصنف لازم يكون حرفين على الأقل');
      return;
    }
    if (items.length > 30) {
      setState(() => _err = 'الحد الأقصى 30 صنف في البحث الواحد');
      return;
    }
    Navigator.pop(context, _MissingInput(items, _extra.text.trim(), _photo));
  }

  @override
  Widget build(BuildContext context) {
    // dependency على نطاق اللغة: نص الـdialog بيتحسب هنا وبيتبعت كخاصية.
    AppLangScope.of(context);
    return AppDirectionality(child: AlertDialog(
          title: const Text('الأصناف الناقصة'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (widget.missing.isNotEmpty) ...[
                Text(
                    (widget.pharmacy == null || widget.pharmacy!.isEmpty)
                        ? 'علّم على الأصناف اللي عايز تبحث عنها:'
                        : trArgs('علّم على الأصناف اللي عايز تبحث عنها من رد {0}:', [widget.pharmacy]),
                    style: caption),
                for (var i = 0; i < widget.missing.length; i++)
                  Row(children: [
                    Checkbox(
                        key: Key('rx_missing_pick_$i'),
                        activeColor: AppColors.navy,
                        value: _pick[i],
                        onChanged: (v) => setState(() => _pick[i] = v ?? false)),
                    Expanded(child: Text('${widget.missing[i]['name']}', style: body)),
                    SizedBox(
                        width: 64,
                        child: TextField(
                            key: Key('rx_missing_pick_qty_$i'),
                            controller: _pickQty[i],
                            keyboardType: TextInputType.number,
                            decoration:
                                InputDecoration(labelText: tr('الكمية')))),
                  ]),
                const Divider(),
              ],
              TextField(
                  key: const Key('rx_missing_name'),
                  controller: _name,
                  maxLength: 80,
                  decoration: InputDecoration(
                      labelText: tr(widget.missing.isEmpty
                          ? 'اسم الصنف الناقص (أو اتركه فارغًا لو هترفع صورته فقط)'
                          : 'اسم صنف تاني (اختياري)'))),
              TextField(
                  key: const Key('rx_missing_qty'),
                  controller: _qty,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr('الكمية'))),
              TextField(
                  key: const Key('rx_missing_extra'),
                  controller: _extra,
                  maxLength: 200,
                  decoration: InputDecoration(labelText: tr('تفاصيل إضافية (اختياري)'))),
              OutlinedButton.icon(
                  key: const Key('rx_missing_photo'),
                  onPressed: () async {
                    final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 80);
                    if (x != null) setState(() => _photo = x);
                  },
                  icon: Icon(Icons.add_a_photo_outlined),
                  label: Text(_photo == null ? 'إرفاق صورة واضحة للصنف' : 'تم اختيار صورة')),
              if (_err != null) Text(_err!, style: t(12, color: AppColors.red)),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text('إلغاء')),
            FilledButton(
                key: Key('rx_missing_send'),
                onPressed: _send,
                style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
                child: const Text('ابدأ البحث')),
          ],
        ),
      );
  }
}

// ───────────────────────── one pharmacy's quote ─────────────────────────

class RxQuoteDetailScreen extends StatefulWidget {
  final int rxId;
  final Map quote;
  const RxQuoteDetailScreen({super.key, required this.rxId, required this.quote});
  @override
  State<RxQuoteDetailScreen> createState() => _RxQuoteDetailScreenState();
}

class _RxQuoteDetailScreenState extends State<RxQuoteDetailScreen> {
  // قرار المالك (10:45 ص): كل الطلبات بتمر على السلة. رد الصيدلية بيتضاف للسلة
  // كمحطة صيدلية (cart_rx.py) — يقدر يبقى لوحده أو مع أكل من مطاعم تانية في
  // نفس الطلب. زرار التوصيل القديم (مسار main) باقي زي ما هو تحت.
  bool _inCart = false;
  bool _busy = false;
  /// سلة الروشتات مفتوحة على السيرفر؟ null = لسه ما اتأكدتش. لو مقفولة
  /// بنخفي زر الإضافة ونقول السبب بدل ما الزرار يفشل بـ404.
  bool? _rxCartOn;

  int get _pid => (widget.quote['provider_id'] as num).toInt();

  @override
  void initState() {
    super.initState();
    _checkCart();
  }

  Future<void> _checkCart() async {
    if (!live.active) return;
    try {
      final c = await live.client.cart();
      // نفس المرآة اللي عدّاد السلة بيقراها (CartModel.shared).
      CartModel.shared.setRxReplies(c.rxReplies);
      final has = c.rxReplies.any((r) =>
          (r['prescription_id'] as num?)?.toInt() == widget.rxId &&
          (r['provider_id'] as num?)?.toInt() == _pid);
      if (!mounted) return;
      setState(() {
        _rxCartOn = c.rxEnabled;
        _inCart = has;
      });
    } on api.ApiError catch (e) {
      // 404 = مفتاح السلة أو سلة الروشتات مقفول على السيرفر.
      if (mounted && e.status == 404) setState(() => _rxCartOn = false);
    } catch (_) {/* السيرفر مش متاح: بنسيب الحالة زي ما هي */}
  }

  /// «أضف للسلة»: لو مفتاح السلة أو مفتاح سلة الروشتات مقفول على السيرفر
  /// (404) بنقولها بصراحة بدل ما الزرار يفضل ساكت.
  Future<void> _addToCart() async {
    if (_busy) return;
    setState(() => _busy = true);
    var retried = false;
    while (true) {
      try {
        await live.client.cartRxReply(widget.rxId, _pid);
        await _checkCart();
        if (mounted) showAppSnack(context, 'الرد اتضاف للسلة', icon: Icons.check_circle_outline);
        break;
      } on api.ApiError catch (e) {
        // OUT_OF_REGION (403): حوار التحويل، وبعد التحويل محاولة واحدة تانية.
        if (!retried && mounted && await showOutOfRegionDialog(context, e)) {
          retried = true;
          continue;
        }
        if (mounted) {
          final msg = e.status == 404
              ? 'السلة مقفولة على السيرفر دلوقتي (مفتاح السلة أو سلة الروشتات مقفول) — الإدارة لازم تفتحها.'
              : e.message;
          showAppSnack(context, msg, icon: Icons.error_outline);
        }
        break;
      } catch (_) {
        if (mounted) showAppSnack(context, 'تعذّر الاتصال بالسيرفر', icon: Icons.error_outline);
        break;
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  /// «اطلب توصيل»: يفتح السلة اللي فيها الرد (ومعاه أي أكل) ويتم الطلب من هناك.
  /// نفس دالة الفتح المشتركة (rx_cart_flow.dart) اللي كارت رد الصيدلية بيستخدمها.
  Future<void> _openCart() async {
    await openRxCartPage(context);
    await _checkCart();
    if (mounted) setState(() {});
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      await _checkCart();
      if (mounted) showAppSnack(context, ok, icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final x = widget.quote;
    final items = [...((x['items'] as List?) ?? const [])];
    int ik(Map i) => i['item_status'] == 'available' ? 0 : i['item_status'] == 'needs_confirmation' ? 1 : 2;
    items.sort((a, b) => ik(a as Map).compareTo(ik(b as Map)));
    final complete = x['complete'] == true, partial = x['partial'] == true, fresh = x['fresh'] == true;
    final pid = _pid;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
          backgroundColor: AppColors.bg,
          elevation: 0,
          foregroundColor: AppColors.navy,
          title: Text('${x['pharmacy']}', style: t(17, weight: FontWeight.w800, color: AppColors.heading))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('${x['scope_label'] ?? 'رد على الروشتة'}', style: caption),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Text('لا توجد أصناف مسجلة في هذا الرد.', style: body)
        else
          Table(columnWidths: const {0: FlexColumnWidth(2.2), 1: FlexColumnWidth(1.6), 2: FlexColumnWidth(1.2), 3: FixedColumnWidth(36)}, children: [
            TableRow(children: [for (final h in const ['الصنف', 'الكمية × السعر', 'الإجمالي', 'الحالة']) Padding(padding: const EdgeInsets.all(4), child: Text(h, style: caption))]),
            for (final i in items)
              () {
                final m = i as Map;
                final k = rxItemIcons[m['item_status']] ?? rxItemIcons['unavailable']!;
                final ok = m['item_status'] == 'available' && m['unit_price'] != null;
                return TableRow(children: [
                  Padding(padding: const EdgeInsets.all(4), child: Text('${m['name']}', style: body)),
                  Padding(padding: const EdgeInsets.all(4), child: Text(ok ? '${m['qty']} × ${rxMoney(m['unit_price'])}' : k.$2, style: body)),
                  Padding(padding: const EdgeInsets.all(4), child: Text(ok ? rxMoney((m['qty'] as num) * (m['unit_price'] as num)) : '—', style: body)),
                  Padding(padding: const EdgeInsets.all(4), child: Text(k.$1, style: bodyBold)),
                ]);
              }(),
          ]),
        const SizedBox(height: 6),
        Text('✔ متوفر   ! يحتاج مراجعة   ✕ غير متوفر', style: caption),
        const Divider(),
        Row(children: [
          Expanded(child: Text('الإجمالي', style: bodyBold)),
          Text('${rxMoney(x['price'])}${x['price'] != null ? moneySuffix() : ''}', key: const Key('rx_quote_total'), style: titleSm),
        ]),
        if ('${x['note'] ?? ''}'.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('ملاحظة الصيدلية', style: bodyBold),
          Text('${x['note']}', style: body),
        ],
        const SizedBox(height: 8),
        if (_tm(x['updated_at']).isNotEmpty || (complete && !fresh))
          Text(
              _tm(x['updated_at']).isEmpty
                  ? 'قديم، اطلب تأكيدًا من الصيدلية'
                  : trArgs('آخر تحديث: {0}{1}',
                      [_tm(x['updated_at']), complete && !fresh ? ' — قديم، اطلب تأكيدًا من الصيدلية' : '']),
              style: caption),
        const SizedBox(height: 12),
        if (x['delivery_order_id'] != null)
          Text(trArgs('تم طلب التوصيل (طلب #{0}) — تابعه من «حسابي ← طلباتي».', [x['delivery_order_id']]), style: bodyBold)
        // الرد الكامل بيعرض الطلب حتى لو عدّى وقت «حديث»: الرد الكامل معناه
        // الأصناف متوفرة، والمستخدم ليه يطلب أو يضيف للسلة في أي وقت.
        else if ((complete || partial) && (fresh || complete)) ...[
          // رد جزئي: بنقوله يبحث عن الناقص، ومفيش زرار توصيل منفصل للرد الجزئي —
          // التوصيل بيمشي على السلة زي أي طلب.
          if (partial && !complete) ...[
            Container(
                key: const Key('rx_partial_banner'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: AppColors.orange.withValues(alpha: .1),
                    borderRadius: BorderRadius.circular(10)),
                child: Text(rxPartialNote, style: caption)),
            const SizedBox(height: 10),
          ],
          if (_rxCartOn == false) ...[
            Container(
                key: const Key('rx_cart_off'),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: AppColors.line.withValues(alpha: .35), borderRadius: BorderRadius.circular(10)),
                child: Text('سلة الروشتات مقفولة على السيرفر دلوقتي، فمفيش إضافة للسلة. تقدر تطلب توصيل من الصيدلية على طول من تحت.', style: caption)),
            const SizedBox(height: 8),
          ] else ...[
            // السلة هي مكان الطلب: الرد يتحول لمحطة صيدلية جوه الطلب.
            SizedBox(
                height: 50,
                child: FilledButton(
                    key: const Key('rx_quote_add_cart'),
                    onPressed: _inCart || _busy ? null : _addToCart,
                    style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
                    child: Text(_inCart ? 'في السلة ✓' : 'أضف للسلة'))),
            if (_inCart) ...[
              SizedBox(height: 8),
              SizedBox(
                  height: 50,
                  child: FilledButton(
                      key: Key('rx_quote_open_cart'),
                      onPressed: _busy ? null : _openCart,
                      style: FilledButton.styleFrom(backgroundColor: AppColors.navy),
                      child: Text('اطلب توصيل'))),
              TextButton(
                  key: Key('rx_quote_remove_cart'),
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            await live.client.cartRxReplyRemove(widget.rxId, pid);
                            await syncRxCartMirror();
                          }, 'اتشال من السلة'),
                  child: const Text('احذفه من السلة')),
            ],
          ],
          // التوصيل المباشر: السيرفر بيقبله لأي رد ظاهر (كامل أو جزئي)، مش
          // الكامل بس. (مسار السلة بيحسب المتاح بس من rx_quote_items.)
          if (complete || partial) ...[
            const SizedBox(height: 8),
            SizedBox(
                height: 50,
                child: OutlinedButton(
                    key: const Key('rx_quote_delivery'),
                    onPressed: () => rxDeliveryTap(context, sourceId: widget.rxId, providerId: pid, pharmacy: '${x['pharmacy']}'),
                    child: Text(x['requested_items_only'] != true && complete
                        ? 'اطلب دليفري'
                        : 'اطلب توصيل المتاح من هذه الصيدلية (اختياري)'))),
          ],
        ],
      ]),
    );
  }

  /// 0 أو قيمة ناقصة = مفيش وقت معروف: بنرجّع فاضي بدل ما نعرض 1970.
  static String _tm(dynamic ts) {
    if (ts is! num || ts <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ts.toInt() * 1000);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }
}
