import 'dart:async';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../polling.dart';
import '../ui.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../cart.dart';
import '../data.dart';
import '../guest_gate.dart';
import '../live.dart';
import 'delivery_live.dart';
import 'pharmacy_live.dart';
import 'tracking.dart';
import '../page.dart';
import '../theme.dart';
import '../out_of_region.dart';

/// Live cart + order tracking against the Laqino test server (Ahmed).
/// Rules (user decisions): the courier proposes the fare and the customer
/// approves it; shops are paid outside the app, the customer pays the courier
/// the fare in cash; a rejecting shop does not change the fare.

/// رقم واتساب دولي (مصر +20) لأي شكل الرقم اللي السيرفر بيبعته: 01xxxxxxxxx،
/// 1xxxxxxxxx، 0020…، 20…، أو فيه مسافات/شرطات. قبل كده الرقم من غير الصفر
/// كان بيطلع wa.me/10xxxxxxxx ومش بيفتح.
String waNumber(String p) {
  var d = p.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.startsWith('20')) return d;
  if (d.startsWith('0')) return '20${d.substring(1)}';
  if (d.startsWith('1') && d.length == 10) return '20$d';
  return d;
}

/// اسم حالة الطلب اللي العميل بيشوفه.
///
/// الحالات دي هي اللي السيرفر بيبعتها فعلاً: طلبات السلة (cart.py) بتمشي
/// searching → assigned → collecting → heading_customer → arrived، وطلبات
/// التوصيل (delivery_orders) بتمشي assigned → heading_pickup → picked_up →
/// heading_customer → arrived → awaiting_confirmation → completed، ومعاها
/// cancelled وdisputed. أربع حالات منهم (heading_pickup، picked_up،
/// awaiting_confirmation، disputed) كانت ناقصة، فكانت بتظهر للعميل كود
/// إنجليزي خام زي «awaiting_confirmation» مكان اسم الحالة.
String orderStatusLabel(String s) => switch (s) {
      'searching' => 'بندوّر على مندوب',
      'assigned' => 'مندوب قبل الطلب',
      'collecting' => 'المندوب بيستلم من المحلات',
      'heading_pickup' => 'المندوب في الطريق للاستلام',
      'picked_up' => 'تم استلام الطلب من المصدر',
      'heading_customer' => 'المندوب في الطريق إليك',
      'arrived' => 'المندوب وصل عندك',
      'awaiting_confirmation' => 'تم التسليم — أكّد الاستلام',
      'disputed' => 'عليه اعتراض',
      'completed' => 'تم التوصيل',
      'cancelled' || 'canceled' => 'اتلغى',
      _ => s,
    };

OrderStatus _stopStatus(String s) => OrderStatus.values
    .firstWhere((o) => o.apiValue == s, orElse: () => OrderStatus.newOrder);

/// الطلب اللي اتعمل فعلاً، جاي من جسم رد الـ409 بتاع السيرفر.
/// بنقرا الحقول اللي السيرفر بيبعتها بس — لو مفيش رقم طلب بنقول للمستخدم
/// نص السيرفر زي ما هو ومبنخترعش طلب.
/// سعر الوحدة في سطر كارت الروشتة. /api/cart بيرجّع price (سعر الوحدة)،
/// وردود تانية بترجّع unit_price — بنقرا الاتنين عشان السطر يعرض سعره بدل
/// «يحتاج مراجعة» (الإجمالي كان صح والسطر غلط).
num? cartLineUnitPrice(Map m) => (m['unit_price'] ?? m['price']) as num?;

/// نص إجمالي السطر في الكارت = سعر الوحدة × الكمية (أو line_total/total لو موجودين).
/// بيرجّع نص فاضي لو مفيش سعر خالص.
String cartLineTotalText(Map m) {
  final unit = cartLineUnitPrice(m);
  if (unit == null) return '';
  final qty = (m['qty'] as num?) ?? 1;
  final lt = (m['line_total'] ?? m['total'] ?? (unit * qty)) as num;
  final d = lt.toDouble();
  return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
}

class ExistingOrder {
  final int? id;
  final String? status;
  final num? total;
  // كود التسليم بتاع طلبات الدليفري (existing.delivery_code).
  final String? code;
  const ExistingOrder({this.id, this.status, this.total, this.code});
}

ExistingOrder existingOrderFrom409(Map? data) {
  if (data == null) return const ExistingOrder();
  // عقد السيرفر: 409 وفيه existing: {id, status, items_total} (صيدلية)
  // أو {id, status, delivery_code} (دليفري).
  final m = data['existing'] is Map
      ? (data['existing'] as Map)
      : (data['order'] is Map ? (data['order'] as Map) : data);
  final raw = m['id'] ?? m['order_id'];
  int? id;
  if (raw is num) id = raw.toInt();
  if (id == null && raw is String) id = int.tryParse(raw);
  final st = m['status']?.toString();
  final t = m['total'] ?? m['items_total'] ?? m['amount'];
  final dc = m['delivery_code']?.toString();
  return ExistingOrder(
      id: id,
      status: (st == null || st.isEmpty) ? null : st,
      total: t is num ? t : num.tryParse('${t ?? ''}'),
      code: (dc == null || dc.isEmpty) ? null : dc);
}

String pharmacyOrderStatusLabel(String s) => const {
      'new': 'جديد',
      'accepted': 'مقبول',
      'ready': 'جاهز',
      'delivered': 'اتسلّم',
      'canceled': 'ملغي',
      'cancelled': 'ملغي',
    }[s] ??
    s;

/// «الطلب ده اتبعت خلاص»: بنوري العميل الحقيقة (رقم الطلب وحالته وإجماليه
/// من السيرفر) وطريق يفتحه بيه، والمفتاح ما بيتغيّرش غير لو اختار بنفسه
/// إنه يبعت طلب جديد.
Future<void> showAlreadySentDialog(BuildContext context,
    {required CartModel cart,
    int? providerId,
    String? providerName,
    required ExistingOrder existing,
    required String serverMessage,
    bool delivery = false}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const Key('dup_order_dialog'),
      title: Text('الطلب ده اتبعت خلاص'),
      content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // نص السيرفر مكتوب للعميل، بنعرضه زي ما هو من غير أي بادئة.
            Text(serverMessage),
            if (existing.id != null)
              Text(trArgs('الطلب رقم #{0}', ['${existing.id}'])),
            if (existing.status != null)
              Text(trArgs('الحالة: {0}', [pharmacyOrderStatusLabel(existing.status!)])),
            if (existing.total != null)
              Text(trArgs('الإجمالي: {0} ج', ['${existing.total}'])),
            if (existing.code != null)
              Text(trArgs('كود التسليم: {0}', [existing.code!])),
          ]),
      actions: [
        if (existing.id != null)
          TextButton(
              key: const Key('dup_order_open'),
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => delivery
                        ? DeliveryLiveTrackingPage(orderId: existing.id!)
                        : const MyProductOrdersPage()));
              },
              child: Text('افتح الطلب')),
        if (providerId != null)
          TextButton(
            key: const Key('dup_order_new'),
            onPressed: () {
              cart.clearPharmacyRequestKey(providerId);
              Navigator.of(ctx).pop();
              showAppSnack(
                  context, 'المفتاح اتجدد — اضغط إرسال تاني لو عايز طلب جديد',
                  icon: Icons.info_outline);
            },
            child: Text('ابعت طلب جديد بدل ده')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(), child: Text('تمام')),
      ],
    ),
  );
}

