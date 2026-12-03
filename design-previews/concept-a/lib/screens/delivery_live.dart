import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;
import 'package:laqino_api/laqino_api.dart' as api;
import '../live.dart';
import '../page.dart';
import '../theme.dart';

/// Live tracking for an independent delivery order (POST /api/delivery/orders).
/// Polls the order list every 5s; when a courier is on the way it also polls
/// GET /api/delivery/orders/<id>/courier-location and draws it on an OSM map.
class DeliveryLiveTrackingPage extends StatefulWidget {
  final int orderId;
  const DeliveryLiveTrackingPage({super.key, required this.orderId});
  @override
  State<DeliveryLiveTrackingPage> createState() => _DeliveryLiveTrackingPageState();
}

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

class _DeliveryLiveTrackingPageState extends State<DeliveryLiveTrackingPage> with WidgetsBindingObserver {
  final _map = MapController();
  bool _mapReady = false;
  Map? _o;
  Map? _loc;
  String? _err;
  Timer? _timer;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
  }

  // التطبيق في الخلفية: وقّف الاستعلام الدوري، وارجع فورًا لما يرجع قدّام.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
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
        setState(() { _o = o; _loc = loc; _err = o == null ? 'الطلب مش موجود' : null; });
        final la = (loc?['lat'] as num?)?.toDouble(), ln = (loc?['lng'] as num?)?.toDouble();
        if (la != null && ln != null && _mapReady) _map.move(LatLng(la, ln), _map.camera.zoom);  // الكاميرا تتبع المندوب
      }
    } catch (e) {
      if (mounted) setState(() => _err = 'اتأكد من الاتصال');
    }
  }

  Future<bool> _confirm(String msg) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(content: Text(msg), actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
        TextButton(key: const Key('confirm_yes'), onPressed: () => Navigator.pop(c, true), child: const Text('أيوه')),
      ]),
    );
    return r == true;
  }

  Future<void> _do(Future<void> Function() fn) async {
    setState(() => _busy = true);
    try {
      await fn();
    } catch (e) {
      if (mounted) showAppSnack(context, e is api.ApiError ? e.message : 'حصل خطأ');
    }
    if (mounted) setState(() => _busy = false);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final st = '${o?['status'] ?? ''}';
    final lat = (_loc?['lat'] as num?)?.toDouble();
    final lng = (_loc?['lng'] as num?)?.toDouble();
    return PageScaffold(
      child: ListView(padding: EdgeInsets.zero, children: [
        const PageHeader(title: 'تتبع المشوار', subtitle: 'مشوار دليفري'),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (_err != null) Text(_err!, style: t(13, color: AppColors.muted)),
            if (o == null && _err == null) const Center(child: CircularProgressIndicator()),
            if (o != null) ...[
              AppCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(deliveryStatusAr[st] ?? st, key: const Key('delivery_status'), style: titleMd),
                  const SizedBox(height: 8),
                  Text('من: ${o['pickup_text']}', style: body),
                  Text('إلى: ${o['dropoff_text']}', style: body),
                  if (o['courier_name'] != null) ...[const SizedBox(height: 6), Text('المندوب: ${o['courier_name']}', style: titleSm)],
                  if (o['fee'] != null) ...[const SizedBox(height: 6), Text(o['fare_status'] == 'proposed' ? 'الأجرة المقترحة: ${o['fee']} ج (لسه محتاجة موافقتك)' : 'الأجرة: ${o['fee']} ج', key: const Key('delivery_fee'), style: titleSm)],
                  if (o['delivery_code'] != null && const {'assigned', 'heading_pickup', 'picked_up', 'heading_customer', 'arrived', 'awaiting_confirmation'}.contains(st)) ...[
                    const SizedBox(height: 6),
                    Text('كود التسليم: ${o['delivery_code']}', key: const Key('delivery_code'), style: titleSm),
                  ],
                ]),
              ),
              const SizedBox(height: 12),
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
                        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.tarekmarket.app'),
                        const SimpleAttributionWidget(source: Text('© OpenStreetMap contributors')),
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
              if (o['fare_status'] == 'proposed') ...[
                OrangeButton(label: 'موافق على الأجرة', onTap: _busy ? null : () => _do(() => live.client.approveDeliveryFare(widget.orderId))),
                const SizedBox(height: 8),
                TonalButton(label: 'ارفض الأجرة', onTap: _busy ? null : () => _do(() => live.client.rejectDeliveryFare(widget.orderId))),
                const SizedBox(height: 8),
              ],
              if (st == 'searching') ...[
                TonalButton(label: 'ابحث عن مندوب تاني', icon: Icons.refresh, onTap: _busy ? null : () => _do(() => live.client.retryDeliverySearch(widget.orderId))),
                const SizedBox(height: 8),
              ],
              if (st == 'completed') ...[
                Text('قيّم المندوب', style: t(13, weight: FontWeight.w800)),
                Row(children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      key: Key('rate_$i'),
                      icon: const Icon(Icons.star_border, color: AppColors.orange),
                      onPressed: _busy ? null : () => _do(() => live.client.rateDeliveryOrder(widget.orderId, i)),
                    ),
                ]),
              ],
              if (const {'searching', 'assigned'}.contains(st))
                TonalButton(label: 'إلغاء الطلب', icon: Icons.cancel_outlined, onTap: _busy ? null : () async { if (await _confirm('تلغي الطلب؟')) await _do(() => live.client.cancelDeliveryOrder(widget.orderId)); }),
            ],
          ]),
        ),
      ]),
    );
  }
}
