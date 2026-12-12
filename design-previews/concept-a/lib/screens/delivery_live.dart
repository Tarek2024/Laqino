import '../square_image.dart';
import 'dart:async';
import '../polling.dart';
import '../ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:url_launcher/url_launcher.dart';
import 'dart:convert' as convert;
import '../i18n.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'tracking.dart';
import '../net_image.dart';

/// الوضع الليلي للخريطة: فلتر واحد على حاوية البلاطات (أسرع) بدل فلتر لكل
/// بلاطة. flutter_map 8.3.2 مابتاخدش container builder على TileLayer،
/// فبنلف طبقة البلاطات نفسها — والماركرز بتفضل بألوانها.
Widget _darkTiles(BuildContext c, Widget tiles) =>
    AppColors.isDark ? darkModeTilesContainerBuilder(c, tiles) : tiles;


/// Live tracking for an independent delivery order (POST /api/delivery/orders).
/// Polls the order list every 5s; when a courier is on the way it also polls
/// GET /api/delivery/orders/<id>/courier-location and draws it on an OSM map.
class DeliveryLiveTrackingPage extends StatefulWidget {
  final int orderId;
  /// نص الإشعار اللي فتح الصفحة: بنعرضه فورًا لحد ما الطلب يوصل من السيرفر.
  final String? seedTitle;
  final String? seedBody;
  const DeliveryLiveTrackingPage({super.key, required this.orderId, this.seedTitle, this.seedBody});
  @override
  State<DeliveryLiveTrackingPage> createState() => _DeliveryLiveTrackingPageState();
}

const _deliverySteps = {'searching': 0, 'assigned': 1, 'heading_pickup': 1, 'picked_up': 2, 'heading_customer': 3, 'arrived': 3, 'awaiting_confirmation': 4, 'completed': 5};
int? _stepOf(String st) => _deliverySteps[st];

const deliveryStatusAr = {
  'searching': 'بندوّر على مندوب',
  'assigned': 'مندوب قبل الطلب',
  'heading_pickup': 'المندوب رايح للاستلام',
  'picked_up': 'المندوب استلم',
  'heading_customer': 'المندوب في الطريق ليك',
  'arrived': 'المندوب وصل',
  'awaiting_confirmation': 'مستني تأكيدك',
  'completed': 'تم التوصيل',
  'cancelled': 'اتلغى',
  'disputed': 'فيه شكوى',
};