class LiveCartPage extends StatefulWidget {
  final CartModel cart;
  const LiveCartPage({super.key, required this.cart});
  @override
  State<LiveCartPage> createState() => _LiveCartPageState();
}

class _LiveCartPageState extends State<LiveCartPage> {
  final _addr = TextEditingController();
  /// C1-02: رسالة التحقق بتاعة العنوان بتظهر على الحقل نفسه (errorText) مش
  /// سناك تحت الشاشة بس — «اطلب توصيل» بعنوان فاضي مايرجعش ساكت.
  String? _addrError;
  bool _busy = false;
  List<api.CartOrder>? _orders;
  /// سلة السيرفر: ردود الصيدليات (cart_rx) بتعيش هناك مش في CartModel المحلي.
  api.Cart? _serverCart;
  bool _rxBusy = false;

  @override
  void initState() {
    super.initState();
    _loadOrders();
  }

  @override
  void dispose() {
    _addr.dispose();
    super.dispose();
  }

  Future<void> _loadOrders() async {
    if (!live.active) {
      // مفيش حساب مسجّل: مفيش طلبات على السيرفر نعرضها ولا نداءات.
      if (mounted) setState(() => _orders = []);
      return;
    }
    try {
      final o = await live.client.cartOrders();
      if (mounted) setState(() => _orders = o);
    } catch (_) {
      if (mounted) setState(() => _orders ??= []); // ميزة السلة مقفولة أو السيرفر مش متاح: نوقف الدوّارة
    }
    await _loadServerCart();
  }

  Future<void> _loadServerCart() async {
    try {
      final c = await live.client.cart();
      // مرآة محطات الروشتات في السلة المحلية عشان شريط السلة العايم يعدّها.
      widget.cart.setRxReplies(c.rxReplies);
      if (mounted) setState(() => _serverCart = c);
    } catch (_) {/* السلة على السيرفر مش متاحة: بنكمل بالسلة المحلية */}
  }

  List<Map> get _rxReplies => _serverCart?.rxReplies ?? const [];

  Future<void> _removeRx(Map r) async {
    if (_rxBusy) return;
    setState(() => _rxBusy = true);
    try {
      await live.client.cartRxReplyRemove(
          (r['prescription_id'] as num).toInt(), (r['provider_id'] as num).toInt());
      await _loadServerCart();
      if (mounted) showAppSnack(context, 'اتشال من السلة', icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _rxBusy = false);
    }
  }

  /// مفتاح إرسال ثابت للمحاولة الواحدة. قبل كده كان بيتولّد في كل ضغطة، فلو
  /// الطلب نجح على السيرفر وضاع الرد (timeout/نت) الضغط التاني كان بيبعت
  /// طلب تاني وأجرة توصيل تانية. بيتغير بس بعد نجاح أو تغيّر محتوى السلة.
  String? _requestKey;
  String? _requestKeyFp;

  String _cartFp(List<CartLine> lines) => lines
      .map((l) => '${l.shopId}:${l.itemId}:${l.qty}:${l.optionIds.join(',')}')
      .join('|');

  String _keyFor(List<CartLine> lines) {
    final fp = _cartFp(lines);
    if (_requestKey == null || _requestKeyFp != fp) {
      _requestKey = 'app-${DateTime.now().microsecondsSinceEpoch}';
      _requestKeyFp = fp;
    }
    return _requestKey!;
  }

  /// احتياطي لما السلة الموحّدة تكون مقفولة على السيرفر (404): سلة فيها
  /// صيدلية بس بتتبعت على مسار الصيدلية المباشر (طلب لكل صيدلية، سطر لكل
  /// منتج). الحالة العادية (محل + صيدلية أو صيدلية بس) بقت بتمر على
  /// POST /cart/pharmacy-items + /cart/checkout فوق، فمفيش سطور بتفضل ورا.
  Future<void> _sendPharmacyOnly(CartModel cart, List<CartLine> lines) async {
    final byProvider = <int, List<CartLine>>{};
    for (final l in lines) {
      byProvider.putIfAbsent(l.providerId, () => []).add(l);
    }
    var sent = 0;
    for (final e in byProvider.entries) {
      // مفتاح لكل صيدلية على حدة. قبل كده كان مفتاح واحد للسلة كلها، والسيرفر
      // (UNIQUE(customer_id, request_key)) كان بيرد «مكرر» للصيدلية التانية
      // فطلبها ما كانش بيتعمل والتطبيق كان بيفضّي سطورها ويقول نجح.
      final key = cart.pharmacyRequestKey(e.key);
      try {
        await live.client.orderFromPharmacy(
          e.key,
          items: [
            for (final l in e.value) {'offer_id': l.offerId, 'qty': l.qty}
          ],
          dropoffText: _addr.text.trim(),
          requestKey: key,
          regionId: live.activeRegionId,
        );
      } on api.ApiError catch (err) {
        if (err.status == 409) {
          // 409 هنا معناه إن الطلب ده اتعمل فعلاً على السيرفر والرد ضاع، أو إن
          // المفتاح اتحرق على طلب تاني. في الحالتين المفتاح بيفضل زي ما هو:
          // إعادة الإرسال بنفس المفتاح مش بتعمل طلب تاني (كان بيفضل يمسح
          // المفتاح، فأول إعادة محاولة بتعمل طلب تاني وأجرة توصيل تانية).
          // المفتاح بيتغيّر بس لما العميل يختار صراحةً «ابعت طلب جديد بدل ده».
          final ex = existingOrderFrom409(err.data);
          if (mounted) {
            await showAlreadySentDialog(context,
                cart: cart,
                providerId: e.key,
                providerName: e.value.first.providerName,
                existing: ex,
                serverMessage: err.message);
          }
          return;
        }
        rethrow;
      }
      cart.clearPharmacy(e.key);
      cart.clearPharmacyRequestKey(e.key);
      sent++;
    }
    if (!mounted) return;
    showAppSnack(
        context, trArgs('الطلب اتسجل ({0}) — الصيدلية هترد', [sent]),
        icon: Icons.check_circle_outline);
  }

