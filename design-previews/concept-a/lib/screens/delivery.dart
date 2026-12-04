import '../live.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' hide Path;
import '../data.dart';
import '../page.dart';
import '../theme.dart';
import 'tracking.dart';
import 'delivery_live.dart';
import 'my_delivery_orders.dart';

/// Screen a6-1 — «اطلب دليفري»: an independent courier errand
/// (no restaurant). Demo in v1: nothing is sent to a server
/// (no endpoint exists); confirm shows the sent state with the
/// shared tracking timeline.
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
  const DeliveryPage(
      {super.key, this.forceCanvas = false, this.regionName = 'مدينة نصر'});

  @override
  State<DeliveryPage> createState() => _DeliveryPageState();
}

class _DeliveryPageState extends State<DeliveryPage> {
  // Fallback centre: the demo region (Nasr City, Cairo). The real
  // first centre is the GPS fix; the region centre is used when GPS
  // is denied or unavailable.
  static const _demoPoint = LatLng(30.05, 31.32);

  final MapController _mapCtl = MapController();
  final _address = TextEditingController();
  final _pickup = TextEditingController();
  final _requestKey = 'd${DateTime.now().microsecondsSinceEpoch}';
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
    final c = regionCenterFor(widget.regionName);
    return c == null ? _demoPoint : LatLng(c.$1, c.$2);
  }

  @override
  void initState() {
    super.initState();
    _pin = _regionCenter;
    _address.text = _coordsText(_pin);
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
      final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 8),
          ));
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
    final rid = live.currentRegion?.id ?? live.userRegionId;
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
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => DeliveryLiveTrackingPage(orderId: r['id'] as int)));
    } catch (e) {
      if (mounted) {
        showAppSnack(context, e is api.ApiError ? e.message : 'اتأكد من الاتصال وحاول تاني');
      }
    }
    if (mounted) setState(() => _sending = false);
  }

  /// إنشاء الطلب بنفس منطق main لتعارض المنطقة: المحاولة الأولى بدون تأكيد،
  /// ولو السيرفر رد REGION_MISMATCH بنسأل العميل ونعيد المحاولة بالمنطقة اللي اختارها
  /// (اختيار المنطقة المحددة يشيل دبوس الـGPS المختلف، اختيار منطقة الـGPS يبقّي الدبوس).
  Future<Map?> _createOrder({required int rid, required double? fare, bool confirmMismatch = false, bool dropPin = true}) async {
    try {
      return await live.client.createDeliveryOrder(
        regionId: rid,
        pickupText: _pickup.text.trim(),
        dropoffText: _address.text.trim(),
        details: _details.text.trim(),
        offerFee: fare,
        dropoffLat: dropPin ? _pin.latitude : null,
        dropoffLng: dropPin ? _pin.longitude : null,
        requestKey: _requestKey,
        confirmMismatch: confirmMismatch,
      );
    } on api.ApiError catch (e) {
      final parts = e.message.split('|');
      if (parts.length < 5 || parts[0] != 'REGION_MISMATCH') rethrow;
      final selectedId = int.tryParse(parts[1]) ?? rid;
      final gpsId = int.tryParse(parts[2]) ?? rid;
      final selectedName = parts[3];
      final gpsName = parts[4];
      if (!mounted) return null;
      final useSelected = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('منطقة التوصيل')),
          content: Text(
              '${trArgs('الموقع الجغرافي يشير إلى «{0}» بينما منطقة التوصيل المختارة هي «{1}».', [gpsName, selectedName])}\n\n'
              '${tr('دوس «المنطقة المختارة» لاستخدامها (وهيتشال دبوس الـGPS المختلف)، أو «منطقة الـGPS» لاستخدامها.')}'),
          actions: [
            TextButton(key: Key('mismatch_gps'), onPressed: () => Navigator.pop(c, false), child: Text('منطقة الـGPS')),
            TextButton(key: Key('mismatch_selected'), onPressed: () => Navigator.pop(c, true), child: const Text('المنطقة المختارة')),
          ],
        ),
      );
      if (useSelected == null || !mounted) return null;
      return _createOrder(
        rid: useSelected ? selectedId : gpsId,
        fare: fare,
        confirmMismatch: true,
        dropPin: !useSelected,
      );
    }
  }

  void _confirm() {
    if (live.active) {
      if (!_sending) _confirmLive();
      return;
    }
    if (_address.text.trim().isEmpty || _details.text.trim().isEmpty) {
      showAppSnack(context, 'اكتب عنوان الاستلام وتفاصيل المشوار',
          icon: Icons.info_outline);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => DeliveryTrackingPage(
              address: _address.text.trim(),
              details: _details.text.trim(),
              fareText: _fare.text.trim(),
            )));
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
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          PageHeader(
            title: 'اطلب دليفري',
            subtitle: 'مشوار مندوب مستقل — من غير مطعم',
            action: const DemoBadge(),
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
                        Icon(Icons.chevron_left, color: AppColors.muted),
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
                              MarkerLayer(
                                markers: [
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
                    const DemoBadge(),
                  ],
                ),
                if (_manualAddress) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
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
                child: Text(live.active ? 'خريطة توضيحية' : 'خريطة توضيحية — تجريبي',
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

/// Confirmation after a delivery request — reuses the shared
/// tracking timeline + pickup-code card (tracking.dart), never a
/// second timeline.
class DeliveryTrackingPage extends StatelessWidget {
  final String address;
  final String details;
  final String fareText;
  const DeliveryTrackingPage(
      {super.key,
      required this.address,
      required this.details,
      required this.fareText});

  static const _steps = [
    ('تم إرسال الطلب', 'طلبك اتسجّل وبندوّر على مندوب', true, false),
    ('مندوب قبل الطلب', 'المندوب هيقبل المشوار ويقترح الأجرة', false, true),
    ('المندوب في الطريق', 'المندوب بيستلم وبيوصّل', false, false),
    ('تم التوصيل', 'سلّم الكود للمندوب عند الاستلام', false, false),
  ];

  @override
  Widget build(BuildContext context) {
    final fare = int.tryParse(fareText);
    return PageScaffold(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          const PageHeader(
            title: 'تتبع المشوار',
            subtitle: 'مشوار دليفري • تم الإرسال',
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                AppCard(
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: AppColors.greenSoft,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check_outlined,
                            color: AppColors.green, size: 26),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('تم إرسال طلبك', style: titleSm),
                            Text('بندوّر على مندوب يقبل المشوار',
                                style: caption),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                // Demo pickup code for the errand.
                const PickupCodeCard(
                    code: '7391', hint: 'شارك الكود مع المندوب عند الاستلام'),
                const SizedBox(height: 16),
                OrderTimelineCard(
                  statusLabel: 'بندوّر على مندوب',
                  badgeBg: AppColors.cream,
                  badgeColor: AppColors.orange,
                  progress: 0.25,
                  activeIcon: Icons.delivery_dining_outlined,
                  steps: _steps,
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_outlined,
                          color: AppColors.orange),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('عنوان الاستلام', style: caption),
                            Text(address, style: bodyBold),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('تفاصيل المشوار', style: caption),
                      const SizedBox(height: 4),
                      Text(details, style: bodyBold),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                FeeExplainCard(
                  text:
                      'ولو سبتها فاضية المندوب يقترح الأجرة بعد قبول الطلب ولا يبدأ التوصيل إلا بموافقتك',
                  footer: Row(
                    children: [
                      Text('أجرة التوصيل',
                          style: t(14, weight: FontWeight.w800)),
                      const Spacer(),
                      if (fare != null)
                        priceText(fare, color: AppColors.orange)
                      else
                        Text('تتحدد بعد قبول المندوب',
                            style: t(12,
                                weight: FontWeight.w700,
                                color: AppColors.orange)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const CodNoticeCard(
                    text: 'الأجرة تُدفع كاش للمندوب عند الاستلام'),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