class _DeliveryLiveTrackingPageState extends State<DeliveryLiveTrackingPage> with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  final _map = MapController();
  bool _mapReady = false;
  Map? _o;
  Map? _loc;
  String? _err;
  AdaptivePoller? _poll;
  bool _lastOk = true;
  bool _busy = false;
  // كام مرة الطلب مش لاقي نفسه في لستة السيرفر: بعد الإشعار الطلب ممكن
  // يتأخر ثواني في الظهور، فمنقولش «مش موجود» من أول محاولة.
  int _misses = 0;
  int _stars = 5;
  final _rateComment = TextEditingController();
  // يتعمل في initState مش lazy: لو اتحذفت الصفحة قبل أول searching view،
  // إنشاء الكنترولر جوه dispose بيكسر (ticker على شجرة غير نشطة).
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
    WidgetsBinding.instance.addObserver(this);
    _firstLoad();
    _startTimer();
    // إشعار من السيرفر = تحديث فوري بدل ما نستنى الـ5 ثواني.
    ordersTick.addListener(_refresh);
  }

  void _startTimer() {
    _poll?.dispose();
    _poll = AdaptivePoller(
      tick: () async {
        await _refresh();
        return _lastOk;
      },
      hasLive: _hasLive,
    )..start();
  }

  /// الطلب خلص/اتلغى: مفيش حاجة تتجاب كل شوية.
  bool _hasLive() {
    final st = '${_o?['status']}';
    return _o != null &&
        !const {'completed', 'cancelled', 'canceled'}.contains(st);
  }

  // التطبيق في الخلفية: وقّف الاستعلام الدوري، وارجع فورًا لما يرجع قدّام.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else {
      _poll?.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ordersTick.removeListener(_refresh);
    _firstTimer?.cancel();
    _poll?.dispose();
    _pulse.dispose();
    _rateComment.dispose();
    super.dispose();
  }

  /// أول قراءة بعد الفتح من إشعار: بنحاول كل ثانية (بدل 5) لحد ما الطلب
  /// يظهر، لأن سباق الإنشاء بيخلّي أول رد من غير الطلب.
  Timer? _firstTimer;

  /// ثانية قابلة للإلغاء: لو الشاشة اتقفلت، المؤقت بيتلغي بدل ما يفضل معلّق.
  Future<void> _waitASecond() {
    final c = Completer<void>();
    _firstTimer = Timer(const Duration(seconds: 1), c.complete);
    return c.future;
  }

  Future<void> _firstLoad() async {
    for (var i = 0; i < 4; i++) {
      await _refresh();
      if (!mounted || _o != null) return;
      await _waitASecond();
      if (!mounted) return;
    }
  }

  Future<void> _refresh() async {
    try {
      final list = (await live.client.deliveryOrders()).cast<Map>();
      final o = list.where((x) => x['id'] == widget.orderId).firstOrNull;
      Map? loc;
      final st = '${o?['status']}';
      if (o != null && const {'assigned', 'heading_pickup', 'picked_up', 'heading_customer', 'arrived'}.contains(st)) {
        try {
          loc = await live.client.deliveryCourierLocation(widget.orderId);
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _o = o;
          _loc = loc;
          _err = null;
          _misses = o == null ? _misses + 1 : 0;
        });
        _lastOk = true;
        // البيانات دي طازة: القرار منها، مش من حالة قديمة.
        if (_hasLive()) _poll?.kick();
        final la = (loc?['lat'] as num?)?.toDouble(), ln = (loc?['lng'] as num?)?.toDouble();
        if (la != null && ln != null && _mapReady) _map.move(LatLng(la, ln), _map.camera.zoom);  // الكاميرا تتبع المندوب
      }
    } catch (e) {
      _lastOk = false;
      if (mounted) setState(() => _err = 'اتأكد من الاتصال');
    }
  }

  Future<bool> _confirm(String msg) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(content: Text(msg), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text('لأ')),
        TextButton(key: Key('confirm_yes'), onPressed: () => Navigator.pop(c, true), child: const Text('أيوه')),
      ]);
      },
    );
    return r == true;
  }

  Future<void> _do(Future<void> Function() fn) async {
    setState(() => _busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) showAppSnack(context, apiErrorText(e, fallback: 'حصل خطأ'));
    }
    if (mounted) setState(() => _busy = false);
    _refresh();
  }

  /// تنسيق وقت زي tm() في main.
  static String _fmtTs(int ts) {
    if (ts <= 0) return ''; // مفيش وقت معروف: مبنطبعش 1970
    final d = DateTime.fromMillisecondsSinceEpoch(ts * 1000);
    final h = d.hour > 12 ? d.hour - 12 : (d.hour == 0 ? 12 : d.hour);
    final ap = d.hour >= 12 ? 'م' : 'ص';
    return '${d.day}/${d.month}/${d.year} — $h:${d.minute.toString().padLeft(2, '0')} $ap';
  }

  /// بطاقة طلب المحل/الصيدلية — نفس بيانات shopTrk/shopBill في main:
  /// مراحل تجهيز المحل فوق، وبنود الفاتورة وإجماليها وملاحظة المحل تحت.
  Widget _shopCard(Map o) {
    final st = '${o['status']}';
    final ss = '${o['shop_status'] ?? 'new'}';
    final pk = const {'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation', 'completed'}.contains(st);
    final hc = const {'heading_customer', 'arrived', 'awaiting_confirmation', 'completed'}.contains(st);
    final dn = const {'awaiting_confirmation', 'completed'}.contains(st);
    final f = [true, ss != 'new', ss == 'ready' || pk, pk, hc, dn];
    var cur = 0;
    for (var i = 0; i < f.length; i++) { if (f[i]) cur = i; }
    final pharmacy = o['place_kind'] == 'pharmacy';
    final steps = pharmacy
        ? const ['تم إرسال الطلب', 'الصيدلية قبلت الطلب', 'جاهز للاستلام من الصيدلية', 'المندوب استلم طلبك', 'المندوب في الطريق إليك', 'تم التسليم']
        : const ['تم إرسال الطلب', 'المحل قبل الطلب', 'جاهز للاستلام من المحل', 'المندوب استلم طلبك', 'المندوب في الطريق إليك', 'تم التسليم'];
    List items = const [];
    try {
      final raw = o['items_json'];
      if (raw is String && raw.isNotEmpty) items = convert.jsonDecode(raw) as List;
    } catch (_) {}
    String money(num v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
    return AppCard(
      key: const Key('shop_card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (o['shop_name'] != null) Text(trArgs('طلبك من {0}', [o['shop_name']]), key: const Key('shop_name'), style: titleSm),
        const SizedBox(height: 8),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(i < cur || (i == cur && i == 5) ? Icons.check_circle : (i == cur ? Icons.radio_button_checked : Icons.radio_button_off),
                  size: 16, color: i <= cur ? AppColors.orange : AppColors.muted),
              const SizedBox(width: 6),
              Text(steps[i], style: t(12, weight: i == cur ? FontWeight.w800 : FontWeight.w500, color: i <= cur ? AppColors.navy : AppColors.muted)),
            ]),
          ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 1),
              child: Row(children: [
                Expanded(child: Text('${it['qty']}× ${it['name']}${it['price'] != null ? trArgs(' ({0}{1} للواحد)', [money((it['price'] as num)), moneySuffix()]) : ''}', style: body)),
                if (it['line_total'] != null) Text(trArgs('{0} ج', [money((it['line_total'] as num))]), style: body),
              ]),
            ),
        ],
        if (o['items_total'] != null) ...[
          const SizedBox(height: 6),
          Row(children: [
            Expanded(child: Text('ثمن الأصناف', style: titleSm)),
            Text(trArgs('{0} ج', [money((o['items_total'] as num))]), key: Key('shop_items_total'), style: titleSm),
          ]),
        ],
        if (o['shop_note'] != null && '${o['shop_note']}'.isNotEmpty) ...[
          SizedBox(height: 4),
          Text(trArgs('ملاحظة: {0}', [o['shop_note']]), style: caption),
        ],
      ]),
    );
  }

  /// «لم أستلم / اعتراض» — نفس مسار main: سبب إجباري (٣ أحرف على الأقل).
  Future<void> _dispute() async {
    final ctrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(
        title: Text('اعتراض على التسليم'),
        content: TextField(
          key: Key('dispute_reason'),
          controller: ctrl,
          maxLength: 500,
          maxLines: 3,
          decoration: InputDecoration(hintText: tr('ما سبب الاعتراض؟')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: Text('رجوع')),
          TextButton(
            key: Key('dispute_send'),
            onPressed: () { final r = ctrl.text.trim(); if (r.length >= 3) Navigator.pop(c, r); },
            child: const Text('ابعت الاعتراض'),
          ),
        ],
      );
      },
    );
    ctrl.dispose();
    if (reason == null || !mounted) return;
    await _do(() => live.client.disputeDeliveryOrder(widget.orderId, reason));
  }

  /// ملف المندوب للعميل — نفس بيانات ملف الويب في main (تقييم + سجل + تعليقات).
  Future<void> _showCourierProfile(int cid) async {
    // النداء بره الـbuilder: الـsheet بقى بيتبني تاني مع تبديل اللغة، وكان
    // بيعمل GET زيادة كل تبديل.
    final profileFuture = live.client.courierPublicProfile(cid);
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => DraggableScrollableSheet(
        expand: false, initialChildSize: 0.55, maxChildSize: 0.9,
        builder: (c, sc) => FutureBuilder<Map>(
          future: profileFuture,
          builder: (c, snap) {
            AppLangScope.of(c);
            // فشل التحميل لازم يبان: قبل كده كان hasData بس، فالشباك كان بيفضل
            // سبينر أبدي لو النداء فشل.
            if (snap.hasError) {
              return Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text('تعذّر تحميل ملف المندوب',
                          textAlign: TextAlign.center)));
            }
            if (!snap.hasData) {
              return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
            }
            final p = snap.data!;
            final avg = (p['rating_avg'] as num?)?.toDouble();
            final cnt = (p['rating_count'] as num?)?.toInt() ?? 0;
            final done = (p['completed'] as num?)?.toInt() ?? 0;
            final rate = (p['completion_rate'] as num?)?.toDouble();
            final since = (p['member_since'] as num?)?.toInt();
            final comments = (p['comments'] as List?) ?? const [];
            String sinceTxt = '';
            if (since != null && since > 0) {
              final d = DateTime.fromMillisecondsSinceEpoch(since * 1000);
              sinceTxt = '${d.year}/${d.month.toString().padLeft(2, '0')}';
            }
            return ListView(controller: sc, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
              Row(children: [
                CircleAvatar(
                    radius: 26,
                    backgroundColor: AppColors.cream,
                    child: AvatarInitial('${p['name'] ?? ''}',
                        style: t(20,
                            weight: FontWeight.w800, color: AppColors.orange),
                        fallbackSize: 22,
                        fallbackColor: AppColors.orange)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${p['name'] ?? 'المندوب'}', key: const Key('courier_profile_name'), style: titleMd),
                  if (p['available'] == true) Text('● متاح دلوقتي', style: t(12, weight: FontWeight.w700, color: AppColors.orange)),
                ])),
              ]),
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, children: [
                _statChip(key: const Key('courier_rating'), icon: Icons.star, label: avg != null ? trArgs('{0} ({1} تقييم)', [avg.toStringAsFixed(1), cnt]) : 'لسه مفيش تقييمات'),
                _statChip(icon: Icons.check_circle_outline, label: trArgs('{0} مشوار مكتمل', [done])),
                if (rate != null) _statChip(icon: Icons.verified_outlined, label: trArgs('نسبة الإتمام {0}%', [(rate * 100).round()])),
                if (sinceTxt.isNotEmpty) _statChip(icon: Icons.calendar_month_outlined, label: trArgs('معانا من {0}', [sinceTxt])),
              ]),
              const SizedBox(height: 16),
              Text('تعليقات العملاء', style: t(13, weight: FontWeight.w800)),
              const SizedBox(height: 8),
              if (comments.isEmpty) Text('لسه مفيش تعليقات مكتوبة.', style: caption),
              for (final cm in comments.take(30))
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      for (var i = 1; i <= 5; i++)
                        Icon(i <= ((cm['stars'] as num?)?.toInt() ?? 0) ? Icons.star : Icons.star_border, size: 16, color: AppColors.orange),
                      const SizedBox(width: 6),
                      Text('${cm['customer'] ?? 'عميل'}', style: caption),
                    ]),
                    const SizedBox(height: 4),
                    Text('${cm['comment'] ?? ''}', style: body),
                  ])),
                ),
            ]);
          },
        ),
      ),
    );
  }

  Widget _statChip({Key? key, required IconData icon, required String label}) => Container(
    key: key,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(16)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: AppColors.orange),
      const SizedBox(width: 4),
      Text(label, style: t(12, weight: FontWeight.w700)),
    ]),
  );

  /// صفحة كاملة بأنيميشن بحث طالما الطلب في حالة searching: دوائر نابضة
  /// حوالين أيقونة المندوب + الوقت اللي عدّى + أزرار إعادة البحث والإلغاء.
  Widget _searchingView(Map o) {
    final started = (o['search_started_at'] as num?)?.toInt() ?? (o['created_at'] as num?)?.toInt() ?? 0;
    final win = (o['search_window'] as num?)?.toInt() ?? 300;
    final elapsed = DateTime.now().millisecondsSinceEpoch ~/ 1000 - started;
    final mm = (elapsed ~/ 60).toString().padLeft(2, '0');
    final ss = (elapsed % 60).toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(children: [
        const SizedBox(height: 40),
        SizedBox(
          width: 220, height: 220,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              return Stack(alignment: Alignment.center, children: [
                for (var i = 0; i < 3; i++)
                  () {
                    final t = (_pulse.value + i / 3) % 1.0;
                    return Container(
                      width: 90 + t * 130,
                      height: 90 + t * 130,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.orange.withValues(alpha: (1 - t) * 0.55), width: 2),
                      ),
                    );
                  }(),
                Container(
                  width: 84, height: 84,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.cream),
                  child: const Icon(Icons.two_wheeler, color: AppColors.orange, size: 44),
                ),
              ]);
            },
          ),
        ),
        const SizedBox(height: 28),
        Text('بندوّر على مندوب', key: const Key('delivery_status'), style: titleMd),
        const SizedBox(height: 8),
        Text('بنبعت طلبك للمناديب القريبة منك — أول ما حد يقبل هيوصلك إشعار', style: t(13, color: AppColors.muted), textAlign: TextAlign.center),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(20)),
          child: Text(trArgs('بنبحث منذ {0}:{1}', [mm, ss]), style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
        ),
        const SizedBox(height: 10),
        if (o['offer_fee'] != null) ...[
          Text(trArgs('أجرتك المقترحة: {0} ج — بانتظار مندوب يقبلها أو يعدّلها', [o['offer_fee']]), style: t(12, weight: FontWeight.w700), textAlign: TextAlign.center),
          const SizedBox(height: 6),
        ],
        Text(trArgs('لو مفيش مندوب قبل خلال {0} دقايق تقدر تعيد البحث أو تلغي', [win ~/ 60]), style: t(12, color: AppColors.muted), textAlign: TextAlign.center),
        const SizedBox(height: 28),
        OrangeButton(label: 'ابحث عن مندوب تاني', icon: Icons.refresh, onTap: _busy ? null : () => _do(() => live.client.retryDeliverySearch(widget.orderId))),
        const SizedBox(height: 10),
        TonalButton(label: 'إلغاء الطلب', icon: Icons.cancel_outlined, onTap: _busy ? null : () async { if (await _confirm('تلغي الطلب؟')) await _do(() => live.client.cancelDeliveryOrder(widget.orderId)); }),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final o = _o;
    final st = '${o?['status'] ?? ''}';
    final lat = (_loc?['lat'] as num?)?.toDouble();
    final lng = (_loc?['lng'] as num?)?.toDouble();
    if (o != null && st == 'searching') {
      return PageScaffold(
        child: ListView(padding: EdgeInsets.zero, children: [
          const PageHeader(title: 'تتبع المشوار', subtitle: 'مشوار دليفري'),
          _searchingView(o),
        ]),
      );
    }
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'تتبع المشوار', subtitle: 'مشوار دليفري'),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (o != null && _err != null) Text(_err!, style: t(13, color: AppColors.muted)),
            // مفيش بيانات: ممنوع صفحة فاضية. رسالة واضحة + زرار تحديث، أو
            // انتظار صريح مع محاولة تلقائية كل 5 ثواني لحد ما الطلب يظهر.
            if (o == null) ...[
              if (_err != null)
                TrackingEmptyState(message: _err!, onRefresh: _refresh)
              else if (_misses >= 3)
                TrackingEmptyState(
                    message: 'الطلب مش ظاهر في حسابك',
                    hint: 'لو لسه طالب دلوقتي، السيرفر بيسجّل الطلب في ثواني — دوس تحديث.',
                    onRefresh: _refresh)
              else ...[
                if (widget.seedTitle != null || widget.seedBody != null)
                  AppCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (widget.seedTitle != null)
                        Text(widget.seedTitle!, style: titleSm),
                      if (widget.seedBody != null) ...[
                        const SizedBox(height: 4),
                        Text(widget.seedBody!, style: caption),
                      ],
                    ]),
                  ),
                // بنحاول نجيب الطلب لحد ما يظهر: حالة انتظار واضحة + زرار تحديث.
                TrackingEmptyState(
                    loading: true,
                    message: 'بيتم تحميل تفاصيل الطلب...',
                    hint: 'الطلب بيتسجّل على السيرفر — الصفحة بتحدّث نفسها كل 5 ثواني.',
                    onRefresh: _refresh),
              ],
            ],
            if (o != null) ...[
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(deliveryStatusAr[st] ?? st, key: const Key('delivery_status'), style: titleMd),
                  const SizedBox(height: 8),
                  // نقط المراحل زي main (STEP): بحث ← قبول ← استلام ← في الطريق/وصل ← تأكيد ← تم
                  if (_stepOf(st) != null)
                    Padding(
                      key: const Key('delivery_phase_dots'),
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        for (var i = 0; i < 5; i++)
                          Expanded(
                            child: Container(
                              height: 4,
                              margin: EdgeInsetsDirectional.only(end: i < 4 ? 4 : 0),
                              decoration: BoxDecoration(
                                color: i <= _stepOf(st)! ? AppColors.orange : AppColors.line,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                      ]),
                    ),
                  Text(trArgs('من: {0}', [o['pickup_text']]), style: body),
                  Text(trArgs('إلى: {0}', [o['dropoff_text']]), style: body),
                  if (o['courier_name'] != null) ...[
                    const SizedBox(height: 6),
                    if (o['courier_id'] != null)
                      InkWell(
                        key: const Key('courier_profile_link'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _showCourierProfile((o['courier_id'] as num).toInt()),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Flexible(child: Text(trArgs('المندوب: {0}', [o['courier_name']]), style: titleSm)),
                            const SizedBox(width: 4),
                            const ForwardChevron(size: 18, color: AppColors.orange),
                            Text('دوس لعرض التقييمات', style: t(11, weight: FontWeight.w700, color: AppColors.orange)),
                          ]),
                        ),
                      )
                    else
                      Text(trArgs('المندوب: {0}', [o['courier_name']]), style: titleSm),
                  ],
                  if (o['fee'] != null) ...[const SizedBox(height: 6), Text(o['fare_status'] == 'proposed' ? trArgs('الأجرة المقترحة: {0} ج (لسه محتاجة موافقتك)', [o['fee']]) : trArgs('الأجرة: {0} ج', [o['fee']]), key: const Key('delivery_fee'), style: titleSm)],
                  if (st == 'assigned' && o['fare_status'] == 'draft') ...[
                    const SizedBox(height: 6),
                    Text('تم قبول طلبك، والمندوب يحدد الأجرة الآن.', key: const Key('fare_draft_note'), style: t(12, color: AppColors.muted)),
                  ],
                  if (o['courier_phone'] != null) ...[
                    const SizedBox(height: 6),
                    InkWell(
                      key: const Key('courier_phone_link'),
                      onTap: () => launchUrl(Uri.parse('tel:${o['courier_phone']}')),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.phone, size: 16, color: AppColors.orange),
                        const SizedBox(width: 4),
                        Text('${o['courier_phone']}', style: t(13, weight: FontWeight.w700, color: AppColors.orange)),
                      ]),
                    ),
                  ],
                  if (((o['created_at'] as num?)?.toInt() ?? 0) > 0) ...[
                    const SizedBox(height: 6),
                    Text(trArgs('وقت الطلب: {0}', [_fmtTs((o['created_at'] as num).toInt())]), style: caption),
                  ],
                  if (o['delivery_code'] != null && const {'assigned', 'heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation'}.contains(st)) ...[
                    const SizedBox(height: 6),
                    Text(trArgs('كود التسليم: {0}', [o['delivery_code']]), key: const Key('delivery_code'), style: titleSm),
                  ],
                ]),
              ),
              const SizedBox(height: 12),
              if (o['shop_status'] != null || o['items_json'] != null) ...[
                _shopCard(o),
                const SizedBox(height: 12),
              ],
              if (lat != null && lng != null)
                SizedBox(
                  height: 220,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FlutterMap(
                      key: const Key('delivery_live_map'),
                      mapController: _map,
                      options: MapOptions(initialCenter: LatLng(lat, lng), initialZoom: 15, onMapReady: () => _mapReady = true),
                      children: [
                        _darkTiles(context, TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.tarekmarket.app')),
                        SimpleAttributionWidget(source: plainText('© OpenStreetMap contributors')),
                        MarkerLayer(markers: [
                          Marker(point: LatLng(lat, lng), width: 40, height: 40, child: const Icon(Icons.two_wheeler, color: AppColors.orange, size: 32)),
                          if ((_loc?['dropoff_lat'] as num?) != null)
                            Marker(point: LatLng((_loc!['dropoff_lat'] as num).toDouble(), (_loc!['dropoff_lng'] as num).toDouble()), width: 40, height: 40, child: const Icon(Icons.location_on, color: AppColors.red, size: 32)),
                        ]),
                      ],
                    ),
                  ),
                )
              else if (const {'heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'assigned'}.contains(st))
                Text('موقع المندوب لسه مش متاح', style: t(12, color: AppColors.muted)),
              const SizedBox(height: 12),
              // قبل زرارَي موافقة/رفض الأجرة: مين المندوب بالصورة والاسم
              // والتقييم — القرار يبقى على معلومات، مش على اسم بس.
              if (o['fare_status'] == 'proposed' && (o['courier_id'] as num?) != null) ...[
                FareCourierCard(
                  key: ValueKey('fare_courier_${(o['courier_id'] as num).toInt()}'),
                  courierId: (o['courier_id'] as num).toInt(),
                  name: '${o['courier_name'] ?? ''}',
                ),
                const SizedBox(height: 8),
              ],
              if (o['fare_status'] == 'proposed') ...[
                OrangeButton(label: 'موافق على الأجرة', onTap: _busy ? null : () => _do(() => live.client.approveDeliveryFare(widget.orderId, (o['fee'] as num?) ?? 0))),
                const SizedBox(height: 8),
                TonalButton(label: 'ارفض الأجرة', onTap: _busy ? null : () => _do(() => live.client.rejectDeliveryFare(widget.orderId))),
                const SizedBox(height: 8),
              ],
              if (st == 'searching') ...[
                TonalButton(label: 'ابحث عن مندوب تاني', icon: Icons.refresh, onTap: _busy ? null : () => _do(() => live.client.retryDeliverySearch(widget.orderId))),
                const SizedBox(height: 8),
              ],
              // السيرفر بيرجع rated كـ 0/1 مش boolean.
              if (st == 'completed' && (o['rated'] == null || o['rated'] == false || o['rated'] == 0)) ...[
                Text('قيّم المندوب', style: t(13, weight: FontWeight.w800)),
                Row(children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: Key('rate_$i'),
                      icon: Icon(i <= _stars ? Icons.star : Icons.star_border, color: AppColors.orange),
                      onPressed: _busy ? null : () => setState(() => _stars = i),
                    ),
                ]),
                TextField(
                  key: const Key('rate_comment'),
                  controller: _rateComment,
                  maxLength: 300,
                  decoration: InputDecoration(hintText: tr('اكتب تعليقك عن المندوب (اختياري)')),
                ),
                const SizedBox(height: 8),
                OrangeButton(key: const Key('rate_submit'), label: 'قيّم المندوب', onTap: _busy ? null : () => _do(() => live.client.rateDeliveryOrder(widget.orderId, _stars, comment: _rateComment.text.trim()))),
                const SizedBox(height: 8),
              ],
              if (st == 'awaiting_confirmation') ...[
                OrangeButton(label: 'تأكيد الاستلام', icon: Icons.check_circle_outline, onTap: _busy ? null : () async { if (await _confirm('استلمت الطلب من المندوب؟')) await _do(() => live.client.confirmDeliveryOrder(widget.orderId)); }),
                const SizedBox(height: 8),
                TonalButton(label: 'لم أستلم / اعتراض', icon: Icons.report_outlined, onTap: _busy ? null : _dispute),
                const SizedBox(height: 8),
              ],
              if (const {'searching', 'assigned', 'heading_pickup'}.contains(st))
                TonalButton(label: 'إلغاء الطلب', icon: Icons.cancel_outlined, onTap: _busy ? null : () async { if (await _confirm('تلغي الطلب؟')) await _do(() => live.client.cancelDeliveryOrder(widget.orderId)); }),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// كارت المندوب اللي اقترح الأجرة: صورة + اسم + تقييم.
