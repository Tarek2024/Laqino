import '../gps.dart';
import '../live.dart';
import '../guest_gate.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import '../data.dart';
import '../page.dart';
import '../theme.dart';
import 'delivery_live.dart';
import 'my_delivery_orders.dart';
import '../out_of_region.dart';
import '../app_cause_log.dart';

/// الوضع الليلي للخريطة: فلتر واحد على حاوية البلاطات (أسرع) بدل فلتر لكل
/// بلاطة. flutter_map 8.3.2 مابتاخدش container builder على TileLayer،
/// فبنلف طبقة البلاطات نفسها — والماركرز بتفضل بألوانها.
Widget _darkTiles(BuildContext c, Widget tiles) =>
    AppColors.isDark ? darkModeTilesContainerBuilder(c, tiles) : tiles;


/// Screen a6-1 — «اطلب دليفري»: an independent courier errand
/// (no restaurant). With a server the request is created for real and
/// the courier sees it in his available list; without one the app says
/// so and never shows a made-up tracking screen.
///
/// Map (user decision, a6): flutter_map + free OSM tiles — keyless,
/// no account, no API key anywhere. The canvas fallback
/// (_CanvasMap) renders when tiles fail (no network at runtime), so
/// the screen stays intact in offline demo builds. A dev deep link
/// (?page=delivery&map=canvas) forces the canvas for screenshots —
/// CanvasKit cannot paint raster tiles in this preview environment.
///
/// Centring (user decision, a6 fix): the map opens centred on the
/// user's current location (real GPS attempt on open) with the pin
/// on it from the first moment — the user only nudges it. When GPS
/// is denied or unavailable it opens on the centre of the selected
/// region (regionCenterFor) with the pin in the middle and a small
/// line saying so.
class DeliveryPage extends StatefulWidget {
  final bool forceCanvas;
  final String regionName;
  /// مفتاح ثابت (slug) لمركز الخريطة — بيتقرا الأول في regionCenterFor،
  /// فالخريطة ما تعتمدش على نص عربي.
  final String? regionSlug;
  /// إحداثيات المنطقة المختارة كما رجّعها السيرفر (live.regionCenterLat/Lng).
  /// دي المصدر الأول لمركز الخريطة؛ الجدول الثابت fallback للديمو بس.
  final double? regionLat;
  final double? regionLng;
  const DeliveryPage(
      {super.key,
      this.forceCanvas = false,
      this.regionName = 'مدينة نصر',
      this.regionSlug,
      this.regionLat,
      this.regionLng});

  @override
  State<DeliveryPage> createState() => _DeliveryPageState();
}

class _DeliveryPageState extends State<DeliveryPage> {
  // مفيش نقطة تجريبية: لو مفيش منطقة محفوظة بنفتح على مصر كلها (مش على مدينة
  // بعينها)، والدبوس نفسه مش بيظهر إلا في الوضع المتصل.
  static const _egyptCenter = LatLng(26.82, 30.80);

  final MapController _mapCtl = MapController();
  final _address = TextEditingController();
  final _pickup = TextEditingController();
  /// مفتاح العملية (body request_key + هيدر Idempotency-Key): ثابت على إعادة
  /// المحاولة، وبيتجدد بعد نجاح الطلب — الشاشة بتفضل في الستاك، فطلب تاني
  /// منها لازم ياخد مفتاح جديد وإلا السيرفر يرجّع رد الطلب الأول.
  String _requestKey = 'd${DateTime.now().microsecondsSinceEpoch}';
  bool _sending = false;
  final _details = TextEditingController();
  final _fare = TextEditingController();
  final _addressFocus = FocusNode();

  late LatLng _pin;
  double _zoom = 13;

  // Rotation-locked map (user order, a6 fix 2): pinch/scroll zoom and
  // pan only — no two-finger rotate. The pin is draggable: while a
  // drag starts on the pin, map gestures are disabled so the map does
  // not pan under the finger.
  final GlobalKey _mapKey = GlobalKey();
  bool _pinDragging = false;
  bool _manualAddress = false;
  bool _tilesFailed = false;
  bool _locating = true;
  bool _gpsLocated = false;

