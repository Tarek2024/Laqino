import 'dart:async';

import '../polling.dart';
import '../ui.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'my_delivery_orders.dart';
import '../net_image.dart';
import '../out_of_region.dart';
import 'product_details_page.dart';
import 'cart_page.dart';
import '../cart.dart';
import 'package:laqino_api/laqino_api.dart' as api;

String _errText(Object e) => apiErrorText(e, fallback: 'تعذّر الاتصال بالسيرفر');

/// صفحة صيدلية حقيقية (main: GET /api/medical/pharmacies/<id>) — عروضها المنشورة،
/// والطلب منها (POST /medical/pharmacies/<id>/order) مع عنوان التسليم.
class LivePharmacyPage extends StatefulWidget {
  final int pharmacyId;
  final String name;
  const LivePharmacyPage({super.key, required this.pharmacyId, required this.name});
  @override
  State<LivePharmacyPage> createState() => _LivePharmacyPageState();
}

class _LivePharmacyPageState extends State<LivePharmacyPage> {
  final _search = TextEditingController();
  String? _cat; // تصنيف المنتجات داخل الصيدلية (الكل = null)
  Map? _ph;
  List _items = [];
  bool _loading = true;
  String? _error;
  /// الكميات بقت في سلة التطبيق نفسها (CartModel.shared) — سطور نوعها
  /// 'pharmacy'، عشان منتج الصيدلية يظهر في نفس شاشة السلة مع المحلات.
  Map<int, int> get _qty => {
        for (final l in CartModel.shared.pharmacyLinesFor(widget.pharmacyId))
          l.offerId: l.qty
      };
  int _qtyOf(int offerId) => _qty[offerId] ?? 0;

  String get _providerName =>
      entityName(_ph).isEmpty ? widget.name : entityName(_ph);

  /// صورة المنتج (نفس مسار الصور العام) — بتتخزن على السطر عشان السلة تعرضها.
  String? _photoOf(Map x) {
    final imgs = (x['images'] as List?) ?? const [];
    if (imgs.isEmpty) return null;
    final fid = (imgs.first as num?)?.toInt();
    if (fid == null) return null;
    final id = (x['id'] as num?)?.toInt() ?? 0;
    return live.client.productImageUrl(id, fid);
  }