/// البيانات من GET /api/couriers/<id>/profile (السيرفر بيسمح بيها للعميل اللي
/// مندوبه اقترح أجرة أو اتفق عليها) والصورة من /api/couriers/<id>/photo.
/// الكارت بيظهر قبل زرارَي «موافق على الأجرة» و«ارفض الأجرة» عشان القرار
/// يبقى على صورة وتقييم، مش على اسم بس.
class FareCourierCard extends StatefulWidget {
  final int courierId;
  final String name;
  const FareCourierCard({super.key, required this.courierId, this.name = ''});
  @override
  State<FareCourierCard> createState() => _FareCourierCardState();
}

class _FareCourierCardState extends State<FareCourierCard> {
  Map? _p;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await live.client.courierPublicProfile(widget.courierId);
      if (mounted) setState(() => _p = p);
    } catch (_) {
      // التقييم مش متاح مش سبب يمنع الموافقة: بنعرض الاسم بس.
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    final name = '${_p?['name'] ?? widget.name}'.trim();
    final hasPhoto = _p?['has_photo'] == true;
    final avg = (_p?['rating_avg'] as num?)?.toDouble();
    final cnt = (_p?['rating_count'] as num?)?.toInt() ?? 0;
    final done = (_p?['completed'] as num?)?.toInt() ?? 0;
    final initial = avatarInitialOrNull(name);
    final ratingText = avg != null
        ? trArgs('{0} ({1} تقييم)', [avg.toStringAsFixed(1), cnt])
        : (_failed ? 'التقييم مش متاح دلوقتي' : 'لسه مفيش تقييمات');
    return AppCard(
      key: const Key('fare_courier_card'),
      child: Row(children: [
        ClipOval(
          child: SizedBox(
            width: 52,
            height: 52,
            child: hasPhoto
                ? SquareImage(
                    image: netImage(
                        live.client.courierPhotoUrl(widget.courierId),
                        cacheWidth: 240),
                    key: const Key('fare_courier_photo'),
                    errorBuilder: (_, __, ___) => _fallback(initial),
                  )
                : _fallback(initial),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name.isEmpty ? 'المندوب' : name,
                key: const Key('fare_courier_name'), style: titleSm),
            const SizedBox(height: 4),
            Row(children: [
              const Icon(Icons.star, size: 16, color: AppColors.orange),
              const SizedBox(width: 4),
              Flexible(
                child: Text(ratingText,
                    key: const Key('fare_courier_rating'),
                    style: t(12, weight: FontWeight.w800, color: AppColors.heading)),
              ),
              if (done > 0) ...[
                const SizedBox(width: 8),
                Text(trArgs('• {0} مشوار', [done]), style: t(11, color: AppColors.muted)),
              ],
            ]),
          ]),
        ),
      ]),
    );
  }

  Widget _fallback(String? initial) => Container(
        color: AppColors.cream,
        alignment: Alignment.center,
        child: initial == null
            ? const Icon(Icons.person_outline,
                size: 26, color: AppColors.orange)
            : Text(initial,
                style: t(20, weight: FontWeight.w800, color: AppColors.orange)),
      );
}