  /// Centre of the selected region (a7 passes the real saved region
  /// name; the demo default is مدينة نصر).
  LatLng get _regionCenter {
    final la = widget.regionLat, ln = widget.regionLng;
    if (la != null && ln != null && (la != 0 || ln != 0)) {
      return LatLng(la, ln);
    }
    final c = regionCenterFor(widget.regionName, slug: widget.regionSlug);
    if (c != null) return LatLng(c.$1, c.$2);
    return _egyptCenter;
  }

  @override
  void initState() {
    super.initState();
    _pin = _regionCenter;
    // من غير سيرفر مفيش عنوان حقيقي: مانكتبش إحداثيات نقطة وهمية في الخانة.
    if (live.active) _address.text = _coordsText(_pin);
    _locate();
  }

  /// GPS-first centring: try a real fix on open; on any failure
  /// (service off, permission denied, timeout) stay on the region
  /// centre and show the explanatory line.
  Future<void> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _gpsUnavailable();
        return;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        _gpsUnavailable();
        return;
      }
      // سلسلة القراية: high/8s → آخر موقع معروف أقل من 5 دقايق → medium/20s.
      final pos = await readPositionChain();
      if (pos == null) {
        _gpsUnavailable();
        return;
      }
      if (!mounted) return;
      setState(() {
        _locating = false;
        _gpsLocated = true;
        _manualAddress = false;
      });
      if (!_tilesFailed && !widget.forceCanvas) {
        _mapCtl.move(LatLng(pos.latitude, pos.longitude), _zoom);
      }
      _setPin(LatLng(pos.latitude, pos.longitude));
    } catch (_) {
      _gpsUnavailable();
    }
  }

  void _gpsUnavailable() {
    if (!mounted) return;
    setState(() {
      _locating = false;
      _gpsLocated = false;
    });
  }

  @override
  void dispose() {
    _mapCtl.dispose();
    _address.dispose();
    _details.dispose();
    _fare.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  static String _coordsText(LatLng p) =>
      '${p.latitude.toStringAsFixed(2)}, ${p.longitude.toStringAsFixed(2)}';

  /// Move the pin; the address display follows the pin unless the
  /// user typed an address by hand (manual text is never clobbered).
  void _setPin(LatLng p) {
    setState(() {
      _pin = p;
      if (!_manualAddress) _address.text = _coordsText(p);
    });
  }

  /// Drag the pin: the pin follows the finger (converted through the
  /// map camera), matching what a tap at the same spot would set.
  void _onPinDrag(PointerMoveEvent e) {
    if (!_pinDragging) return;
    // Move by the finger's delta from the pin's CURRENT screen position.
    // (Converting the absolute finger position made the pin jump by the
    // marker's anchor offset, and at high zoom that offset is a big jump.)
    final cam = _mapCtl.camera;
    final cur = cam.latLngToScreenOffset(_pin);
    _setPin(cam.screenOffsetToLatLng(cur + e.delta));
  }

  /// GPS button: a fresh location attempt; on failure the map stays
  /// on the region centre and the explanatory line shows.
  void _useGps() {
    setState(() => _locating = true);
    _locate();
  }

  /// Manual typing: focus the address field and keep the typed text.
  void _useManual() {
    setState(() => _manualAddress = true);
    _addressFocus.requestFocus();
  }

  /// Back to the map coordinates (shown only while manual text is on).
  void _useMapLocation() {
    setState(() {
      _manualAddress = false;
      _address.text = _coordsText(_pin);
    });
  }

  Future<void> _confirmLive() async {
    if (_pickup.text.trim().length < 3 || _address.text.trim().length < 3) {
      showAppSnack(context, 'اكتب مكان الاستلام وعنوان التسليم',
          icon: Icons.info_outline);
      return;
    }
    final rid = live.activeRegionId;
    if (rid == null) {
      showAppSnack(context, 'اختار منطقتك الأول', icon: Icons.info_outline);
      return;
    }
    // الأجرة المعروضة: اختيارية، لكن لو اتكتبت لازم رقم صحيح (بنقبل الأرقام العربي).
    var fareTxt = _fare.text.trim();
    const ar = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      fareTxt = fareTxt.replaceAll(ar[i], '$i');
    }
    fareTxt = fareTxt.replaceAll('٫', '.').replaceAll(',', '.');
    double? fare;
    if (fareTxt.isNotEmpty) {
      fare = double.tryParse(fareTxt);
      if (fare == null || fare <= 0 || fare > 5000) {
        showAppSnack(context, 'الأجرة لازم تكون رقم صحيح أكبر من صفر', icon: Icons.info_outline);
        return;
      }
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('تأكيد الطلب'),
        content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(trArgs('من: {0}', [_pickup.text.trim()])),
              Text(trArgs('إلى: {0}', [_address.text.trim()])),
              Text(fare == null
                  ? tr('من غير أجرة معروضة: المندوب هيقترح أجرة وإنت توافق أو ترفض.')
                  : trArgs(
                      'الأجرة اللي عرضتها: {0} ج (المندوب ممكن يقترح غيرها وإنت اللي توافق).',
                      [fare.toStringAsFixed(fare == fare.roundToDouble() ? 0 : 2)])),
            ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text('رجوع')),
          TextButton(key: Key('confirm_send'), onPressed: () => Navigator.pop(c, true), child: const Text('ابعت الطلب')),
        ],
      ),
    );
    if (go != true || !mounted) return;
    setState(() => _sending = true);
    try {
      final r = await _createOrder(rid: rid, fare: fare);
      if (!mounted || r == null) return;
      // الطلب اتعمل: مفتاح جديد لأي طلب جاي من نفس الشاشة.
      _requestKey = 'd${DateTime.now().microsecondsSinceEpoch}';
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DeliveryLiveTrackingPage(orderId: r['id'] as int)));
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'اتأكد من الاتصال وحاول تاني'));
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  /// إنشاء الطلب بنفس منطق main لتعارض المنطقة: المحاولة الأولى بدون تأكيد،
  /// ولو السيرفر رد REGION_MISMATCH بنسأل العميل ونعيد المحاولة بالمنطقة اللي اختارها
  /// (اختيار المنطقة المحددة يشيل دبوس الـGPS المختلف، اختيار منطقة الـGPS يبقّي الدبوس).
  Future<Map?> _createOrder({required int rid, required double? fare, bool confirmMismatch = false, bool dropPin = true}) async {
    try {
      final created = await live.client.createDeliveryOrder(
        regionId: rid,
        pickupText: _pickup.text.trim(),
        dropoffText: _address.text.trim(),
        details: _details.text.trim(),
        offerFee: fare,
        dropoffLat: dropPin ? _pin.latitude : null,
        dropoffLng: dropPin ? _pin.longitude : null,
        requestKey: _requestKey,
        // نفس مفتاح الشاشة على كل محاولة (ما بيتغيّرش عند الإعادة).
        idempotencyKey: _requestKey,
        confirmMismatch: confirmMismatch,
      );
      // تحذير عدم تطابق الـGPS جوه رد 201 نفسه (مش خطأ): الطلب اتعمل خلاص
      // على المنطقة الحاكمة، وبنقول للعميل إن قراءة الموقع مختلفة.
      await _warnRegionMismatch(created);
      await _warnCourierCoverage(created);
      return created;
    } on api.ApiError catch (e) {
      // OUT_OF_REGION (403): الطلب من منطقة تانية — حوار فيه زرار يحوّل
      // منطقة العميل لمنطقة المحل وبعدها بنعيد المحاولة مرة واحدة.
      // الشرط متزامن عشان المسار العادي (مش 403) ما ياخدش أي gap.
      if (e.status == 403 && e.data != null) {
        if (!mounted) return null;
        if (await showOutOfRegionDialog(context, e)) {
          if (!mounted) return null;
          return _createOrder(
              rid: live.activeRegionId ?? rid,
              fare: fare,
              confirmMismatch: confirmMismatch,
              dropPin: dropPin);
        }
        if (!mounted) return null;
      }
      rethrow;
    }
  }

  /// تحذير «مفيش مندوب مغطي المنطقة» من جسم الـ201 (`courier_coverage`):
  /// الطلب اتعمل فعلًا وفضل مستني، فالعميل لازم يعرف السبب بدل ما يشوف شاشة
  /// بتدوّر من غير تفسير (الفشل الصامت).
  Future<void> _warnCourierCoverage(Map r) async {
    final w = r['courier_coverage'];
    if (w is! Map) return;
    if ('${w['code'] ?? ''}'.trim() != 'NO_COURIER_COVERAGE') return;
    final region = '${w['region_name'] ?? ''}'.trim();
    // لوج الأسباب: نفس السطر اللي بيتخزن محليًا وبيتبعت للسيرفر لو النت متاح.
    await AppCauseLog.record(
      code: 'NO_COURIER_COVERAGE',
      messageAr: region.isEmpty
          ? 'مفيش مندوب متاح في منطقتك دلوقتي'
          : trArgs('مفيش مندوب متاح في «{0}» دلوقتي', [region]),
      httpStatus: 201,
      method: 'POST',
      endpoint: '/delivery/orders',
      regionId: (w['region_id'] as num?)?.toInt(),
      requestId: '${r['id']}',
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        key: const Key('courier_coverage_notice'),
        title: Text(tr('مفيش مندوب متاح في منطقتك دلوقتي')),
        content: Text(region.isEmpty
            ? tr('مفيش مندوب متاح في منطقتك دلوقتي — الطلب هيفضل مستني لحد ما حد يقبل أو يتلغي بعد ٥ دقايق. تقدر تلغي الطلب بنفسك من «طلباتي».')
            : trArgs(
                'مفيش مندوب متاح في «{0}» دلوقتي — الطلب هيفضل مستني لحد ما حد يقبل أو يتلغي بعد ٥ دقايق. تقدر تلغي الطلب بنفسك من «طلباتي».',
                [region])),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c), child: Text(tr('تمام'))),
        ],
      ),
    );
  }

  /// تحذير «الموقع مش في منطقة الطلب» من جسم الـ201 — مش بلوكر.
  Future<void> _warnRegionMismatch(Map r) async {
    final w = r['region_mismatch'];
    if (w == null || w == false) return;
    var selected = '';
    var gps = '';
    if (w is Map) {
      selected = '${w['selected_region_name'] ?? ''}'.trim();
      gps = '${w['gps_region_name'] ?? ''}'.trim();
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) {
        AppLangScope.of(c);
        return AlertDialog(
        key: const Key('region_mismatch_notice'),
        title: Text(tr('منطقة التوصيل')),
        content: Text(selected.isEmpty || gps.isEmpty
            ? tr('الموقع اللي بعته مختلف عن منطقة الطلب. الطلب اتعمل على منطقة الطلب.')
            : trArgs(
                'الموقع الجغرافي يشير إلى «{0}» ومنطقة الطلب هي «{1}». الطلب اتعمل على منطقة الطلب.',
                [gps, selected])),
        actions: [
          TextButton(
              key: const Key('region_mismatch_ok'),
              onPressed: () => Navigator.pop(c),
              child: Text(tr('تمام'))),
        ],
      );
      },
    );
  }

  void _confirm() {
    // طلب دليفري فعل تنفيذي: الزائر بياخد رسالة الدخول الزرقاء (حتى لو وصل
    // للشاشة من رابط عميق).
    if (!requireLogin(context, action: tr('طلب دليفري'))) return;
    if (live.active) {
      if (!_sending) _confirmLive();
      return;
    }
    if (_address.text.trim().isEmpty || _details.text.trim().isEmpty) {
      showAppSnack(context, 'اكتب عنوان الاستلام وتفاصيل المشوار',
          icon: Icons.info_outline);
      return;
    }
    // من غير سيرفر مفيش طلب حقيقي ومفيش مندوب: مفيش شاشة تتبع وهمية.
    showAppSnack(context, 'محتاج اتصال بالسيرفر عشان نبعت الطلب ونتابعه',
        icon: Icons.cloud_off_outlined);
  }

  InputDecoration _field(String label,
      {Widget? prefixIcon, String? hint}) {
    return InputDecoration(
      labelText: tr(label),
      hintText: hint == null ? null : tr(hint),
      hintStyle: t(13, color: AppColors.muted),
      prefixIcon: prefixIcon,
      filled: true,
      fillColor: AppColors.card,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppColors.line)),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: AppColors.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.orange)),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'اطلب دليفري',
            subtitle: 'مشوار مندوب مستقل — من غير مطعم',
            action: null,
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // طلباتي: الطلب الجاري والسابق يفضلوا ظاهرين هنا دايمًا.
                if (live.active) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage())),
                    child: AppCard(
                      child: Row(children: [
                        const Icon(Icons.receipt_long_outlined, color: AppColors.orange),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('طلباتي', style: titleSm),
                            Text('الطلب الجاري والطلبات السابقة', style: caption),
                          ]),
                        ),
                        ForwardChevron(color: AppColors.muted),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                const SectionHeader(title: 'عنوان الاستلام'),
                const SizedBox(height: 12),
                // Map block: flutter_map + OSM tiles, canvas fallback.
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: SizedBox(
                    height: 240,
                    width: double.infinity,
                    child: _tilesFailed || widget.forceCanvas
                        ? _CanvasMap(
                            pin: _pin,
                            zoom: _zoom,
                            onTap: _setPin,
                            onZoom: (dz) => setState(() {
                              _zoom = (_zoom + dz).clamp(10, 16);
                            }),
                          )
                        : FlutterMap(
                            key: _mapKey,
                            mapController: _mapCtl,
                            options: MapOptions(
                              initialCenter: _pin,
                              initialZoom: _zoom,
                              minZoom: 5,
                              maxZoom: 18,
                              // North-up, always: every gesture except
                              // rotate stays enabled (user order).
                              interactionOptions: InteractionOptions(
                                flags: _pinDragging
                                    ? InteractiveFlag.none
                                    : InteractiveFlag.all &
                                        ~InteractiveFlag.rotate,
                              ),
                              onTap: (_, point) => _setPin(point),
                              // keep _zoom = the real camera zoom (pinch/scroll
                              // changed it but _zoom stayed stale before)
                              onPositionChanged: (cam, _) => _zoom = cam.zoom,
                            ),
                            children: [
                              _darkTiles(
                                context,
                                TileLayer(
                                  urlTemplate:
                                      'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                  userAgentPackageName:
                                      'com.tarekmarket.preview',
                                  errorTileCallback:
                                      (tile, error, stackTrace) {
                                    if (!_tilesFailed) {
                                      setState(() => _tilesFailed = true);
                                    }
                                  },
                                ),
                              ),
                              MarkerLayer(
                                markers: [
                                  if (live.active)
                                  Marker(
                                    point: _pin,
                                    width: 48,
                                    height: 48,
                                    alignment: Alignment.topCenter,
                                    child: Listener(
                                      behavior: HitTestBehavior.opaque,
                                      onPointerDown: (_) => setState(
                                          () => _pinDragging = true),
                                      onPointerMove: _onPinDrag,
                                      onPointerUp: (_) => setState(
                                          () => _pinDragging = false),
                                      onPointerCancel: (_) => setState(
                                          () => _pinDragging = false),
                                      child: const _MapPin(),
                                    ),
                                  ),
                                ],
                              ),
                              Positioned(
                                left: 10,
                                bottom: 10,
                                child: _ZoomButtons(
                                  onZoomIn: () => _mapCtl.move(
                                      _mapCtl.camera.center,
                                      (_mapCtl.camera.zoom + 1).clamp(5, 18)),
                                  onZoomOut: () => _mapCtl.move(
                                      _mapCtl.camera.center,
                                      (_mapCtl.camera.zoom - 1).clamp(5, 18)),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.info_outlined,
                        size: 16, color: AppColors.muted),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                          'موقع التسليم محدد على الخريطة (دقة تقريبية 20 م)',
                          style: t(12, color: AppColors.muted)),
                    ),
                  ],
                ),
                // GPS unavailable: the map is on the region centre.
                if (!_gpsLocated && !_locating) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(Icons.location_city_outlined,
                          size: 16, color: AppColors.muted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text('دي مركز منطقتك لحد ما تحدد موقعك',
                            style: t(12, color: AppColors.muted)),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                if (live.active) ...[
                  TextField(
                    key: const Key('delivery_pickup'),
                    controller: _pickup,
                    style: t(15, weight: FontWeight.w700),
                    decoration: _field('هيستلم المندوب من فين؟',
                        prefixIcon: const Icon(Icons.storefront_outlined,
                            color: AppColors.orange)),
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  key: const Key('delivery_address'),
                  controller: _address,
                  focusNode: _addressFocus,
                  style: t(15, weight: FontWeight.w700),
                  decoration: _field(live.active ? 'عنوان التسليم (عندك)' : 'عنوان الاستلام',
                      prefixIcon: const Icon(Icons.location_on_outlined,
                          color: AppColors.orange)),
                  onChanged: (v) {
                    // Typing keeps the typed text; clearing it hands
                    // the field back to the map coordinates.
                    if (v.trim().isEmpty) {
                      setState(() {
                        _manualAddress = false;
                        _address.text = _coordsText(_pin);
                        _address.selection = TextSelection.fromPosition(
                            TextPosition(offset: _address.text.length));
                      });
                    } else {
                      _manualAddress = true;
                    }
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TonalButton(
                        label: 'موقعي الحالي (GPS)',
                        icon: Icons.my_location_outlined,
                        onTap: _useGps,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TonalButton(
                        label: 'تحديد يدوي',
                        icon: Icons.edit_location_outlined,
                        onTap: _useManual,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                if (_manualAddress) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _useMapLocation,
                      child: Text('استخدام موقع الخريطة',
                          style: t(13,
                              weight: FontWeight.w700,
                              color: AppColors.orange)),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const SectionHeader(title: 'تفاصيل المشوار'),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('delivery_details'),
                  controller: _details,
                  maxLines: 4,
                  style: t(14),
                  decoration: _field('تفاصيل المشوار',
                      hint:
                          'مثال: استلم ظرف من مكتبة في شارع عباس العقاد ووصّله لعنوان الاستلام'),
                ),
                const SizedBox(height: 20),
                const SectionHeader(title: 'أجرة التوصيل'),
                const SizedBox(height: 12),
                TextField(
                  controller: _fare,
                  keyboardType: TextInputType.number,
                  style: t(15, weight: FontWeight.w700),
                  decoration: _field('أجرة مقترحة (اختياري)',
                      prefixIcon: const Icon(Icons.payments_outlined,
                          color: AppColors.orange)),
                ),
                const SizedBox(height: 12),
                const FeeExplainCard(
                    text:
                        'ولو سبتها فاضية المندوب يقترح الأجرة بعد قبول الطلب ولا يبدأ التوصيل إلا بموافقتك'),
                const SizedBox(height: 12),
                const CodNoticeCard(
                    text: 'الأجرة تُدفع كاش للمندوب عند الاستلام'),
                const SizedBox(height: 16),
                OrangeButton(
                  label: 'تأكيد الطلب',
                  icon: Icons.check_circle_outline,
                  onTap: _confirm,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Orange map pin (shared by the flutter_map marker and the canvas).
class _MapPin extends StatelessWidget {
  const _MapPin();

  @override
  Widget build(BuildContext context) {
    return const Stack(
      alignment: Alignment.topCenter,
      children: [
        Icon(Icons.location_on, size: 44, color: AppColors.orange),
        Positioned(
          top: 10,
          child: Icon(Icons.circle, size: 10, color: Colors.white),
        ),
      ],
    );
  }
}

/// +/- zoom controls overlaid on the map.
class _ZoomButtons extends StatelessWidget {
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  const _ZoomButtons({required this.onZoomIn, required this.onZoomOut});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _zoomBtn(Icons.add_outlined, onZoomIn),
        const SizedBox(height: 6),
        _zoomBtn(Icons.remove_outlined, onZoomOut),
      ],
    );
  }

  Widget _zoomBtn(IconData icon, VoidCallback onTap) {
    return Material(
      color: AppColors.card,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 20, color: AppColors.heading),
        ),
      ),
    );
  }
}

