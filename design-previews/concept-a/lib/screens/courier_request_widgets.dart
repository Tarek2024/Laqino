import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme.dart';

/// حالات طلب المندوب اللي لسه شغالة (main: searching/assigned/heading_pickup
/// قابلة للإلغاء من صاحب الطلب).
const courierRequestCancellable = {'searching', 'assigned', 'heading_pickup'};
const courierRequestFinal = {'completed', 'cancelled', 'disputed'};

/// نص الحالة العلوي زي dltxt في main (shop.js).
String courierRequestStatusText(List items) {
  final q = items.where((x) => '${(x as Map)['status']}' == 'searching').length;
  if (q > 0) return 'جاري البحث عن مندوب…${q > 1 ? ' ($q طلبات)' : ''}';
  for (final x in items) {
    final m = x as Map;
    if (const {'assigned', 'heading_pickup'}.contains('${m['status']}')) {
      return m['courier_name'] != null ? 'المندوب ${m['courier_name']} في الطريق إليك' : 'المندوب في الطريق إليك';
    }
  }
  for (final x in items) {
    final s = '${(x as Map)['status']}';
    if (s == 'picked_up') return 'المندوب استلم الأوردر';
    if (s == 'heading_customer') return 'المندوب في الطريق للعميل';
  }
  if (items.isNotEmpty && '${(items.first as Map)['status']}' == 'completed') return 'آخر أوردر اتسلّم ✓';
  return 'جاهز — اضغط عند الحاجة لمندوب';
}

/// بطاقة «اطلب دليفري» الحية: زر + دوائر نابضة وهي بتدوّر على مندوب
/// (الـring في main) + سطر الحالة.
class CourierRequestHeader extends StatefulWidget {
  final List items;
  final bool busy;
  final VoidCallback onRequest;
  const CourierRequestHeader({super.key, required this.items, required this.busy, required this.onRequest});
  @override
  State<CourierRequestHeader> createState() => _CourierRequestHeaderState();
}

class _CourierRequestHeaderState extends State<CourierRequestHeader> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(seconds: 2));

  bool get _searching => widget.items.any((x) => '${(x as Map)['status']}' == 'searching');

  @override
  void initState() {
    super.initState();
    if (_searching) _pulse.repeat();
  }

  @override
  void didUpdateWidget(covariant CourierRequestHeader old) {
    super.didUpdateWidget(old);
    if (_searching && !_pulse.isAnimating) {
      _pulse.repeat();
    } else if (!_searching && _pulse.isAnimating) {
      _pulse.stop();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final searching = _searching;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: AppColors.cream, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        SizedBox(
          width: 190,
          height: 190,
          child: AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) => Stack(alignment: Alignment.center, children: [
              if (searching)
                for (var i = 0; i < 3; i++)
                  () {
                    final t = (_pulse.value + i / 3) % 1.0;
                    return Container(
                      key: Key('courier_ring_$i'),
                      width: 90 + t * 100,
                      height: 90 + t * 100,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.orange.withValues(alpha: (1 - t) * 0.55), width: 2),
                      ),
                    );
                  }(),
              SizedBox(
                width: 92,
                height: 92,
                child: FilledButton(
                  key: const Key('courier_request_btn'),
                  onPressed: widget.busy || searching ? null : widget.onRequest,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orange,
                    disabledBackgroundColor: AppColors.orange.withValues(alpha: 0.7),
                    padding: EdgeInsets.zero,
                    shape: const CircleBorder(),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    const Icon(Icons.two_wheeler, color: Colors.white, size: 30),
                    Text('اطلب دليفري', style: t(11, weight: FontWeight.w800, color: Colors.white)),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Text(courierRequestStatusText(widget.items), key: const Key('courier_request_status'), textAlign: TextAlign.center, style: t(13, weight: FontWeight.w800)),
      ]),
    );
  }
}

/// رقم المندوب: لينك اتصال (main: href="tel:").
Widget courierPhoneLink(String phone, {Key? key}) => InkWell(
      key: key,
      onTap: () => launchUrl(Uri.parse('tel:$phone')),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.call_outlined, size: 16, color: AppColors.orange),
          const SizedBox(width: 4),
          Directionality(textDirection: TextDirection.ltr, child: Text(phone, style: t(13, weight: FontWeight.w700, color: AppColors.orange))),
        ]),
      ),
    );

/// تأكيد + إلغاء (main: dlx: confirm('إلغاء طلب المندوب؟') ثم POST /delivery/orders/<id>/cancel).
Future<bool> confirmCancelCourier(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (c) => Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        title: const Text('إلغاء طلب المندوب؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('لأ')),
          TextButton(key: const Key('courier_cancel_confirm'), onPressed: () => Navigator.pop(c, true), child: const Text('إلغاء الطلب')),
        ],
      ),
    ),
  );
  return yes == true;
}