  /// أصناف صيدلية على سلة السيرفر مش في سلة التطبيق. بنسأل العميل: تضاف للطلب
  /// ولا يكمل من غيرها؟ (true = ضيفها)
  Future<bool> _askExtraPharmacyLines(
      List<(api.CartPharmacyGroup, api.CartPharmacyLine)> extra) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('في أصناف صيدلية في سلة حسابك مش ظاهرة هنا'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (g, l) in extra)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(trArgs(
                    '{0} × {1} — صيدلية {2}', ['${l.qty}', l.title, g.name])),
              ),
          ],
        ),
        actions: [
          TextButton(
              key: const Key('extra_ph_skip'),
              onPressed: () => Navigator.pop(c, false),
              child: const Text('استمر من غيرها')),
          FilledButton(
              key: const Key('extra_ph_add'),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('ضيفها للطلب')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _checkout() async {
    final cart = widget.cart;
    if (_busy) return;
    if (!live.active) {
      showAppSnack(context, 'سجّل دخولك الأول عشان تبعت الطلب', icon: Icons.info_outline);
      return;
    }
    if (_addr.text.trim().length < 5) {
      setState(() => _addrError = tr('اكتب عنوان التسليم بالتفصيل'));
      showAppSnack(context, 'اكتب عنوان التسليم بالتفصيل', icon: Icons.info_outline);
      return;
    }
    if (_addrError != null) setState(() => _addrError = null);
    setState(() => _busy = true);
    try {
      for (final l in cart.shopLines) {
        if (l.shopId == 0 || l.itemId == 0) {
          throw api.ApiError(400, trArgs('الصنف {0} مش من السيرفر. امسح السلة وضيف من المطاعم', [l.displayName]));
        }
      }
      // سقف الكمية: السيرفر بيرفض أي كمية أكبر من kMaxLineQty. الفحص هنا قبل
      // clearCart عشان ما نفضّيش سلة السيرفر على طلب مرفوض من الأول.
      for (final l in cart.lines) {
        if (l.qty < 1 || l.qty > kMaxLineQty) {
          throw api.ApiError(400, trArgs('الكمية القصوى للصنف 50', []));
        }
      }
      // قرار المالك (10:45 ص): كل الطلبات بتمر على السلة — محل واحد أو أكتر =
      // طلب واحد بتوصيلة واحدة ومندوب واحد وأجرة واحدة (محطة لكل محل).
      // مسار main (POST /shops/<id>/order) بيفضل زي ما هو على السيرفر ويُستعمل
      // احتياطيًا لما ميزة السلة تكون مقفولة (404) والطلب من محل واحد بس.
      final shopIds = cart.shopLines.map((l) => l.shopId).toSet();
      final requestKey = _keyFor(cart.lines);
      // /cart/clear بيمسح cart_items وcart_rx_items مع بعض، فلو نضّفنا السلة
      // قبل الطلب لازم نرجّع ردود الصيدليات بعدها، وإلا محطة الصيدلية تضيع
      // والطلب يطلع من غير الدوا خالص.
      var rxKeep = _rxReplies;
      var serverPh = const <api.CartPharmacyGroup>[];
      try {
        final sc = await live.client.cart();
        rxKeep = sc.rxReplies;
        serverPh = sc.pharmacyProducts;
      } catch (_) {/* السلة على السيرفر مش متاحة: بنكمل باللي في الحالة */}
      // سطور صيدلية محفوظة على السيرفر ومش في سلة التطبيق (اتضافت من الويب أو
      // من جهاز تاني). clearCart بيمسح سلة السيرفر، فكانت بتضيع من غير ما حد
      // يحس إن صنف ناقص من الطلب. بنعرضهم ونسأل العميل قبل ما نكمل.
      final localPhKeys = {
        for (final l in cart.pharmacyLines) '${l.providerId}:${l.offerId}'
      };
      final extraPh = <(api.CartPharmacyGroup, api.CartPharmacyLine)>[
        for (final g in serverPh)
          for (final l in g.lines)
            if (l.unavailable != true &&
                !localPhKeys.contains('${g.providerId}:${l.offerId}'))
              (g, l),
      ];
      var includeExtra = false;
      if (extraPh.isNotEmpty) {
        if (!mounted) return;
        setState(() => _busy = false); // الديالوج مش جزء من الإرسال
        includeExtra = await _askExtraPharmacyLines(extraPh);
        if (!mounted) return;
        setState(() => _busy = true);
      }
      try {
        await live.client.clearCart();
        for (final l in cart.shopLines) {
          await live.client.addToCart(l.shopId, l.itemId,
              qty: l.qty,
              optionIds: l.optionIds,
              regionId: live.activeRegionId);
        }
        // منتجات الصيدلية بتتحط في نفس السلة الموحّدة (محطة صيدلية لكل صيدلية)،
        // فالطلب بيطلع واحد بمحطتين: محل + صيدلية. قبل كده كانت سطور الصيدلية
        // بتفضل في السلة المحلية لوحدها فما كانتش بتتبعت خالص.
        final phIds = <int>{for (final l in cart.pharmacyLines) l.providerId};
        for (final l in cart.pharmacyLines) {
          await live.client.cartPharmacyItem(l.providerId, l.offerId,
              qty: l.qty, regionId: live.activeRegionId);
        }
        if (includeExtra) {
          for (final (g, l) in extraPh) {
            await live.client.cartPharmacyItem(g.providerId, l.offerId,
                qty: l.qty, regionId: live.activeRegionId);
          }
        }
        for (final rx in rxKeep) {
          final rid = (rx['prescription_id'] as num?)?.toInt();
          final pid = (rx['provider_id'] as num?)?.toInt();
          if (rid == null || pid == null) continue;
          await live.client.cartRxReply(rid, pid);
        }
        final r = await live.client.checkout(_addr.text.trim(), requestKey,
            regionId: live.activeRegionId,
            // نفس المفتاح على إعادة المحاولة؛ بيتجدد بعد النجاح (فوق).
            idempotencyKey: requestKey);
        // نجح: المحاولة خلصت، فمفتاح جديد للطلب الجاي.
        _requestKey = null;
        _requestKeyFp = null;
        cart.clearShopLines();
        // السلة اتاستهلكت في الطلب، فمحطات الروشتات كمان خلصت: بادج السلة يرجع
        // صفر بدل ما يفضل على عدد الروشتات اللي اتطلبت.
        widget.cart.setRxReplies(const []);
        for (final pid in phIds) {
          cart.clearPharmacy(pid);
          cart.clearPharmacyRequestKey(pid);
        }
        if (!mounted) return;
        Navigator.of(context).pushReplacement(MaterialPageRoute(
            builder: (_) => LiveTrackingPage(orderId: r['id'] as int)));
        return;
      } on api.ApiError catch (e) {
        // OUT_OF_REGION (403): الطلب من منطقة تانية — حوار يحوّل منطقة
        // العميل لمنطقة المحل، وبعدها محاولة واحدة تانية.
        if (e.status == 403 && e.data != null) {
          if (!mounted) rethrow;
          if (await showOutOfRegionDialog(context, e)) {
            if (!mounted) return;
            return _checkout();
          }
          rethrow;
        }
        // 409 نوعين: (1) الطلب ده اتعمل فعلاً والرد ضاع — السيرفر بيرجّع
        // existing بالطلب؛ بنوريه للعميل ونفتحه، ومبنقولش «ما اتبعتش».
        // (2) تعارض حقيقي (محل مقفول/حد المحطات/سعر اتغيّر) — ساعتها بس
        // الجملة دي صح، والسطور بتفضل في السلة.
        if (e.status == 409) {
          final ex = existingOrderFrom409(e.data);
          if (ex.id != null) {
            if (mounted) {
              await showAlreadySentDialog(context,
                  cart: cart,
                  existing: ex,
                  serverMessage: e.message,
                  delivery: true);
            }
            return;
          }
          if (mounted) {
            showAppSnack(
                context,
                trArgs('الطلب ما اتبعتش: {0} — السلة زي ما هي', [e.message]),
                icon: Icons.error_outline);
          }
          return;
        }
        // 404 = مفتاح السلة مطفي على السيرفر: محل واحد يرجع لمسار main نفسه،
        // وسلة صيدلية بس ترجع لمسار الصيدلية المباشر بمفتاح لكل صيدلية.
        if (e.status != 404) rethrow;
        if (shopIds.isEmpty && cart.pharmacyLines.isNotEmpty) {
          await _sendPharmacyOnly(cart, cart.pharmacyLines);
          return;
        }
        if (shopIds.length != 1) rethrow;
      }
      final r = await live.client.orderFromShop(
        shopIds.first,
        items: [
          for (final l in cart.shopLines)
            {'item_id': l.itemId, 'qty': l.qty, 'option_ids': l.optionIds}
        ],
        dropoffText: _addr.text.trim(),
        requestKey: requestKey,
        regionId: live.activeRegionId,
      );
      cart.clearShopLines();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(
          builder: (_) =>
              DeliveryLiveTrackingPage(orderId: (r['id'] as num).toInt())));
    } catch (e) {
      if (mounted) {
        showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'),
            icon: Icons.error_outline);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// مجموعة «صيدلية [الاسم]» جوه نفس السلة: نفس شكل مجموعة المحل، والكمية
  /// والحذف شغالين على سطور الصيدلية زي المحلات.
  Widget _pharmacyGroup(CartModel cart, int providerId) {
    final lines = cart.pharmacyLinesFor(providerId);
    if (lines.isEmpty) return const SizedBox.shrink();
    final n = lines.first.providerName.trim();
    final title = n.startsWith('صيدلية') ? n : trArgs('صيدلية {0}', [n]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.medication_outlined,
                  size: 18, color: AppColors.orange),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(title,
                      key: Key('cart_ph_group_$providerId'),
                      style: t(15,
                          weight: FontWeight.w800,
                          color: AppColors.heading))),
            ]),
            const SizedBox(height: 10),
            ...lines.map((l) => Padding(
                  key: Key('cart_ph_line_${l.offerId}'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    FoodPhoto(
                        asset: l.photo,
                        seed: l.displayName,
                        icon: l.icon,
                        height: 64,
                        width: 64,
                        radius:
                            const BorderRadius.all(Radius.circular(12))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.displayName,
                                style: t(14, weight: FontWeight.w800)),
                            const SizedBox(height: 4),
                            Text(trArgs('{0} ج', [l.price]),
                                style: t(14,
                                    weight: FontWeight.w800,
                                    color: AppColors.orange)),
                          ]),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppColors.orange.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // نفس الترتيب الموحد: − qty +.
                          _stepBtn(Icons.remove_outlined, () {
                            cart.setPharmacyQty(
                                providerId: providerId,
                                providerName: l.providerName,
                                offerId: l.offerId,
                                name: l.name, nameAr: l.nameAr, nameEn: l.nameEn,
                                price: l.price,
                                photo: l.photo,
                                qty: l.qty - 1);
                          }),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 6),
                            child: Text('${l.qty}',
                                key: Key('cart_ph_qty_${l.offerId}'),
                                style: t(14, weight: FontWeight.w800)),
                          ),
                          _stepBtn(Icons.add_outlined, () {
                            cart.setPharmacyQty(
                                providerId: providerId,
                                providerName: l.providerName,
                                offerId: l.offerId,
                                name: l.name, nameAr: l.nameAr, nameEn: l.nameEn,
                                price: l.price,
                                photo: l.photo,
                                qty: l.qty + 1);
                          }),
                          IconButton(
                            key: Key('cart_ph_del_${l.offerId}'),
                            icon: const Icon(Icons.delete_outline, size: 18),
                            color: AppColors.red,
                            onPressed: () => cart.setPharmacyQty(
                                providerId: providerId,
                                providerName: l.providerName,
                                offerId: l.offerId,
                                name: l.name, nameAr: l.nameAr, nameEn: l.nameEn,
                                price: l.price,
                                photo: l.photo,
                                qty: 0),
                          ),
                        ],
                      ),
                    ),
                  ]),
                )),
            const Divider(height: 12),
            Row(children: [
              Text(tr('إجمالي الصيدلية'),
                  style: t(13, color: AppColors.muted)),
              const Spacer(),
              Text(trArgs('{0} ج', [cart.pharmacySubtotalById(providerId)]),
                  key: Key('cart_ph_total_$providerId'),
                  style: t(13, weight: FontWeight.w800)),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _group(CartModel cart, String shop) {
    final lines = cart.linesFor(shop);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // اسم المحل بلغة الواجهة الحالية من خريطة الأسماء (بالـid)، وإلا
            // الاسم المخزّن على السطر زي ما هو.
            Text(
                () {
                  final id = lines.isEmpty ? 0 : lines.first.shopId;
                  final n = id > 0 ? pickName(live.shopName(id), 'name') : '';
                  return n.isEmpty ? shop : n;
                }(),
                style: t(15, weight: FontWeight.w800, color: AppColors.heading)),
            const SizedBox(height: 10),
            ...lines.map((l) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    FoodPhoto(
                        asset: l.photo,
                        seed: l.displayName,
                        icon: l.icon,
                        height: 64,
                        width: 64,
                        radius: const BorderRadius.all(
                            Radius.circular(12))),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.displayName,
                              style: t(14, weight: FontWeight.w800)),
                          Text(l.desc, style: caption),
                          const SizedBox(height: 4),
                          Text(trArgs('{0} ج', [l.price]),
                              style: t(14,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ],
                      ),
                    ),
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: AppColors.orange.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // ترتيب موحد في كل التطبيق: − qty + (والـRow في
                          // RTL بيعكسهم تلقائيًا).
                          _stepBtn(Icons.remove_outlined,
                              () => cart.setQtyLine(l, l.qty - 1)),
                          Padding(
                            padding:
                                const EdgeInsets.symmetric(horizontal: 6),
                            child: Text('${l.qty}',
                                style: t(14, weight: FontWeight.w800)),
                          ),
                          _stepBtn(Icons.add_outlined,
                              () => cart.setQtyLine(l, l.qty + 1)),
                        ],
                      ),
                    ),
                  ]),
                )),
            const Divider(height: 12),
            Row(
              children: [
                Text(trArgs('مجموع {0}', [shop]), style: t(13, color: AppColors.muted)),
                const Spacer(),
                Text(trArgs('{0} ج', [cart.shopSubtotal(shop)]),
                    style: t(13, weight: FontWeight.w800)),
                const SizedBox(width: 6),
                Text('تُدفع للمحل مباشرة',
                    style: t(11,
                        weight: FontWeight.w700, color: AppColors.green)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// رد صيدلية داخل السلة = محطة صيدلية في نفس الطلب (نفس المندوب والأجرة).
  Widget _rxGroup(Map r) {
    final name = '${r['pharmacy_name'] ?? 'صيدلية'}';
    final orderable = r['orderable'] == true;
    final lines = [...((r['lines'] as List?) ?? const [])];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text(trArgs('صيدلية {0}', [name]),
                    style: t(15, weight: FontWeight.w800, color: AppColors.heading))),
            IconButton(
                key: Key('cart_rx_remove_${r['prescription_id']}_${r['provider_id']}'),
                tooltip: tr('احذف من السلة'),
                onPressed: _rxBusy ? null : () => _removeRx(r),
                icon: Icon(Icons.close, size: 18, color: AppColors.muted)),
          ]),
          if (!orderable)
            Text('${r['problem'] ?? 'الرد مش متاح دلوقتي'}', style: t(12, color: AppColors.red))
          else ...[
            ...lines.map((l) {
              final m = l as Map;
              final unit = cartLineUnitPrice(m);
              final ok = m['available'] == true || unit != null;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  Expanded(
                      child: Text('${m['name']}${m['qty'] != null ? ' × ${m['qty']}' : ''}',
                          style: t(13, weight: FontWeight.w700))),
                  Text(ok && unit != null
                          ? trArgs('{0} ج', [cartLineTotalText(m)])
                          : 'يحتاج مراجعة',
                      style: t(12, color: AppColors.muted)),
                ]),
              );
            }),
            const Divider(height: 12),
            Row(children: [
              Text('مجموع الصيدلية', style: t(13, color: AppColors.muted)),
              const Spacer(),
              Text(trArgs('{0} ج', [r['subtotal']]), style: t(13, weight: FontWeight.w800)),
            ]),
            if (r['price_changed'] == true) ...[
              const SizedBox(height: 4),
              Text('سعر الصيدلية اتغيّر بعد ما ضفته — امسحه وضيفه تاني.',
                  style: t(11, color: AppColors.red)),
            ],
            if (r['complete'] != true) ...[
              const SizedBox(height: 4),
              Text('رد جزئي: الأصناف الناقصة مش داخلة الطلب.',
                  style: t(11, color: AppColors.muted)),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _stepBtn(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 30,
        height: 36,
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: AppColors.orange),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: ListenableBuilder(
        listenable: widget.cart,
        builder: (_, __) {
          final cart = widget.cart;
          return Column(children: [
            PageHeader(
                title: 'السلة',
                // a6: the "connected to the test server" label was removed
                // from shippable screens — the server address lives only
                // behind the login screen's long-press test gate.
                subtitle: 'رحلة متعددة المحلات'),
            Expanded(
              child: cart.lines.isEmpty && _rxReplies.isEmpty
                  ? ListView(padding: const EdgeInsets.all(16), children: [
                      const SizedBox(height: 24),
                      Center(
                          child: Icon(Icons.shopping_cart_outlined,
                              size: 64, color: AppColors.muted)),
                      const SizedBox(height: 12),
                      Center(child: Text('السلة فاضية', style: t(16, weight: FontWeight.w800))),
                      const SizedBox(height: 4),
                      Center(
                          child: Text('ضيف أكل من المطاعم — الطلب بيتبعت للسيرفر',
                              style: t(12, color: AppColors.muted))),
                      const SizedBox(height: 18),
                      if (live.active) ...[
                      Text('طلباتي', style: t(14, weight: FontWeight.w800, color: AppColors.heading)),
                      const SizedBox(height: 8),
                      if (_orders == null)
                        const Center(child: CircularProgressIndicator())
                      else if (_orders!.isEmpty)
                        Text('مفيش طلبات لسه', style: t(13, color: AppColors.muted))
                      else
                        ..._orders!.map((o) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                                    builder: (_) => LiveTrackingPage(orderId: o.id))),
                                child: Row(children: [
                                  Expanded(
                                      child: Text(trArgs('طلب #{0} • {1} محطة', [o.id, o.stops.length]),
                                          style: t(13, weight: FontWeight.w700))),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: AppColors.cream,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(orderStatusLabel(o.status),
                                        style: t(12,
                                            weight: FontWeight.w800,
                                            color: AppColors.orange)),
                                  ),
                                ]),
                              ),
                            )),
                      ],
                    ])
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      ...cart.shops.map((s) => _group(cart, s)),
                      ...cart.pharmacyProviderIds
                          .map((id) => _pharmacyGroup(cart, id)),
                      ..._rxReplies.map(_rxGroup),
                      // Fee explanation (shared FeeExplainCard) + the
                      // live fee value row as its footer.
                      FeeExplainCard(
                        text:
                            'المندوب بيقترح الأجرة بعد ما تبعت الطلب، وانت بتوافق عليها مرة واحدة. الأجرة بتتحدد بعد قبول المندوب.',
                        footer: Row(
                          children: [
                            Text('أجرة التوصيل',
                                style: t(14, weight: FontWeight.w800)),
                            const Spacer(),
                            Text(CartModel.feePendingLabel,
                                style: t(13,
                                    weight: FontWeight.w800,
                                    color: AppColors.orange)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // The rule, stated plainly on the screen.
                      const CodNoticeCard(),
                      const SizedBox(height: 10),
                      TextField(
                        key: const Key('cart_delivery_address'),
                        controller: _addr,
                        onChanged: (_) {
                          if (_addrError != null) {
                            setState(() => _addrError = null);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: tr('عنوان التسليم'),
                          errorText: _addrError,
                          prefixIcon: const Icon(
                              Icons.location_on_outlined,
                              color: AppColors.orange),
                          filled: true,
                          fillColor: AppColors.card,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: AppColors.line)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide:
                                  BorderSide(color: AppColors.line)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(
                                  color: AppColors.orange)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (!live.active)
                        AppCard(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('لازم تسجيل دخول عشان تبعت الطلب. السلة محفوظة لحد ما تدخل.',
                                    key: const Key('cart_login_needed'), style: caption),
                                const SizedBox(height: 10),
                                // نفس رسالة الدخول الزرقاء اللي في أي فعل تاني
                                // (قرار المالك 8 ديسمبر 2026).
                                SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    key: const Key('cart_login_btn'),
                                    label: Text(tr('تسجيل الدخول'),
                                        style: t(15,
                                            weight: FontWeight.w800,
                                            color: Colors.white)),
                                    icon: const Icon(Icons.login, size: 20),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: kLoginBlue,
                                      minimumSize: const Size.fromHeight(48),
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12)),
                                    ),
                                    onPressed: _busy
                                        ? null
                                        : () async {
                                            await openLoginScreen(context: context);
                                            if (mounted) setState(() {});
                                          },
                                  ),
                                ),
                              ]),
                        )
                      else
                        OrangeButton(
                          label: _busy ? 'جاري الإرسال...' : 'اطلب توصيل',
                          icon: Icons.check_circle_outline,
                          onTap: _busy ? null : _checkout,
                        ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }
}