/// Keyless canvas fallback: streets/blocks drawn with CustomPaint +
/// the same pin. Used when OSM tiles fail (no network) and forced
/// by the ?map=canvas deep link for screenshots. Coordinates are
/// approximate — the map is a design-phase representation.
class _CanvasMap extends StatefulWidget {
  final LatLng pin;
  final double zoom;
  final ValueChanged<LatLng> onTap;
  final ValueChanged<double> onZoom;
  const _CanvasMap(
      {required this.pin,
      required this.zoom,
      required this.onTap,
      required this.onZoom});

  @override
  State<_CanvasMap> createState() => _CanvasMapState();
}

class _CanvasMapState extends State<_CanvasMap> {
  // Pin position in canvas coordinates (starts centred).
  Offset? _pinOffset;

  double get _degPerPx => 0.0016 / (widget.zoom / 13);

  LatLng _latLngFor(Offset o, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    return LatLng(
      widget.pin.latitude + (c.dy - o.dy) * _degPerPx,
      widget.pin.longitude + (o.dx - c.dx) * _degPerPx,
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        final size = Size(constraints.maxWidth, 240);
        final pinPos = _pinOffset ?? Offset(size.width / 2, size.height / 2);
        return Stack(
          children: [
            GestureDetector(
              onTapDown: (d) {
                setState(() => _pinOffset = d.localPosition);
                widget.onTap(_latLngFor(d.localPosition, size));
              },
              child: CustomPaint(
                size: size,
                painter: _StreetsPainter(zoom: widget.zoom),
              ),
            ),
            Positioned(
              left: pinPos.dx - 22,
              top: pinPos.dy - 44,
              child: const SizedBox(width: 44, height: 48, child: _MapPin()),
            ),
            Positioned(
              left: 10,
              bottom: 10,
              child: _ZoomButtons(
                onZoomIn: () => widget.onZoom(1),
                onZoomOut: () => widget.onZoom(-1),
              ),
            ),
            Positioned(
              right: 10,
              top: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.card.withValues(alpha: 0.9),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                    live.active
                        ? 'خريطة الموقع'
                        : 'الخريطة محتاجة اتصال بالسيرفر — هتشتغل لما نتصل',
                    style: t(11,
                        weight: FontWeight.w800, color: AppColors.muted)),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Drawn streets: light ground, a river band, white blocks, grey
/// roads and one green park. Deterministic per cell — no randomness.
class _StreetsPainter extends CustomPainter {
  final double zoom;
  _StreetsPainter({required this.zoom});

  @override
  void paint(Canvas canvas, Size size) {
    final ground = Paint()..color = const Color(0xFFE8EDF3);
    canvas.drawRect(Offset.zero & size, ground);

    // River band (diagonal, top-left to bottom-right).
    final river = Paint()..color = const Color(0xFFBFD9E8);
    final riverPath = Path()
      ..moveTo(size.width * 0.62, -10)
      ..lineTo(size.width * 0.78, -10)
      ..lineTo(size.width * 0.30, size.height + 10)
      ..lineTo(size.width * 0.14, size.height + 10)
      ..close();
    canvas.drawPath(riverPath, river);

    // City blocks: white rounded rects on a jittered grid.
    final cell = 52 * (zoom / 13);
    final block = Paint()..color = Colors.white;
    final road = Paint()
      ..color = const Color(0xFFD5DDE6)
      ..strokeWidth = 5;
    for (var gx = -1; gx * cell < size.width + cell; gx++) {
      for (var gy = -1; gy * cell < size.height + cell; gy++) {
        final jx = ((gx * 7 + gy * 3) % 3) * 4.0;
        final jy = ((gx * 5 + gy * 11) % 3) * 4.0;
        final r = Rect.fromLTWH(
            gx * cell + 8 + jx, gy * cell + 8 + jy, cell - 16, cell - 16);
        // Skip blocks that fall on the river band.
        if (r.center.dx > size.width * 0.30 &&
            r.center.dx < size.width * 0.72 &&
            r.center.dy > size.height * 0.15 &&
            r.center.dy < size.height * 0.85) {
          continue;
        }
        canvas.drawRRect(
            RRect.fromRectAndRadius(r, const Radius.circular(6)), block);
      }
    }
    // Main roads.
    canvas.drawLine(Offset(0, size.height * 0.34),
        Offset(size.width, size.height * 0.30), road);
    canvas.drawLine(Offset(size.width * 0.42, 0),
        Offset(size.width * 0.46, size.height), road);
    // Park.
    final park = Paint()..color = const Color(0xFFCDE8D2);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTWH(
                size.width * 0.08, size.height * 0.58, cell * 1.4, cell),
            const Radius.circular(8)),
        park);
  }

  @override
  bool shouldRepaint(covariant _StreetsPainter oldDelegate) =>
      oldDelegate.zoom != zoom;
}