  void _setQty(Map x, int q) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    if (id == 0) return;
    CartModel.shared.setPharmacyQty(
      providerId: widget.pharmacyId,
      providerName: _providerName,
      offerId: id,
      name: entityTitle(x),
      price: ((x['price'] as num?) ?? 0).round(),
      photo: _photoOf(x),
      qty: q,
    );
  }

  void _onCart() {
    if (mounted) setState(() {});
  }

  /// زرار السلة في الهيدر: بيفتح **نفس** شاشة سلة التطبيق.
  Widget get _cartButton => Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Material(
          color: AppColors.card.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: const Key('pharmacy_cart_btn'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => CartPage(cart: CartModel.shared))),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const Icon(Icons.shopping_cart_outlined,
                      size: 22, color: Colors.white),
                  if (_qty.isNotEmpty)
                    PositionedDirectional(
                      top: -6,
                      end: -6,
                      child: Container(
                        key: const Key('pharmacy_cart_badge'),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                            color: AppColors.orange,
                            borderRadius: BorderRadius.circular(99)),
                        child: Text('${_qty.values.fold(0, (a, b) => a + b)}',
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800)),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
  bool _busy = false;
  /// مفتاح ثابت لمحاولة الطلب: بيتغيّر بعد نجاح الطلب بس، عشان إعادة الضغط
  /// بعد timeout ما تعملش طلب وأجرة تانية.
  String _requestKey = 'ph-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    CartModel.shared.addListener(_onCart);
    _load();
  }

  @override
  void dispose() {
    CartModel.shared.removeListener(_onCart);
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final p = await live.client.pharmacyPage(widget.pharmacyId);
      if (!mounted) return;
      setState(() {
        _ph = p;
        _items = (p['items'] as List?) ?? const [];
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() { _loading = false; _error = _errText(e); });
    }
  }

  int get _total => CartModel.shared.pharmacySubtotalById(widget.pharmacyId);

  /// غلاف كارت المنتج: أول صورة من `images` بتملا الكارت، وأيقونة بديلة لما مفيش.
  Widget _cover(Map x) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final imgs = (x['images'] as List?) ?? const [];
    final fileId = imgs.isEmpty ? null : (imgs.first as num?)?.toInt();
    final fallback = Container(
      key: Key('ph_item_thumb_empty_$id'),
      color: AppColors.greenSoft,
      alignment: Alignment.center,
      child: Icon(Icons.medication_outlined, color: AppColors.green, size: 44),
    );
    if (id <= 0 || fileId == null) return fallback;
    return Image(
      image: netImage(live.client.productImageUrl(id, fileId), cacheWidth: 640),
      key: Key('ph_item_thumb_$id'),
      width: double.infinity,
      height: double.infinity,
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => Container(
        key: Key('ph_item_thumb_fallback_$id'),
        color: AppColors.greenSoft,
        alignment: Alignment.center,
        child: Icon(Icons.medication_outlined, color: AppColors.green, size: 44),
      ),
    );
  }

  /// كارت منتج في الشبكة: صورة كبيرة فوق، وبعدها الاسم والماركة والسعر،
  /// وعدّاد الكمية على نفس سطر السعر. الضغط على الكارت يفتح صفحة المنتج.
  Widget _productCard(Map x, double w) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final qty = _qty[id] ?? 0;
    final brand = '${x['brand'] ?? ''}'.trim();
    return SizedBox(
      width: w,
      height: 268,
      child: AppCard(
        key: Key('ph_card_$id'),
        padding: EdgeInsets.zero,
        onTap: () => _openDetails(x),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: _cover(x),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entityTitle(x),
                      style: titleSm,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  if (brand.isNotEmpty)
                    Text(brand,
                        style: caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: priceText(((x['price'] as num?) ?? 0).round(),
                            size: 15, color: AppColors.orange),
                      ),
                      _qtyStepper(x, qty),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// عدّاد الكمية جوه الكارت: «+» لو الكمية صفر، و«- عدد +» لو اتضاف.
  Widget _qtyStepper(Map x, int qty) {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    if (qty <= 0) {
      return Material(
        color: AppColors.orange,
        shape: const CircleBorder(),
        child: InkWell(
          key: Key('ph_qty_add_$id'),
          customBorder: const CircleBorder(),
          onTap: () => setState(() => _setQty(x, 1)),
          child: const SizedBox(
            width: 30,
            height: 30,
            child: Icon(Icons.add_outlined, size: 18, color: Colors.white),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _stepBtn(Key('ph_qty_rm_$id'), Icons.remove, () {
          setState(() => _setQty(x, qty - 1));
        }),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text('$qty',
              key: Key('ph_qty_$id'), style: t(13, weight: FontWeight.w800)),
        ),
        _stepBtn(Key('ph_qty_add_$id'), Icons.add,
            () => setState(() => _setQty(x, qty + 1))),
      ],
    );
  }

  Widget _stepBtn(Key key, IconData icon, VoidCallback onTap) => Material(
        color: AppColors.card,
        shape: CircleBorder(side: BorderSide(color: AppColors.line)),
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 28,
            height: 28,
            child: Icon(icon, size: 16, color: AppColors.orange),
          ),
        ),
      );

  /// فتح صفحة تفاصيل المنتج، والكمية اللي ترجع منها بتتحط في الطلب.
  Future<void> _openDetails(Map x) async {
    final id = (x['id'] as num?)?.toInt() ?? 0;
    final q = await Navigator.of(context).push<int>(MaterialPageRoute(
        builder: (_) => ProductDetailsPage(
              product: x,
              pharmacyId: widget.pharmacyId,
              pharmacyName: entityName(_ph).isEmpty ? widget.name : entityName(_ph),
              pharmacyAddress: '${_ph?['address'] ?? ''}',
              initialQty: _qtyOf(id),
            )));
    if (q == null || !mounted) return;
    setState(() => _setQty(x, q));
  }

  Future<void> _order() async {
    final lines = [
      for (final e in _qty.entries)
        if (e.value > 0) {'offer_id': e.key, 'qty': e.value}
    ];
    if (lines.isEmpty) return;
    final addr = TextEditingController();
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => AppDirectionality(child: Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('عنوان التسليم', style: titleSm),
              const SizedBox(height: 8),
              TextField(
                key: const Key('pharmacy_dropoff'),
                controller: addr,
                style: t(14, weight: FontWeight.w700),
                decoration: InputDecoration(hintText: tr('الشارع، رقم العمارة، علامة مميزة')),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                style: t(14, weight: FontWeight.w700),
                decoration: InputDecoration(hintText: tr('ملاحظة للصيدلية (اختياري)')),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('pharmacy_order_send'),
                  style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(trArgs('اطلب · {0} ج', [_total]), style: t(14, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await live.client.orderFromPharmacy(widget.pharmacyId,
          items: lines,
          dropoffText: addr.text.trim(),
          note: note.text.trim(),
          requestKey: _requestKey,
          regionId: live.listRegionId);
      if (!mounted) return;
      setState(() => CartModel.shared.clearPharmacy(widget.pharmacyId));
      // مفتاح ثابت للمحاولة: الضغط التاني بعد timeout ميعملش طلب وأجرة تانية.
      _requestKey = 'ph-${DateTime.now().microsecondsSinceEpoch}';
      showAppSnack(context, trArgs('الطلب اتسجل (رقم {0}) — الصيدلية هترد', [r['id']]));
    } catch (e) {
      // OUT_OF_REGION: الصيدلية في منطقة تانية — نفس حوار التحويل، وبعدها
      // العميل يدوس اطلب تاني (الطلب بيتعاد بنفس المفتاح فمفيش تكرار).
      var handled = false;
      if (e is api.ApiError && e.status == 403 && e.data != null) {
        handled = await showOutOfRegionDialog(context, e);
        if (handled && mounted) {
          showAppSnack(context, tr('منطقتك اتغيرت — دوس اطلب تاني'),
              icon: Icons.location_on_outlined);
        }
      }
      if (!handled && mounted) showAppSnack(context, _errText(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  /// لوجو الصيدلية في هيدر الصفحة (task/pharmacy-image)؛ بيفضل null لو مفيش صورة.
  Widget? get _logoAction {
    final p = _ph;
    if (p == null) return null;
    final fid = (p['logo_file_id'] as num?)?.toInt();
    if (fid == null) return null;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image(
        image: netImage(live.client.pharmacyImageUrl(widget.pharmacyId, fid),
            cacheWidth: 176),
        key: const Key('pharmacy_page_logo'),
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = _search.text.trim();
    final cats = <String>[
      for (final x in _items.whereType<Map>())
        if ('${x['category'] ?? ''}'.isNotEmpty) '${x['category']}'
    ].toSet().toList();
    final items = _items
        .whereType<Map>()
        .where((x) => (q.isEmpty || entityTitle(x).contains(q)) && (_cat == null || '${x['category']}' == _cat))
        .toList();
    return PageScaffold(
      child: Column(children: [
        PageHeader(
          title: entityName(_ph).isEmpty ? widget.name : entityName(_ph),
          subtitle:
              '${_ph?['region_name'] ?? ''} • ${_ph?['address'] ?? ''}',
          action: Row(mainAxisSize: MainAxisSize.min, children: [
            _cartButton,
            if (_logoAction != null) _logoAction!,
          ]),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.orange))
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(20), child: Text(_error!, style: caption)))
                  : ListView(padding: const EdgeInsets.all(16), children: [
                      TextField(
                        controller: _search,
                        style: t(14, weight: FontWeight.w700),
                        decoration: InputDecoration(hintText: tr('دوّر على منتج في الصيدلية')),
                        onChanged: (_) => setState(() {}),
                      ),
                      if (cats.length > 1)
                        SizedBox(
                          height: 48,
                          child: ListView(scrollDirection: Axis.horizontal, children: [
                            Padding(
                                padding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                child: ChoiceChip(
                                    key: Key('ph_cat_all'),
                                    label: const Text('الكل'),
                                    selected: _cat == null,
                                    onSelected: (_) => setState(() => _cat = null))),
                            for (final c in cats)
                              Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                  child: ChoiceChip(
                                      key: Key('ph_cat_$c'),
                                      label: Text(c),
                                      selected: _cat == c,
                                      onSelected: (_) => setState(() => _cat = c))),
                          ]),
                        ),
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        AppCard(child: Text('مفيش منتجات منشورة للصيدلية دي دلوقتي', style: caption))
                      else
                        // شبكة مربعات كبيرة: اتنين جنب بعض بنفس أسلوب كروت السوق،
                        // والمنتج بيبان واضح في الصورة، والكمية على الكارت.
                        LayoutBuilder(builder: (ctx, cs) {
                          final w = (cs.maxWidth - 10) / 2;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              for (final x in items.whereType<Map>())
                                _productCard(x, w),
                            ],
                          );
                        }),
                    ]),
        ),
        if (_qty.isNotEmpty)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('pharmacy_order_btn'),
                  onPressed: _busy ? null : _order,
                  style: FilledButton.styleFrom(backgroundColor: AppColors.orange, padding: const EdgeInsets.symmetric(vertical: 14)),
                  child: Text(_busy ? 'بنبعت...' : trArgs('اطلب من الصيدلية · {0} ج', [_total]),
                      style: t(14, weight: FontWeight.w800, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// «طلباتي من الصيدليات» (main: GET /api/my/product-orders + إلغاء قبل القبول).
class MyProductOrdersPage extends StatefulWidget {
  const MyProductOrdersPage({super.key, this.focusOrderId});
  /// الطلب اللي الشاشة اتفتحت عليه من إشعار: بننزل عليه ونبرزه.
  final int? focusOrderId;
  @override
  State<MyProductOrdersPage> createState() => _MyProductOrdersPageState();
}

class _MyProductOrdersPageState extends State<MyProductOrdersPage> {
  List _items = [];
  final GlobalKey _focusKey = GlobalKey();
  bool _focusLit = false;
  bool _focusChased = false;
  bool _loading = true;
  String? _error;

  AdaptivePoller? _poll;
  bool _lastOk = true;
  // مرحلة كل طلب زي ما شفناها آخر مرة: لما تتغير من السيرفر بنبرز الكارت.
  final Map<int, String> _seenStage = {};
  int? _litId;
  Timer? _litTimer;

  @override
  void initState() {
    super.initState();
    _load();
    // حالة الطلب بتتغير من السيرفر (الصيدلية قبلت/جهّزت/سلّمت): قراءة متكيّفة
    // كل ثانيتين، بتقف لما مفيش طلب لايف، وبتتباطأ بعد الأخطاء.
    _poll = AdaptivePoller(
      tick: () async {
        await _load();
        return _lastOk;
      },
      hasLive: _hasLiveOrder,
    )..start();
    // بوش السيرفر (الصيدلية قبلت/جهّزت): نوقّظ المؤقت حتى لو القايمة القديمة
    // فاضية أو خلصت.
    ordersTick.addListener(_onPush);
  }

  void _onPush() {
    if (!mounted) return;
    _poll?.kick();
    _load();
  }

  @override
  void dispose() {
    ordersTick.removeListener(_onPush);
    _poll?.dispose();
    _litTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await live.client.myProductOrders();
      if (!mounted) return;
      final changed = <int>[];
      for (final o in r.whereType<Map>()) {
        final id = (o['id'] as num?)?.toInt();
        final st = '${o['status']}';
        if (id == null) continue;
        final before = _seenStage[id];
        if (before != null && before != st) changed.add(id);
        _seenStage[id] = st;
      }
      setState(() {
        _items = r;
        _loading = false;
        _error = null;
        if (changed.isNotEmpty) _litId = changed.last;
      });
      _lastOk = true;
      // البيانات دي طازة: القرار منها (البوش بيكسب المؤقت من _onPush).
      if (_hasLiveOrder()) _poll?.kick();
      if (changed.isNotEmpty) {
        _litTimer?.cancel();
        _litTimer = Timer(const Duration(milliseconds: 2500), () {
          if (mounted) setState(() => _litId = null);
        });
      }
      _ensureFocus();
    } catch (e) {
      _lastOk = false;
      if (!mounted) return;
      setState(() { _loading = false; _error = _errText(e); });
    }
  }

  static const _labels = {
    'new': 'بانتظار رد الصيدلية',
    'accepted': 'الصيدلية قبلت',
    'ready': 'جاهز للتوصيل',
    'rejected': 'مرفوض',
    'cancelled': 'ملغي',
    'delivering': 'في التوصيل',
    'completed': 'اتسلّم',
  };

  static const _liveStages = {'new', 'accepted', 'ready', 'delivering'};

  /// فيه طلب منتجات لسه في مرحلة شغالة؟ لو لأ المؤقت بيقف.
  bool _hasLiveOrder() =>
      _items.whereType<Map>().any((o) => _liveStages.contains('${o['status']}'));

  /// لو الطلب المستهدف مش في أول رد: نعيد القراءة 4 مرات بفاصل ثانية.
  Future<void> _ensureFocus() async {
    final id = widget.focusOrderId;
    if (id == null || id <= 0 || _focusChased) return;
    _focusChased = true;
    for (var i = 0; i < 4; i++) {
      final known = _items.whereType<Map>().any((o) => (o['id'] as num?)?.toInt() == id);
      if (known) {
        await _revealFocus(id);
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted) return;
      try {
        final r = await live.client.myProductOrders();
        if (!mounted) return;
        setState(() => _items = r);
      } catch (_) {
        return;
      }
    }
  }

  /// نزول على كارت الطلب وإبرازه مؤقتًا (نفس نمط «طلباتي» والكورييه).
  Future<void> _revealFocus(int id) async {
    if (!mounted) return;
    setState(() => _focusLit = true);
    BuildContext? ctx = _focusKey.currentContext;
    for (var i = 0; i < 6 && ctx == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (!mounted) return;
      ctx = _focusKey.currentContext;
    }
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(ctx,
          duration: const Duration(milliseconds: 300), alignment: 0.2);
    }
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    if (mounted) setState(() => _focusLit = false);
  }

  Widget _focusWrapId(int id, Widget child) {
    final isFocus = widget.focusOrderId == id;
    final isStageLit = _litId == id;
    if (!isFocus && !isStageLit) return child;
    return KeyedSubtree(
      key: isFocus ? _focusKey : null,
      child: Container(
        key: isStageLit
            ? const Key('product_order_stage_lit')
            : const Key('product_order_focus_card'),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: (isStageLit || (isFocus && _focusLit))
                  ? AppColors.orange
                  : Colors.transparent,
              width: 2),
        ),
        child: child,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageScaffold(
      child: Column(children: [
        const PageHeader(title: 'طلباتي من الصيدليات', subtitle: 'طلبات المنتجات اللي بعتها للصيدليات'),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator(color: AppColors.orange))
              : _error != null
                  ? Center(child: Text(_error!, style: caption))
                  : _items.isEmpty
                      ? Center(child: Text('مفيش طلبات من صيدليات لسه', style: caption))
                      // cacheExtent واسع: عشان الكارت المستهدف (من إشعار) يتبني
                      // حتى لو تحت في القايمة، فيقدر ensureVisible يوصله.
                      : ListView(
                          padding: const EdgeInsets.all(16),
                          cacheExtent: 4000,
                          children: [
                          // الصيدلية لما تقبل الطلب بيتحول لطلب توصيل (main) فبيخرج من
                          // القائمة دي ويظهر في «طلباتي» — اللينك ده يمنع الطلب يضيع
                          // من قدام العميل بعد القبول.
                          AppCard(
                            key: const Key('product_orders_track_hint'),
                            child: Row(children: [
                              const Icon(Icons.local_shipping_outlined, size: 20, color: AppColors.orange),
                              const SizedBox(width: 8),
                              Expanded(child: Text('الطلب المقبول بيتحول لطلب توصيل — تابعه من «طلباتي».', style: caption)),
                              TextButton(
                                key: const Key('product_orders_track_btn'),
                                onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage())),
                                child: Text('طلباتي', style: t(12, weight: FontWeight.w800, color: AppColors.orange)),
                              ),
                            ]),
                          ),
                          const SizedBox(height: 8),
                          for (final o in _items.whereType<Map>()) ...[
                            _focusWrapId((o['id'] as num?)?.toInt() ?? 0, AppCard(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Row(children: [
                                  Expanded(child: Text(trArgs('طلب #{0}', [o['id']]), style: bodyBold)),
                                  Text(_labels['${o['status']}'] ?? '${o['status']}', style: caption),
                                ]),
                                const SizedBox(height: 4),
                                Text(trArgs('{0} • {1} ج', [o['pharmacy'] ?? '', ((o['items_total'] as num?) ?? 0).round()]), style: caption),
                                if ('${o['status']}' == 'new')
                                  Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: TextButton(
                                      onPressed: () async {
                                        try {
                                          await live.client.cancelProductOrder((o['id'] as num).toInt());
                                        } catch (e) {
                                          if (context.mounted) showAppSnack(context, _errText(e));
                                        }
                                        _load();
                                      },
                                      child: Text('إلغاء الطلب', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                                    ),
                                  ),
                              ]),
                            )),
                            const SizedBox(height: 8),
                          ],
                        ]),
        ),
      ]),
    );
  }
}