class LiveTrackingPage extends StatefulWidget {
  final int orderId;
  /// نص الإشعار اللي فتح الصفحة: بنعرضه فورًا لحد ما الطلب يوصل من السيرفر.
  final String? seedTitle;
  final String? seedBody;
  const LiveTrackingPage({super.key, required this.orderId, this.seedTitle, this.seedBody});
  @override
  State<LiveTrackingPage> createState() => _LiveTrackingPageState();
}

class _LiveTrackingPageState extends State<LiveTrackingPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  // أنيميشن «بندوّر على مندوب» (نقطة 2 من ملاحظاته): نبض واضح بدل نص ساكن.
  // بتتعمل في initState (مش late في مكانها) عشان لو الصفحة اتقفلت قبل ما
  // الأنيميشن يتقرأ، dispose ما يحاولش ينشئها على شجرة متهدّية.
  late final AnimationController _pulse;
  api.CartOrder? _o;
  String? _err;
  AdaptivePoller? _poll;
  bool _lastOk = true;
  bool _busy = false;
  /// خطأ نهائي (404/403): وقفنا التحديث الدوري، فالرسالة متوعدش بتحديث تلقائي.
  bool _terminalError = false;
  // تقييم طلب السلة بعد التسليم — نفس تقييم الطلب العادي.
  int _stars = 5;
  final _rateComment = TextEditingController();
  // تعديل الأجرة: العميل بيعدّل الأجرة المقترحة ويبعتها للمندوب من تاني.
  bool _editFare = false;
  bool _sentCounter = false;
  final _fareCtl = TextEditingController();
  // Server-side reply window (cart_stop_reply_minutes) is an admin-only
  // setting; the agreed default is 30 and the server auto-rejects on expiry.
  static const int _replyMin = api.LaqinoApi.cartReplyMinutesDefault;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1100))
      ..repeat(reverse: true);
    WidgetsBinding.instance.addObserver(this);
    _firstLoad();
    _startTimer();
    ordersTick.addListener(_refresh);
  }

  /// تحديث دوري معقول: كل 5 ثواني (الويب بيسأل كل 8). المؤقت بيقف لما
  /// الطلب يخلص أو يتلغي، ولما التطبيق يروح الخلفية، وبيرجع لما يرجع.
  void _startTimer() {
    _poll?.dispose();
    _poll = AdaptivePoller(
      tick: () async {
        await _refresh();
        return _lastOk;
      },
      hasLive: () => _o != null && !_terminal(_o!.status),
    )..start();
  }

  void _stopTimer() {
    _poll?.pause();
  }

  static bool _terminal(String? s) =>
      s == 'completed' || s == 'cancelled' || s == 'canceled';

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
      _startTimer();
    } else {
      _stopTimer();
    }
  }

  /// Seconds left for a shop to reply before its stop auto-rejects.
  int _stopSecondsLeft(api.CartOrder o) =>
      o.createdAt + _replyMin * 60 - DateTime.now().millisecondsSinceEpoch ~/ 1000;

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ordersTick.removeListener(_refresh);
    _firstTimer?.cancel();
    _pulse.dispose();
    _poll?.dispose();
    _rateComment.dispose();
    _fareCtl.dispose();
    super.dispose();
  }

  /// أول قراءة بعد الفتح من إشعار: لو السيرفر لسه مابيرجّعش الطلب (سباق
  /// إنشاء) بنعيد 3 مرات بفاصل ثانية بدل ما نعرض خطأ في وش المستخدم.
  Timer? _firstTimer;

  /// ثانية قابلة للإلغاء: لو الشاشة اتقفلت المؤقت بيتلغي بدل ما يفضل معلّق.
  Future<void> _waitASecond() {
    final c = Completer<void>();
    _firstTimer = Timer(const Duration(seconds: 1), c.complete);
    return c.future;
  }

  Future<void> _firstLoad() async {
    for (var i = 0; i < 4; i++) {
      await _refresh();
      if (!mounted || _o != null || _terminalError) return;
      await _waitASecond();
      if (!mounted) return;
    }
  }

  Future<void> _refresh() async {
    try {
      final o = await live.client.cartOrder(widget.orderId);
      if (!mounted) return;
      setState(() { _o = o; _err = null; _terminalError = false; });
      // الطلب خلص أو اتلغى: مفيش جديد يتجاب كل 5 ثواني.
      if (_terminal(o.status)) _stopTimer();
    } catch (e) {
      // 404/403 = الطلب مش بتاعك أو اتمسح: نوقف التحديث الدوري ونعرض رسالة
      // واضحة مع زرار تحديث يدوي (مش وعد بتحديث تلقائي كل 5 ثواني).
      if (e is api.ApiError && (e.status == 404 || e.status == 403)) {
        _stopTimer();
        _terminalError = true;
      }
      if (!mounted) return;
      setState(() => _err = apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر'));
    }
  }

  Future<void> _act(Future<void> Function() f, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) showAppSnack(context, ok, icon: Icons.check_circle_outline);
    } catch (e) {
      if (mounted) showAppSnack(context, apiErrorText(e, fallback: 'تعذّر الاتصال'), icon: Icons.error_outline);
    }
    await _refresh();
    if (mounted) setState(() => _busy = false);
  }

  /// رقم واتساب دولي: الرقم المحلي المصري 01xxxxxxxxx يتحوّل لـ 201xxxxxxxxx.
  String _waNumber(String p) => waNumber(p);

  Future<void> _openCourier(Uri u) async {
    try {
      if (await launchUrl(u, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) showAppSnack(context, 'مش قادر أفتح التطبيق على الجهاز ده', icon: Icons.error_outline);
  }

  Widget _fareCard(api.CartOrder o) {
    if (o.fareStatus == 'proposed' && o.fee != null) {
      final counterAmount = o.counterAmount;
      final counterLeft = o.counterExpiresAt == null
          ? 0
          : o.counterExpiresAt! - DateTime.now().millisecondsSinceEpoch ~/ 1000;
      return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              o.courierName != null
                  ? trArgs('{0} اقترح أجرة التوصيل', [o.courierName])
                  : 'المندوب اقترح أجرة التوصيل',
              style: t(14, weight: FontWeight.w800)),
          const SizedBox(height: 6),
          priceText(o.fee!, size: 22, color: AppColors.orange),
          const SizedBox(height: 4),
          Text('كاش للمندوب عند الاستلام. الأصناف بتدفعها للمحل مباشرة.',
              style: t(12, color: AppColors.muted)),
          const SizedBox(height: 10),
          // نفس كارت المندوب (صورة/اسم/تقييم) اللي في الطلب العادي قبل الموافقة على الأجرة.
          if (o.courierId != null) ...[
            FareCourierCard(
                key: ValueKey('cart_fare_courier_${o.courierId}'),
                courierId: o.courierId!,
                name: o.courierName ?? ''),
            const SizedBox(height: 10),
          ],
          if (counterAmount != null) ...[
            // بعت أجرة معدّلة: الأجرة الأصلية لسه قدامه، والمندوب بيرد قبل ما الوقت يخلص.
            Container(
              key: const Key('cart_counter_waiting'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.cream,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.orange),
              ),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        trArgs('بعتت للمندوب أجرة {0} ج — مستني ردّه',
                            [counterAmount.round()]),
                        style: bodyBold),
                    const SizedBox(height: 4),
                    Text(
                        counterLeft <= 0
                            ? 'خلص وقت الرد — الأجرة الأصلية لسه قدامك'
                            : counterLeft < 60
                                ? 'باقي أقل من دقيقة لرد المندوب'
                                : trArgs('باقي {0} دقيقة لرد المندوب',
                                    [(counterLeft + 59) ~/ 60]),
                        style: t(12, color: AppColors.muted)),
                  ]),
            ),
          ] else if (_editFare) ...[
            TextField(
              key: const Key('cart_fare_counter_field'),
              controller: _fareCtl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: tr('الأجرة اللي عايزها (ج)'),
                hintText: tr('مثال: 25'),
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 8),
            OrangeButton(
              key: const Key('cart_fare_counter_send'),
              label: 'ابعت للمندوب',
              icon: Icons.send_outlined,
              onTap: _busy
                  ? null
                  : () {
                      final v = double.tryParse(_fareCtl.text.trim());
                      if (v == null || v <= 0) {
                        showAppSnack(context, 'اكتب أجرة صحيحة',
                            icon: Icons.info_outline);
                        return;
                      }
                      setState(() {
                        _editFare = false;
                        _sentCounter = true;
                      });
                      _act(() async => live.client.cartFareCounter(o.id, v),
                          'بعتت الأجرة للمندوب — مستني ردّه');
                    },
            ),
            Center(
              child: TextButton(
                key: const Key('cart_fare_counter_cancel'),
                onPressed:
                    _busy ? null : () => setState(() => _editFare = false),
                child: Text('إلغاء',
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.muted)),
              ),
            ),
          ] else ...[
            Row(children: [
              Expanded(
                  child: OrangeButton(
                      label: 'قبول',
                      icon: Icons.check_outlined,
                      onTap: _busy
                          ? null
                          : () => _act(
                              () => live.client.approveFare(o.id, seenFee: o.fee),
                              'تمت الموافقة على الأجرة'))),
              const SizedBox(width: 8),
              Expanded(
                  child: OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _act(() => live.client.rejectFare(o.id),
                              'رفضت الأجرة وهندوّر على مندوب تاني'),
                      child: Text('رفض',
                          style: t(14,
                              weight: FontWeight.w800, color: AppColors.red)))),
            ]),
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                key: const Key('cart_fare_edit'),
                onPressed: _busy
                    ? null
                    : () {
                        _fareCtl.text = o.fee!.round().toString();
                        setState(() => _editFare = true);
                      },
                icon: const Icon(Icons.edit_outlined,
                    size: 18, color: AppColors.orange),
                label: Text('عدّل الأجرة وابعت للمندوب',
                    style: t(13,
                        weight: FontWeight.w800, color: AppColors.orange)),
              ),
            ),
          ],
        ]),
      );
    }
    if (o.fareStatus == 'approved' && o.fee != null) {
      return AppCard(
          child: Row(children: [
        Expanded(
            child: Text(
                _sentCounter ? 'المندوب قبل أجرتك' : 'أجرة التوصيل (اتفقنا عليها)',
                style: t(13, weight: FontWeight.w700))),
        priceText(o.fee!, color: AppColors.green),
      ]));
    }
    return AppCard(
        child: Row(children: [
      Expanded(child: Text('أجرة التوصيل', style: t(13, weight: FontWeight.w700))),
      Text(CartModel.feePendingLabel, style: t(12, weight: FontWeight.w700, color: AppColors.orange)),
    ]));
  }

  /// تقييم المندوب بعد التسليم: يظهر مرة واحدة، ويختفي بعد التقييم (rated).
  Widget _rateCard(api.CartOrder o) => AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('قيّم المندوب', style: t(13, weight: FontWeight.w800)),
          Row(children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                key: Key('cart_rate_$i'),
                icon: Icon(i <= _stars ? Icons.star : Icons.star_border,
                    color: AppColors.orange),
                onPressed: _busy ? null : () => setState(() => _stars = i),
              ),
          ]),
          TextField(
            key: const Key('cart_rate_comment'),
            controller: _rateComment,
            maxLength: 300,
            decoration:
                InputDecoration(hintText: tr('اكتب تعليقك عن المندوب (اختياري)')),
          ),
          const SizedBox(height: 8),
          OrangeButton(
              key: const Key('cart_rate_submit'),
              label: 'قيّم المندوب',
              onTap: _busy
                  ? null
                  : () => _act(
                      () => live.client.rateCartOrder(o.id, _stars,
                          comment: _rateComment.text.trim()),
                      'شكرًا على تقييمك')),
        ]),
      );

  /// Timeline position derived from the server order status only —
  /// no invented state: (done steps, active step, badge label).
  (int, int, String) _timeline(api.CartOrder o) => switch (o.status) {
        'searching' => (1, 1, 'بندوّر على مندوب'),
        'assigned' => (1, 1, 'مندوب قبل الطلب'),
        'collecting' => (2, 2, 'المندوب بيستلم من المحلات'),
        'heading_customer' => (2, 2, 'المندوب في الطريق إليك'),
        'arrived' => (3, 3, 'المندوب وصل عندك'),
        'completed' => (4, -1, 'تم التوصيل'),
        'cancelled' || 'canceled' => (0, -1, 'اتلغى'),
        _ => (1, 1, orderStatusLabel(o.status)),
      };

  Widget _timelineCard(api.CartOrder o) {
    final (done, active, badge) = _timeline(o);
    final cancelled = o.status == 'cancelled' || o.status == 'canceled';
    final steps = [
      ('تم تأكيد الطلب', 'طلبك اتسجّل عندنا'),
      ('قيد التحضير', 'المحلات بتجهّز طلبك'),
      ('الدليفري في الطريق',
          o.courierName != null ? trArgs('الكابتن {0} في الطريق ليك', [o.courierName]) : 'المندوب في الطريق ليك'),
      ('تم التوصيل', 'سلّم الكود للدليفري عند الاستلام'),
    ];
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('حالة الطلب', style: titleMd),
              const Spacer(),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: cancelled
                      ? AppColors.red.withValues(alpha: 0.12)
                      : o.status == 'completed'
                          ? AppColors.greenSoft
                          : AppColors.cream,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(badge,
                    style: t(12,
                        weight: FontWeight.w800,
                        color: cancelled
                            ? AppColors.red
                            : o.status == 'completed'
                                ? AppColors.green
                                : AppColors.orange)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: done / 4,
            backgroundColor: AppColors.line,
            valueColor: AlwaysStoppedAnimation<Color>(
                cancelled ? AppColors.red : AppColors.orange),
            borderRadius: BorderRadius.circular(4),
            minHeight: 8,
          ),
          const SizedBox(height: 16),
          ...steps.asMap().entries.map((e) {
            final i = e.key;
            final s = e.value;
            final isDone = i < done;
            final isActive = i == active;
            final last = i == steps.length - 1;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: isDone
                            ? AppColors.green
                            : isActive
                                ? AppColors.orange
                                : AppColors.line,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        isDone
                            ? Icons.check_outlined
                            : isActive
                                ? Icons.restaurant_outlined
                                : Icons.circle_outlined,
                        color: isDone || isActive
                            ? Colors.white
                            : AppColors.muted,
                        size: 15,
                      ),
                    ),
                    if (!last)
                      Container(
                        width: 2,
                        height: 28,
                        color: isDone ? AppColors.green : AppColors.line,
                      ),
                  ],
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.$1,
                            style: t(14,
                                weight: FontWeight.w800,
                                color: isDone || isActive
                                    ? AppColors.ink
                                    : AppColors.muted)),
                        Text(s.$2, style: caption),
                        const SizedBox(height: 14),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final o = _o;
    final done = o != null && (o.status == 'completed' || o.status == 'cancelled' || o.status == 'canceled');
    return PageScaffold(
      child: Column(children: [
        PageHeader(
            title: o == null && widget.seedTitle != null
                ? widget.seedTitle!
                : trArgs('طلب #{0}', [widget.orderId]),
            subtitle: o == null ? (widget.seedBody ?? '...') : orderStatusLabel(o.status)),
        Expanded(
          child: o == null
              ? (_err != null
                  // مفيش بيانات ومفيش اتصال: رسالة واضحة + زرار تحديث،
                  // والمحاولة التلقائية كل 5 ثواني شغالة في الخلفية.
                  ? ListView(children: [
                      TrackingEmptyState(
                          message: _err!,
                          hint: _terminalError
                              ? 'الطلب مش موجود على حسابك — اتأكد إنك داخل بالحساب الصح، أو دوس تحديث.'
                              : 'بنجرب نجيب بيانات الطلب تاني كل 5 ثواني — أو دوس تحديث دلوقتي',
                          onRefresh: _refresh),
                    ])
                  : ListView(children: [
                      TrackingEmptyState(
                          loading: true,
                          message: 'بيتم تحميل تفاصيل الطلب...',
                          hint: 'الصفحة بتحدّث نفسها كل 5 ثواني.',
                          onRefresh: _refresh),
                    ]))
              : ListView(padding: const EdgeInsets.all(16), children: [
                  if (_err != null) Text(_err!, style: t(12, color: AppColors.red)),
                  // كود الاستلام: نفس الكارت المشترك (PickupCodeCard).
                  if (!done && o.deliveryCode != null)
                    PickupCodeCard(code: o.deliveryCode!),
                  const SizedBox(height: 12),
                  _timelineCard(o),
                  const SizedBox(height: 12),
                  if (o.status == 'completed' && !o.rated) ...[
                    _rateCard(o),
                    const SizedBox(height: 12),
                  ],
                  if (o.dropoffText != null && o.dropoffText!.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: AppCard(
                        child: Row(
                          children: [
                            const Icon(Icons.location_on_outlined,
                                color: AppColors.orange),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('التوصيل إلى', style: caption),
                                  Text(o.dropoffText!, style: bodyBold),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (o.courierName != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                          key: const Key('cart_courier_card'),
                          child: Column(children: [
                        Row(children: [
                          const IconTile(
                              icon: Icons.delivery_dining_outlined,
                              from: AppColors.orange,
                              to: AppColors.orangeDark,
                              size: 48),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(o.courierName!,
                                      key: const Key('cart_courier_name'),
                                      style: t(14, weight: FontWeight.w800)),
                                  if (o.courierPhone != null)
                                    Text(o.courierPhone!,
                                        key: const Key('cart_courier_phone'),
                                        style: t(12, color: AppColors.muted)),
                                ]),
                          ),
                          Text('المندوب',
                              style: t(12,
                                  weight: FontWeight.w700,
                                  color: AppColors.muted)),
                        ]),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: FilledButton.icon(
                                  key: const Key('cart_courier_whatsapp'),
                                  // واتساب حقيقي برقم المندوب (نفس اللي الويب بيعمله).
                                  onPressed: o.courierPhone == null ? null : () => _openCourier(Uri.parse('https://wa.me/${_waNumber(o.courierPhone!)}')),
                                  icon: const Icon(Icons.chat_outlined, size: 18),
                                  label: Text('واتساب',
                                      style: t(14,
                                          weight: FontWeight.w800,
                                          color: Colors.white)),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.green,
                                    foregroundColor: AppColors.card,
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: SizedBox(
                                height: 46,
                                child: FilledButton.tonalIcon(
                                  key: const Key('cart_courier_call'),
                                  onPressed: o.courierPhone == null ? null : () => _openCourier(Uri.parse('tel:${o.courierPhone}')),
                                  icon: const Icon(Icons.call_outlined, size: 18),
                                  label: Text('اتصال',
                                      style: t(14,
                                          weight: FontWeight.w800,
                                          color: AppColors.heading)),
                                  style: FilledButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ])),
                    ),
                  if (o.status == 'searching')
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: AppCard(
                        child: Row(children: [
                          FadeTransition(
                            opacity: Tween<double>(begin: .25, end: 1).animate(_pulse),
                            child: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                  color: AppColors.orange.withValues(alpha: .15),
                                  shape: BoxShape.circle),
                              child: const Icon(Icons.delivery_dining, color: AppColors.orange),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text('بندوّر على مندوب', style: t(15, weight: FontWeight.w800, color: AppColors.heading)),
                              Text('طلبك وصل للمناديب اللي حواليك — أول مندوب يقبل هيظهر هنا باسمه ورقمه.',
                                  style: caption),
                            ]),
                          ),
                        ]),
                      ),
                    ),
                  _fareCard(o),
                  const SizedBox(height: 10),
                  Text('المحطات', style: t(14, weight: FontWeight.w800, color: AppColors.heading)),
                  const SizedBox(height: 6),
                  ...o.stops.map((s) {
                    final st = _stopStatus(s.stopStatus);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: AppCard(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(s.label, style: t(14, weight: FontWeight.w800))),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: st.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(st.label,
                                style: t(12,
                                    weight: FontWeight.w800, color: st.color)),
                          ),
                        ]),
                        if (!done && s.stopStatus == 'new') ...[
                          const SizedBox(height: 4),
                          Text(
                              _stopSecondsLeft(o) > 0
                                  ? trArgs('يفاضل للمحل ~{0} دقيقة يرد وإلا بيتقفل تلقائي', [_stopSecondsLeft(o) ~/ 60 + 1])
                                  : 'انتهت مهلة رد المحل — بيتقفل تلقائي',
                              style: t(12, color: AppColors.muted)),
                        ],
                        if (st == OrderStatus.rejected) ...[
                          const SizedBox(height: 4),
                          Text(trArgs('{0} — الأجرة زي ما هي والأصناف دي اتشالت.', [s.rejectReason ?? 'المحل اعتذر']),
                              style: t(12, color: AppColors.red, height: 1.4)),
                        ],
                      ])),
                    );
                  }),
                  const SizedBox(height: 8),
                  // Order summary — COD is the captain's fee only;
                  // products are paid to the shops directly.
                  AppCard(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('منتجات', style: t(14, color: AppColors.ink)),
                                  Text('تُدفع للمحل مباشرة',
                                      style: t(11,
                                          weight: FontWeight.w700,
                                          color: AppColors.green)),
                                ],
                              ),
                            ),
                            priceText(o.itemsTotal, size: 14),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(
                            children: [
                              Expanded(
                                  child: Text('أجرة التوصيل',
                                      style: t(14, color: AppColors.ink))),
                              if (o.fareStatus == 'approved' && o.fee != null)
                                priceText(o.fee!, size: 14)
                              else
                                Text(CartModel.feePendingLabel,
                                    style: t(13,
                                        weight: FontWeight.w700,
                                        color: AppColors.muted)),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                              'المنتجات تُدفع للمحل مباشرة، والكاش عند الاستلام لأجرة التوصيل فقط',
                              style: t(11, color: AppColors.muted)),
                        ),
                        const Divider(height: 20),
                        Row(
                          children: [
                            Text('الكاش عند الاستلام',
                                style: t(14, weight: FontWeight.w800)),
                            const Spacer(),
                            if (o.fareStatus == 'approved' && o.fee != null)
                              priceText(o.fee!,
                                  size: 16, color: AppColors.orange)
                            else
                              Text(CartModel.feePendingLabel,
                                  style: t(13,
                                      weight: FontWeight.w800,
                                      color: AppColors.muted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (!done && (o.status == 'searching' || o.status == 'assigned'))
                    OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () => _act(() => live.client.cancelOrder(o.id), 'اتلغى الطلب'),
                        child: Text('إلغاء الطلب', style: t(14, weight: FontWeight.w800, color: AppColors.red))),
                ]),
        ),
      ]),
    );
  }
}
