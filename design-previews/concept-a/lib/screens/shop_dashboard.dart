import 'dart:async';
import 'dart:convert';

import '../ui.dart';
import 'shop_item_options_editor.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import '../data.dart';
import '../live.dart';
import '../page.dart';
import '../theme.dart';
import 'cart_panels.dart';
import 'delivery_dashboard_live.dart';
import 'courier_request_widgets.dart';

/// لوحة المحل — شاشة صاحب المحل.
/// a13 (ديمو) + phase 2 wiring: لو الحساب مسجل دخول ومالك محل معتمد، اللوحة
/// بتشتغل على الـ endpoints الحقيقية (فتح/قفل، أقسام ومنتجات المنيو برفع
/// صور عبر POST /api/files، ترتيب المنيو، لوجو/غلاف، قبول وتجهيز الطلبات).
/// غير كده بتعرض بيانات تجريبية بشارة «تجريبي» زي باقي الشاشات.
/// التوصيل لكل محل بيفتحه الأدمن (قرار المالك) — السويتش هنا للعرض فقط في
/// الوضع الحقيقي. مفيش نجوم خالص. مفيش كيلومترات.
class ShopDashboardScreen extends StatefulWidget {
  /// '': عادي | 'error': حالة الخطأ | 'empty': قوائم فاضية (ديمو فقط).
  final String demoState;
  const ShopDashboardScreen({super.key, this.demoState = ''});

  @override
  State<ShopDashboardScreen> createState() => _ShopDashboardScreenState();
}

typedef _ShopProduct = ({String id, String name, int price, String? image});
typedef _ShopCategory = ({String name, int? liveId, List<_ShopProduct> products});
typedef _ShopOrder = ({
  String id,
  String customer,
  String items,
  int total,
  OrderStatus status,
});

class _ShopDashboardScreenState extends State<ShopDashboardScreen> with WidgetsBindingObserver {
  bool _loading = true;
  bool _loadError = false;
  bool _firstLoad = true;
  int _tab = 0; // 0 = المحل، 1 = المنيو، 2 = الطلبات
  int _shopIndex = 0;

  // حالة كل محل: الفتح/القفل + التوصيل.
  List<bool> _openStates = [true, false];
  List<bool> _deliveryStates = [false, false];

  List<List<_ShopCategory>> _menus = [];
  List<List<_ShopOrder>> _ordersByShop = [];
  // «اطلب مندوب»: طلبات الاستلام من المحل (main: shop_pickup) — قائمة لكل محل + هل الزر مفتوح
  List<List<Map>> _pickupsByShop = [];
  List<bool> _pickupEnabledByShop = [];
  int _nextProductId = 100;
  // بيانات الأصناف الخام من السيرفر (وصف/توفر/صور/سعر عشري) وحدود النوع — live فقط
  final Map<String, Map> _rawItems = {};
  final Map<int, Map> _itemLimits = {};
  String? _confirmDeleteId;

  // ---- phase-2 live state
  bool _liveMode = false;
  String? _liveNote;
  bool _busy = false;
  List<Restaurant> _liveShops = [];
  List<int> _liveShopIds = [];
  List<Set<String>> _featuredByShop = [];

  // محلات صاحب المحل (ديمو): بيتزا كينج + كبابجي الحاتي.
  static final _demoShops = <Restaurant>[pizzaKing, restaurants[1]];

  List<Restaurant> get _shops => _liveMode ? _liveShops : _demoShops;
  Restaurant get _shop => _shops[_shopIndex];
  List<_ShopCategory> get _menu => _menus[_shopIndex];
  List<_ShopOrder> get _orders => _ordersByShop[_shopIndex];
  bool get _isOpen => _openStates[_shopIndex];
  bool get _deliveryOpen => _deliveryStates[_shopIndex];

  static const _demoMenus = <List<_ShopCategory>>[
    [
      (
        name: 'بيتزا',
        liveId: null,
        products: [
          (
            id: 'pk1',
            name: 'مارجريتا',
            price: 105,
            image: 'assets/img/pizza.jpg'
          ),
          (
            id: 'pk2',
            name: 'سوبر سوبريم',
            price: 140,
            image: 'assets/img/pizza2.jpg'
          ),
          (
            id: 'pk3',
            name: 'تشيكن باربكيو',
            price: 120,
            image: 'assets/img/bbq.jpg'
          ),
        ],
      ),
      (
        name: 'فطير وسندوتشات',
        liveId: null,
        products: [
          (
            id: 'pk4',
            name: 'فطير مشكل',
            price: 40,
            image: 'assets/img/pizza3.jpg'
          ),
          (
            id: 'pk5',
            name: 'زنجر',
            price: 115,
            image: 'assets/img/burger.jpg'
          ),
          (
            id: 'pk6',
            name: 'كريسبي',
            price: 115,
            image: 'assets/img/crispy.jpg'
          ),
        ],
      ),
    ],
    [
      (
        name: 'مشويات',
        liveId: null,
        products: [
          (
            id: 'kh1',
            name: 'كباب مشكل',
            price: 160,
            image: 'assets/img/bbq.jpg'
          ),
          (
            id: 'kh2',
            name: 'كفتة مشوية',
            price: 140,
            image: 'assets/img/bbq.jpg'
          ),
          (
            id: 'kh3',
            name: 'شيش طاووق',
            price: 130,
            image: 'assets/img/bbq.jpg'
          ),
        ],
      ),
      (
        name: 'أرز وسلطات',
        liveId: null,
        products: [
          (
            id: 'kh4',
            name: 'أرز بسمتي',
            price: 40,
            image: 'assets/img/bbq.jpg'
          ),
          (
            id: 'kh5',
            name: 'سلطة طحينة',
            price: 15,
            image: 'assets/img/bbq.jpg'
          ),
        ],
      ),
    ],
  ];

  static const _demoOrders = <List<_ShopOrder>>[
    [
      (
        id: '#4821',
        customer: 'أم أحمد',
        items: 'مارجريتا + فطير مشكل',
        total: 190,
        status: OrderStatus.accepted
      ),
      (
        id: '#4822',
        customer: 'محمد علي',
        items: 'تشيكن باربكيو ×2',
        total: 240,
        status: OrderStatus.newOrder
      ),
      (
        id: '#4823',
        customer: 'سارة',
        items: 'سوبر سوبريم',
        total: 140,
        status: OrderStatus.ready
      ),
    ],
    [
      (
        id: '#4830',
        customer: 'خالد',
        items: 'كباب مشكل',
        total: 160,
        status: OrderStatus.accepted
      ),
      (
        id: '#4831',
        customer: 'منى',
        items: 'كفتة مشوية + أرز بسمتي',
        total: 180,
        status: OrderStatus.newOrder
      ),
    ],
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  /// ملاحظة مراجعة (محمد): البولينج بتاع «اطلب مندوب» يقف والتطبيق في
  /// الخلفية ويرجع أول ما الشاشة ترجع للواجهة.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncPickupTimer();
    } else {
      _pickupTimer?.cancel();
      _pickupTimer = null;
    }
  }

  void _snack(String msg) {
    if (mounted) showAppSnack(context, msg);
  }

  /// التحميل: في وضع الديمو تحميل قصير ثم محتوى (أو خطأ/فاضي حسب
  /// demoState). في الوضع الحقيقي بيانات محلات المالك من السيرفر.
  void _load() {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    if (widget.demoState == '' && live.active) {
      _loadLive();
      return;
    }
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (widget.demoState == 'error' && _firstLoad) {
          _loadError = true;
        } else if (widget.demoState == 'empty' && _firstLoad) {
          _menus = [[], []];
          _ordersByShop = [[], []];
        } else {
          _restoreDemoLists(silent: true);
        }
        _firstLoad = false;
      });
    });
  }

  Future<void> _loadLive() async {
    try {
      final shops = await live.client.ownerShops();
      final approved = shops
          .whereType<Map>()
          .where((s) => s['status'] == 'approved')
          .toList();
      if (approved.isEmpty) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _liveMode = false;
          _liveNote =
              'الحساب ده مش مالك محل معتمد — اللوحة بتعرض بيانات تجريبية.';
          _restoreDemoLists(silent: true);
          _firstLoad = false;
        });
        return;
      }
      _liveShopIds = [
        for (final s in approved) (s['id'] as num).toInt()
      ];
      _liveShops = [
        for (final s in approved)
          Restaurant(
            '${s['name_ar'] ?? 'محل'}',
            '${s['type_name'] ?? ''}',
            '${s['region_name'] ?? ''}',
            '${s['address'] ?? ''}',
            (s['items_total'] as num?)?.toInt() ?? 0,
            Icons.storefront_outlined,
            AppColors.orange,
            AppColors.navy,
            open: s['is_open'] == true,
            id: (s['id'] as num).toInt(),
          )
      ];
      _openStates = [for (final s in approved) s['is_open'] == true];
      _deliveryStates = List.filled(approved.length, false);
      _pickupsByShop = List.generate(approved.length, (_) => <Map>[]);
      _pickupEnabledByShop = List.filled(approved.length, false);
      _menus = List.filled(approved.length, <_ShopCategory>[]);
      _ordersByShop = List.filled(approved.length, <_ShopOrder>[]);
      _featuredByShop = List.filled(approved.length, <String>{});
      if (_shopIndex >= approved.length) _shopIndex = 0;
      await _loadShopData(_shopIndex);
      if (!mounted) return;
      setState(() {
        _liveMode = true;
        _liveNote = null;
        _loading = false;
        _firstLoad = false;
      });
    } on api.ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = true;
        _liveNote = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = true;
        _liveNote = null;
      });
    }
  }

  /// تحميل بيانات محل واحد (أقسام + منتجات + طلبات + حالة التوصيل).
  Future<void> _loadShopData(int index) async {
    final sid = _liveShopIds[index];
    final client = live.client;
    final res = await Future.wait([
      client.ownerShopCategories(sid),
      client.ownerShopItemsFull(sid),
      client.ownerShopOrders(sid),
      client.ownerShopDeliveryRequests(sid),
    ]);
    final cats = res[0] as List;
    final itemsRes = res[1] as Map;
    final items = (itemsRes['items'] as List? ?? const []);
    _itemLimits[sid] = {
      'max_items': itemsRes['max_items'],
      'max_images': itemsRes['max_images'],
      'require_image': itemsRes['require_image'] == true,
    };
    _rawItems.removeWhere((k, _) => k.startsWith('$sid:'));
    for (final it in items.whereType<Map>()) {
      _rawItems['$sid:${it['id']}'] = it;
    }
    final ordersRes = res[2] as Map;
    final delivRes = res[3] as Map;

    final catList = <_ShopCategory>[
      for (final c in cats.whereType<Map>())
        (
          name: '${c['name_ar']}',
          liveId: (c['id'] as num).toInt(),
          products: <_ShopProduct>[]
        )
    ];
    final byCat = {for (final c in catList) c.liveId: c};
    final uncategorized =
        (name: 'من غير قسم', liveId: null, products: <_ShopProduct>[]);
    final featured = <String>{};
    for (final it in items.whereType<Map>()) {
      final imgs = (it['image_ids'] as List?) ?? const [];
      final p = (
        id: '${it['id']}',
        name: '${it['name_ar']}',
        price: ((it['price'] as num?) ?? 0).round(),
        image: imgs.isEmpty
            ? null
            : client.shopImageUrl(sid, (imgs.first as num).toInt()),
      );
      if (it['is_featured'] == true) featured.add(p.id);
      (byCat[it['category_id']] ?? uncategorized).products.add(p);
    }
    final menu = [
      ...catList,
      if (uncategorized.products.isNotEmpty) uncategorized,
    ];

    final orders = <_ShopOrder>[];
    for (final o
        in (ordersRes['items'] as List? ?? const []).whereType<Map>()) {
      final st = _mapOrderStatus(o);
      if (st == null) continue; // ملغي — خارج القائمة
      final lines = (o['items'] as List? ?? const [])
          .whereType<Map>()
          .map((x) => '${x['qty'] ?? 1}× ${x['name']}')
          .join(' + ');
      orders.add((
        id: '#${o['id']}',
        customer:
            o['courier_name'] != null ? trArgs('المندوب: {0}', [o['courier_name']]) : '',
        items: lines.isEmpty ? '—' : lines,
        total: ((o['items_total'] as num?) ?? 0).round(),
        status: st,
      ));
    }

    if (!mounted) return;
    setState(() {
      _menus[index] = menu;
      _ordersByShop[index] = orders;
      _featuredByShop[index] = featured;
      _deliveryStates[index] = delivRes['enabled'] == true;
      _pickupEnabledByShop[index] = delivRes['enabled'] == true;
      _pickupsByShop[index] =
          ((delivRes['items'] as List?) ?? const []).whereType<Map>().toList();
      _confirmDeleteId = null;
    });
  }

  /// ربط حالة الطلب من السيرفر بحالات اللوحة. null = ملغي (يُخفى).
  OrderStatus? _mapOrderStatus(Map o) {
    final st = '${o['status']}';
    if (st == 'cancelled') return null;
    if (st == 'completed' ||
        st == 'picked_up' ||
        st == 'heading_customer' ||
        st == 'arrived' ||
        st == 'awaiting_confirmation') {
      return OrderStatus.picked;
    }
    switch ('${o['shop_status'] ?? 'new'}') {
      case 'accepted':
        return OrderStatus.accepted;
      case 'ready':
        return OrderStatus.ready;
      default:
        return OrderStatus.newOrder;
    }
  }

  void _restoreDemoLists({bool silent = false}) {
    setState(() {
      _menus = _demoMenus
          .map((cats) => cats
              .map((c) => (
                    name: c.name,
                    liveId: c.liveId,
                    products: List.of(c.products)
                  ))
              .toList())
          .toList();
      _ordersByShop = _demoOrders.map((orders) => List.of(orders)).toList();
      _openStates = [true, false];
      _deliveryStates = [false, false];
      _confirmDeleteId = null;
    });
    if (!silent && !_liveMode) showAppSnack(context, 'تم تحديث البيانات — تجريبي');
  }

  void _refreshCurrent() {
    if (_liveMode) {
      _loadShopData(_shopIndex).catchError((_) {});
      _snack('تم تحديث البيانات');
    } else {
      _restoreDemoLists();
    }
  }

  void _switchShop(int index) {
    if (index == _shopIndex) return;
    setState(() {
      _shopIndex = index;
      _confirmDeleteId = null;
    });
    if (_liveMode) _loadShopData(index).catchError((_) {});
  }

  Future<void> _toggleOpen(bool v) async {
    if (!_liveMode) {
      setState(() => _openStates[_shopIndex] = v);
      showAppSnack(
          context, v ? 'المحل اتفتح — تجريبي' : 'المحل اتقفل — تجريبي');
      return;
    }
    if (_busy) return;
    _busy = true;
    final sid = _liveShopIds[_shopIndex];
    try {
      await live.client.ownerShopSetOpen(sid, v);
      setState(() {
        _openStates[_shopIndex] = v;
        _liveShops[_shopIndex] = _rebuildShop(_shopIndex, open: v);
      });
      _snack(v ? 'المحل اتفتح' : 'المحل اتقفل');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      _busy = false;
    }
  }

  Restaurant _rebuildShop(int i, {bool? open}) {
    final s = _liveShops[i];
    return Restaurant(s.name, s.type, s.region, s.address, s.itemCount,
        s.icon, s.from, s.to,
        open: open ?? s.open, coverImage: s.coverImage, id: s.id);
  }

  void _toggleDelivery(bool v) {
    // ديمو فقط. في الوضع الحقيقي التفعيل للأدمن — السويتش معطّل.
    setState(() => _deliveryStates[_shopIndex] = v);
    showAppSnack(
        context,
        v
            ? 'التوصيل اتفتح لمحلك — تجريبي'
            : 'التوصيل اتقفل لمحلك — تجريبي');
  }

  /// تغيير اللوجو/الغلاف: في الوضع الحقيقي رفع فعلي عبر POST /api/files
  /// (JPG أو PNG لحد 4MB) ثم ربطه بالمحل عبر identity. في الديمو حوار
  /// يشرح الآلية فقط.
  Future<void> _changeIdentity(String kind) async {
    if (!_liveMode) return _showIdentityInfo(kind);
    if (_busy) return;
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 4000000) {
      _snack('الصورة كبيرة (الحد 4 ميجابايت)');
      return;
    }
    setState(() => _busy = true);
    try {
      final fid = await live.client.uploadFileBase64(base64Encode(bytes));
      await live.client.ownerShopIdentity(_liveShopIds[_shopIndex],
          logoFileId: kind == 'logo' ? fid : null,
          coverFileId: kind == 'cover' ? fid : null);
      _snack(kind == 'logo' ? 'تم تغيير اللوجو' : 'تم تغيير الغلاف');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showIdentityInfo(String kind) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(kind == 'logo' ? 'تغيير اللوجو' : 'تغيير الغلاف',
            style: titleSm),
        content: Text(
          'رفع الصور بيتم عبر POST /api/files — JPG أو PNG لحد 4MB، والسيرفر بيرجع id للصورة. في النسخة التجريبية الصورة الحالية ديمو ومش بتتغير.',
          style: body,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('فهمت',
                style: t(14,
                    weight: FontWeight.w800, color: AppColors.orange)),
          ),
        ],
      ),
    );
  }

  Future<void> _showAddCategory() async {
    final nameController = TextEditingController();
    final added = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('أضف قسم', style: titleSm),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            hintText: tr('اسم القسم'),
            hintStyle: caption,
            filled: true,
            fillColor: AppColors.bg,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: AppColors.line),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('إلغاء',
                style: t(14,
                    weight: FontWeight.w800, color: AppColors.muted)),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.orange,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child: Text('أضف',
                style: t(14,
                    weight: FontWeight.w800, color: Colors.white)),
          ),
        ],
      ),
    );
    final name = nameController.text.trim();
    nameController.dispose();
    if (added != true) return;
    if (name.isEmpty) {
      showAppSnack(context, 'اكتب اسم القسم الأول');
      return;
    }
    if (!_liveMode) {
      setState(() =>
          _menu.add((name: name, liveId: null, products: <_ShopProduct>[])));
      showAppSnack(context, 'تم إضافة القسم — تجريبي');
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      final r = await live.client
          .ownerShopAddCategory(_liveShopIds[_shopIndex], name);
      setState(() => _menu.add((
            name: '${r['name_ar'] ?? name}',
            liveId: (r['id'] as num).toInt(),
            products: <_ShopProduct>[]
          )));
      _snack('تم إضافة القسم');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      _busy = false;
    }
  }

  /// صورة اختيارية لمنتج: اختيار ثم رفع عبر /api/files. ترجع (fileId, url).
  Future<(int, String)?> _pickAndUploadImage() async {
    final picked = await ImagePicker()
        .pickImage(source: ImageSource.gallery, maxWidth: 1200);
    if (picked == null) return null;
    final bytes = await picked.readAsBytes();
    if (bytes.length > 4000000) {
      _snack('الصورة كبيرة (الحد 4 ميجابايت)');
      return null;
    }
    final fid = await live.client.uploadFileBase64(base64Encode(bytes));
    return (fid, live.client.shopImageUrl(_liveShopIds[_shopIndex], fid));
  }


  /// فورم الصنف (إضافة/تعديل) على عقد main: وصف اختياري (1-500)، متاح/غير متاح،
  /// صور لحد max_images، سعر عشري، وقسم اختياري. بعد الحفظ بنعيد تحميل المحل.
  Future<void> _liveItemForm({int? catIndex, int? prodIndex}) async {
    final sid = _liveShopIds[_shopIndex];
    final lim = _itemLimits[sid] ?? const {};
    final maxImages = (lim['max_images'] as num?)?.toInt() ?? 3;
    final needImage = lim['require_image'] == true;
    final p = (catIndex != null && prodIndex != null)
        ? _menu[catIndex].products[prodIndex]
        : null;
    final raw = p == null ? null : _rawItems['$sid:${p.id}'];
    final editing = p != null;
    String fmt(num? v) {
      if (v == null) return '';
      final d = v.toDouble();
      return d == d.roundToDouble() ? '${d.round()}' : '$d';
    }
    final nameC = TextEditingController(text: p?.name ?? '');
    final priceC = TextEditingController(text: fmt(raw?['price'] as num? ?? p?.price));
    final descC = TextEditingController(text: '${raw?['description'] ?? ''}');
    var available = raw == null ? true : (raw['is_available'] != false && raw['is_available'] != 0);
    final imgs = <(int, String)>[
      for (final id in ((raw?['image_ids'] as List?) ?? const []))
        ((id as num).toInt(), live.client.shopImageUrl(sid, id.toInt())),
    ];
    final imagesChanged = ValueNotifier<bool>(false);
    int? catId = catIndex == null ? null : _menu[catIndex].liveId;
    final origCatId = catId;
    var picking = false;
    String? error;
    InputDecoration dec(String h) => InputDecoration(
          hintText: h,
          hintStyle: caption,
          filled: true,
          fillColor: AppColors.bg,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: AppColors.line),
          ),
        );
    final ok = await showDialog<bool>(
      context: context,
      builder: (dctx) => StatefulBuilder(
        builder: (dctx, setDialog) => AlertDialog(
          title: Text(editing ? 'تعديل الصنف' : 'إضافة صنف جديد', style: titleSm),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(key: const Key('item_name'), controller: nameC, decoration: dec('اسم الصنف')),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('item_price'),
                  controller: priceC,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  decoration: dec('السعر (ج)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('item_desc'),
                  controller: descC,
                  maxLines: 3,
                  maxLength: 500,
                  decoration: dec('وصف الصنف (اختياري)'),
                ),
                  DropdownButtonFormField<int?>(
                    key: const Key('item_cat'),
                    value: catId,
                    decoration: dec('القسم'),
                    items: [
                      DropdownMenuItem<int?>(value: null, child: Text('من غير قسم')),
                      for (final c in _menu.where((c) => c.liveId != null))
                        DropdownMenuItem<int?>(value: c.liveId, child: Text(c.name)),
                    ],
                    onChanged: (v) => setDialog(() => catId = v),
                  ),
                SwitchListTile(
                  key: const Key('item_available'),
                  contentPadding: EdgeInsets.zero,
                  value: available,
                  title: Text('متاح للطلب', style: t(13, weight: FontWeight.w800)),
                  onChanged: (v) => setDialog(() => available = v),
                ),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < imgs.length; i++)
                    Stack(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.network(imgs[i].$2, width: 64, height: 64, fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(width: 64, height: 64, color: AppColors.bg, child: const Icon(Icons.image_outlined))),
                      ),
                      PositionedDirectional(
                        top: 0, end: 0,
                        child: InkWell(
                          key: Key('item_img_rm_$i'),
                          onTap: () => setDialog(() { imgs.removeAt(i); imagesChanged.value = true; }),
                          child: const CircleAvatar(radius: 10, backgroundColor: Colors.black54, child: Icon(Icons.close, size: 12, color: Colors.white)),
                        ),
                      ),
                    ]),
                ]),
                if (imgs.length < maxImages)
                  OutlinedButton.icon(
                    key: const Key('item_add_image'),
                    onPressed: picking
                        ? null
                        : () async {
                            setDialog(() => picking = true);
                            try {
                              final r = await _pickAndUploadImage();
                              if (r != null) { imgs.add(r); imagesChanged.value = true; }
                            } on api.ApiError catch (e) {
                              _snack(e.message);
                            }
                            setDialog(() => picking = false);
                          },
                    icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                    label: Text(
                      picking ? 'بيترفع...' : trArgs('أضف صورة ({0}/{1}){2}', [imgs.length, maxImages, needImage ? ' — مطلوبة' : '']),
                      style: t(13, weight: FontWeight.w800, color: AppColors.orange),
                    ),
                  ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!, key: const Key('item_error'), style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dctx).pop(false), child: Text('إلغاء', style: t(14, weight: FontWeight.w800, color: AppColors.muted))),
            FilledButton(
              key: const Key('item_save'),
              onPressed: () {
                final n = nameC.text.trim();
                final pr = double.tryParse(priceC.text.trim().replaceAll(',', '.'));
                String? e;
                if (n.length < 2 || n.length > 80) {
                  e = 'اسم الصنف من 2 لـ 80 حرف';
                } else if (pr == null || pr <= 0) {
                  e = 'اكتب سعر صحيح أكبر من صفر';
                } else if (descC.text.trim().length > 500) {
                  e = 'الوصف أقصاه 500 حرف';
                } else if (needImage && imgs.isEmpty) {
                  e = 'صورة الصنف مطلوبة لنوع المحل ده';
                }
                if (e != null) {
                  setDialog(() => error = e);
                  return;
                }
                Navigator.of(dctx).pop(true);
              },
              style: FilledButton.styleFrom(backgroundColor: AppColors.orange, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              child: Text(editing ? 'حفظ' : 'أضف', style: t(14, weight: FontWeight.w800, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    final name = nameC.text.trim();
    final price = double.tryParse(priceC.text.trim().replaceAll(',', '.')) ?? 0;
    final desc = descC.text.trim();
    // مفيش dispose: الديالوج لسه بيقفل بأنيميشن وبيستخدم الكنترولرز
    if (ok != true || _busy) return;
    _busy = true;
    try {
      final ids = imgs.map((e) => e.$1).toList();
      if (editing) {
        await live.client.ownerShopEditItem(sid, int.parse(p.id),
            nameAr: name, price: price, description: desc, isAvailable: available,
            imageIds: imagesChanged.value ? ids : null,
            sendCategory: catId != origCatId, categoryId: catId);
        _snack('تم تعديل الصنف');
      } else {
        await live.client.ownerShopAddItem(sid,
            nameAr: name, price: price, categoryId: catId,
            description: desc.isEmpty ? null : desc, isAvailable: available, imageIds: ids);
        _snack('تم إضافة الصنف');
      }
      await _loadShopData(_shopIndex);
    } on api.ApiError catch (e) {
      if (e.status == 429 && mounted) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('وصلت للحد الأقصى', style: titleSm),
            content: Text(e.message, key: Key('item_limit_msg')),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
          ),
        );
      } else {
        _snack(e.message);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _showAddProduct(int catIndex) async {
    if (_liveMode) return _liveItemForm(catIndex: catIndex);
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    (int, String)? pickedImage; // live فقط
    var picking = false;
    final added = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: Text(trArgs('أضف منتج — {0}', [_menu[catIndex].name]), style: titleSm),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  hintText: tr('اسم المنتج'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: tr('السعر (ج)'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              if (_liveMode)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: picking
                        ? null
                        : () async {
                            setDialog(() => picking = true);
                            try {
                              pickedImage = await _pickAndUploadImage();
                            } on api.ApiError catch (e) {
                              _snack(e.message);
                            }
                            setDialog(() => picking = false);
                          },
                    icon: Icon(
                        pickedImage != null
                            ? Icons.check_circle_outline
                            : Icons.add_photo_alternate_outlined,
                        size: 18),
                    label: Text(
                      pickedImage != null
                          ? 'الصورة اترفعت ✓'
                          : (picking ? 'بيترفع...' : 'أضف صورة (اختياري)'),
                      style: t(13,
                          weight: FontWeight.w800, color: AppColors.orange),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.orange),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                )
              else
                Text(
                  'الصورة بتترفع عبر POST /api/files — JPG أو PNG لحد 4MB. المنتج الجديد بيظهر من غير صورة لحد ما ترفعها.',
                  style: caption,
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text('إلغاء',
                  style: t(14,
                      weight: FontWeight.w800, color: AppColors.muted)),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.orange,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('أضف',
                  style: t(14,
                      weight: FontWeight.w800, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    final price = int.tryParse(priceController.text.trim()) ?? 0;
    nameController.dispose();
    priceController.dispose();
    if (added != true) return;
    if (name.isEmpty || price <= 0) {
      showAppSnack(context, 'اكتب اسم المنتج وسعر صحيح أكبر من صفر');
      return;
    }
    if (!_liveMode) {
      setState(() {
        _menu[catIndex].products.add((
          id: 'new-${_nextProductId++}',
          name: name,
          price: price,
          image: null
        ));
      });
      showAppSnack(context, 'تم إضافة المنتج — تجريبي');
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      final r = await live.client.ownerShopAddItem(
        _liveShopIds[_shopIndex],
        nameAr: name,
        price: price.toDouble(),
        categoryId: _menu[catIndex].liveId,
        imageIds: pickedImage != null ? [pickedImage!.$1] : null,
      );
      setState(() {
        _menu[catIndex].products.add((
          id: '${r['id']}',
          name: name,
          price: price,
          image: pickedImage?.$2,
        ));
      });
      _snack('تم إضافة المنتج');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      _busy = false;
    }
  }

  Future<void> _showEditProduct(int catIndex, int prodIndex) async {
    if (_liveMode) return _liveItemForm(catIndex: catIndex, prodIndex: prodIndex);
    final p = _menu[catIndex].products[prodIndex];
    final nameController = TextEditingController(text: p.name);
    final priceController = TextEditingController(text: '${p.price}');
    (int, String)? pickedImage; // live فقط
    var picking = false;
    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialog) => AlertDialog(
          title: Text('تعديل المنتج', style: titleSm),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(
                  hintText: tr('اسم المنتج'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: priceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  hintText: tr('السعر (ج)'),
                  hintStyle: caption,
                  filled: true,
                  fillColor: AppColors.bg,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: AppColors.line),
                  ),
                ),
              ),
              if (_liveMode) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: picking
                        ? null
                        : () async {
                            setDialog(() => picking = true);
                            try {
                              pickedImage = await _pickAndUploadImage();
                            } on api.ApiError catch (e) {
                              _snack(e.message);
                            }
                            setDialog(() => picking = false);
                          },
                    icon: Icon(
                        pickedImage != null
                            ? Icons.check_circle_outline
                            : Icons.add_photo_alternate_outlined,
                        size: 18),
                    label: Text(
                      pickedImage != null
                          ? 'صورة جديدة اترفعت ✓'
                          : (picking ? 'بيترفع...' : 'غيّر الصورة (اختياري)'),
                      style: t(13,
                          weight: FontWeight.w800, color: AppColors.orange),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: AppColors.orange),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text('إلغاء',
                  style: t(14,
                      weight: FontWeight.w800, color: AppColors.muted)),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.orange,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('حفظ',
                  style: t(14,
                      weight: FontWeight.w800, color: Colors.white)),
            ),
          ],
        ),
      ),
    );
    final name = nameController.text.trim();
    final price = int.tryParse(priceController.text.trim()) ?? 0;
    nameController.dispose();
    priceController.dispose();
    if (saved != true) return;
    if (name.isEmpty || price <= 0) {
      showAppSnack(context, 'اكتب اسم المنتج وسعر صحيح أكبر من صفر');
      return;
    }
    if (!_liveMode) {
      setState(() {
        _menu[catIndex].products[prodIndex] =
            (id: p.id, name: name, price: price, image: p.image);
      });
      showAppSnack(context, 'تم تعديل المنتج — تجريبي');
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      await live.client.ownerShopEditItem(
        _liveShopIds[_shopIndex],
        int.parse(p.id),
        nameAr: name,
        price: price.toDouble(),
        imageIds: pickedImage != null ? [pickedImage!.$1] : null,
      );
      setState(() {
        _menu[catIndex].products[prodIndex] = (
          id: p.id,
          name: name,
          price: price,
          image: pickedImage?.$2 ?? p.image,
        );
      });
      _snack('تم تعديل المنتج');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      _busy = false;
    }
  }

  /// حذف بخطوتين: أول دوسة بتقلب الزرار لـ «تأكيد؟»، والتانية بتحذف.
  Future<void> _deleteProduct(int catIndex, int prodIndex) async {
    final p = _menu[catIndex].products[prodIndex];
    if (_confirmDeleteId != p.id) {
      setState(() => _confirmDeleteId = p.id);
      return;
    }
    if (!_liveMode) {
      setState(() {
        _menu[catIndex].products.removeAt(prodIndex);
        _confirmDeleteId = null;
      });
      showAppSnack(context, 'تم حذف المنتج — تجريبي');
      return;
    }
    if (_busy) return;
    _busy = true;
    try {
      await live.client
          .ownerShopDeleteItem(_liveShopIds[_shopIndex], int.parse(p.id));
      setState(() {
        _menu[catIndex].products.removeAt(prodIndex);
        _featuredByShop[_shopIndex].remove(p.id);
        _confirmDeleteId = null;
      });
      _snack('تم حذف المنتج');
    } on api.ApiError catch (e) {
      _snack(e.message);
    } finally {
      _busy = false;
    }
  }

  void _moveProduct(int catIndex, int prodIndex, int delta) {
    final products = _menu[catIndex].products;
    final next = prodIndex + delta;
    if (next < 0 || next >= products.length) return;
    setState(() {
      final item = products.removeAt(prodIndex);
      products.insert(next, item);
    });
    if (_liveMode) _persistMenuOrder();
  }

  void _moveCategory(int catIndex, int delta) {
    final next = catIndex + delta;
    if (next < 0 || next >= _menu.length) return;
    setState(() {
      final item = _menu.removeAt(catIndex);
      _menu.insert(next, item);
    });
    if (_liveMode) _persistMenuOrder();
  }

  /// حفظ ترتيب المنيو الحالي على السيرفر (كل الأقسام + كل الأصناف، مع
  /// الحفاظ على الأصناف المميزة). عند الرفض (تضارب نسخة) بنعيد التحميل.
  Future<void> _persistMenuOrder() async {
    final index = _shopIndex;
    final sid = _liveShopIds[index];
    final menu = _menus[index];
    final catIds = [
      for (final c in menu) if (c.liveId != null) c.liveId!
    ];
    final itemIds = [
      for (final c in menu) for (final p in c.products) int.parse(p.id)
    ];
    final feat = [
      for (final id in itemIds)
        if (_featuredByShop[index].contains('$id')) id
    ];
    try {
      await live.client.ownerShopMenuOrder(sid, catIds, itemIds, feat);
    } on api.ApiError catch (e) {
      _snack(e.message);
      await _loadShopData(index);
    }
  }

  Future<void> _advanceOrder(int index, OrderStatus next) async {
    final o = _orders[index];
    if (_liveMode) {
      if (_busy) return;
      final oid = int.tryParse(o.id.replaceAll('#', ''));
      if (oid == null) return;
      final action = next == OrderStatus.accepted
          ? 'accept'
          : next == OrderStatus.ready
              ? 'ready'
              : null;
      if (action == null) return; // الاستلام بيسجله المندوب مش المحل
      _busy = true;
      try {
        await live.client
            .ownerShopOrderAction(_liveShopIds[_shopIndex], oid, action);
        setState(() {
          _orders[index] = (
            id: o.id,
            customer: o.customer,
            items: o.items,
            total: o.total,
            status: next
          );
        });
        _snack(next == OrderStatus.accepted
            ? 'تم قبول الطلب'
            : 'الطلب جاهز للاستلام');
      } on api.ApiError catch (e) {
        _snack(e.message);
        await _loadShopData(_shopIndex);
      } finally {
        _busy = false;
      }
      return;
    }
    setState(() {
      _orders[index] = (
        id: o.id,
        customer: o.customer,
        items: o.items,
        total: o.total,
        status: next
      );
    });
    showAppSnack(
        context,
        next == OrderStatus.accepted
            ? 'تم قبول الطلب — تجريبي'
            : next == OrderStatus.ready
                ? 'الطلب جاهز للاستلام — تجريبي'
                : 'تم تسليم الطلب — تجريبي');
  }

  void _clearPickedOrders() {
    setState(() {
      _ordersByShop[_shopIndex] =
          _orders.where((o) => o.status != OrderStatus.picked).toList();
    });
    showAppSnack(
        context,
        _liveMode
            ? 'تم مسح الطلبات المسلَّمة من العرض'
            : 'تم مسح الطلبات المسلَّمة — تجريبي');
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: PageScaffold(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            PageHeader(
              title: 'لوحة المحل',
              subtitle: '${_shop.name} • ${_shop.region}',
              action: _liveMode ? null : const DemoBadge(),
            ),
            if (_loading) ...[
              const SizedBox(height: 120),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 12),
              Center(
                  child: Text('بيحمّل بيانات اللوحة...', style: caption)),
            ] else if (_loadError) ...[
              Padding(
                padding: const EdgeInsets.all(16),
                child: AppCard(
                  child: Column(
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppColors.red, size: 40),
                      const SizedBox(height: 12),
                      Text('حصل خطأ في تحميل البيانات', style: titleSm),
                      const SizedBox(height: 4),
                      Text(
                          _liveNote != null && live.active
                              ? _liveNote!
                              : trArgs('اتأكد من الاتصال وحاول تاني{0}', [_liveMode ? '' : ' — تجريبي']),
                          style: caption,
                          textAlign: TextAlign.center),
                      const SizedBox(height: 16),
                      SizedBox(
                        height: 48,
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _load,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.orange,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: Text('إعادة المحاولة',
                              style: t(14,
                                  weight: FontWeight.w800,
                                  color: Colors.white)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else ...[
              if (_liveNote != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Text(_liveNote!, style: caption),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _shopPicker(),
                    if (!_liveMode) ...[
                      const SizedBox(height: 8),
                      Text(
                        'للتجربة: أضف ?demo=error للرابط لعرض حالة الخطأ، و?demo=empty للقوائم الفاضية.',
                        style: caption,
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                            child: _tabButton(0, 'المحل',
                                Icons.storefront_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(1, 'المنيو',
                                Icons.restaurant_menu_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(2, 'الطلبات',
                                Icons.receipt_long_outlined)),
                        const SizedBox(width: 8),
                        Expanded(
                            child: _tabButton(3, 'توصيل',
                                Icons.local_shipping_outlined)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_tab == 0) _shopTab(),
                    if (_tab == 1) _menuTab(),
                    if (_tab == 2) _ordersTab(),
                    if (_tab == 3) _pickupTab(),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }


  /// «اطلب مندوب» للمحل — نفس مسار main: زر يظهر فقط لو السيرفر رجّع enabled
  /// (المفتاح العام AND مفتاح المحل)، وقائمة طلبات المحل مع الحالة والمندوب والأوقات
  /// وزر «تم التسليم» اليدوي (بعد الاستلام فقط). بلا أجرة ولا تفاوض: main كده.
  Widget _pickupTab() {
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _syncPickupTimer(); });
    if (!_liveMode) {
      return _emptyCard('التوصيل شغال على بيانات السيرفر',
          'سجّل الدخول كمحل معتمد عشان تشوف طلبات المندوب.', _refreshCurrent);
    }
    final sid = _liveShopIds[_shopIndex];
    final items = _pickupsByShop.length > _shopIndex
        ? _pickupsByShop[_shopIndex]
        : <Map>[];
    final enabled = _pickupEnabledByShop.length > _shopIndex
        ? _pickupEnabledByShop[_shopIndex]
        : false;
    final requestButton = CourierRequestHeader(items: items, busy: _busy, onRequest: () => _requestCourier(sid));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (enabled) requestButton,
        const SectionHeader(title: 'طلبات اطلب مندوب'),
        const SizedBox(height: 12),
        if (items.isEmpty)
          _emptyCard('مفيش طلبات مندوب لسه',
              'لما تضغط «اطلب مندوب» الطلب هيظهر هنا مع المندوب والوقت.',
              _refreshCurrent)
        else
          ...items.map((d) {
            final id = (d['id'] as num?)?.toInt() ?? 0;
            final status = '${d['status'] ?? ''}';
            final courier = d['courier_name'];
            final acc = _hhmm(d['accepted_at']);
            final pick = _hhmm(d['picked_at']);
            final del = _hhmm(d['delivered_at']);
            final price = d['pd_price'];
            final note = d['pd_note'];
            final canConfirm =
                status == 'picked_up' || status == 'heading_customer';
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(trArgs('طلب مندوب #{0}', [id]), style: titleSm)),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.cream,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(_pickupStatusLabel(status),
                              key: Key('shop_pd_status_$id'),
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text('${d['dropoff_text'] ?? ''}', style: caption),
                    if (courier != null)
                      Text(trArgs('المندوب: {0}', [courier]),
                          key: Key('shop_pd_courier_$id'), style: caption),
                    if (d['courier_phone'] != null && '${d['courier_phone']}'.isNotEmpty)
                      courierPhoneLink('${d['courier_phone']}', key: Key('shop_pd_phone_$id')),
                    if (acc.isNotEmpty || del.isNotEmpty)
                      Text([
                        if (acc.isNotEmpty) trArgs('قبول {0}', [acc]),
                        if (pick.isNotEmpty) trArgs('استلام {0}', [pick]),
                        if (del.isNotEmpty) trArgs('تسليم {0}', [del]),
                      ].join(' · '),
                          key: Key('shop_pd_times_$id'), style: caption),
                    if (price != null)
                      Text(trArgs('سعر الطلب: {0} ج', [(price as num).round()]),
                          style: caption),
                    if (note != null && '$note'.trim().isNotEmpty)
                      Text(trArgs('ملاحظة: {0}', [note]), style: caption),
                    if (courierRequestCancellable.contains(status))
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          key: Key('shop_pd_cancel_$id'),
                          onPressed: _busy ? null : () => _cancelCourier(id),
                          child: Text('إلغاء', style: t(12, weight: FontWeight.w800, color: AppColors.red)),
                        ),
                      ),
                    if (canConfirm) ...[
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 40,
                        width: double.infinity,
                        child: OutlinedButton(
                          key: Key('shop_pd_delivered_$id'),
                          onPressed: _busy
                              ? null
                              : () => _markPickupDelivered(sid, id),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: AppColors.orange),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text('تم التسليم',
                              style: t(12,
                                  weight: FontWeight.w800,
                                  color: AppColors.orange)),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  /// مسميات حالات main نفسها (STATUS_AR في provider_delivery.py).
  String _pickupStatusLabel(String s) => switch (s) {
        'searching' => 'بانتظار مندوب',
        'assigned' => 'تم القبول',
        'heading_pickup' => 'في الطريق للمحل',
        'picked_up' => 'تم الاستلام',
        'heading_customer' => 'في الطريق للعميل',
        'completed' => 'تم التسليم',
        'cancelled' => 'ملغي',
        'disputed' => 'قيد المراجعة',
        _ => s,
      };

  String _hhmm(dynamic secs) {
    final n = (secs as num?)?.toInt() ?? 0;
    if (n <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(n * 1000);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _requestCourier(int sid) async {
    final addr = TextEditingController();
    final phone = TextEditingController();
    final price = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('اطلب مندوب'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: addr,
              decoration:
                  InputDecoration(hintText: tr('عنوان التسليم (اختياري)'))),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration:
                  InputDecoration(hintText: tr('رقم العميل (اختياري)'))),
          TextField(
              controller: price,
              keyboardType: TextInputType.number,
              decoration:
                  InputDecoration(hintText: tr('سعر الطلب (اختياري)'))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('اطلب')),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    try {
      await live.client.ownerShopDeliveryRequest(
        sid,
        dropoffText: addr.text.trim(),
        customerPhone: phone.text.trim().isEmpty ? null : phone.text.trim(),
        price: int.tryParse(price.text.trim()),
        requestKey: 'sh-${DateTime.now().microsecondsSinceEpoch}',
      );
      if (mounted) showAppSnack(context, 'طلب المندوب اتبعت');
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في الاتصال — حاول تاني');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _refreshCurrent();
  }

  Future<void> _cancelCourier(int orderId) async {
    if (!await confirmCancelCourier(context)) return;
    setState(() => _busy = true);
    try {
      await live.client.cancelDeliveryOrder(orderId);
      if (mounted) showAppSnack(context, 'اتلغى طلب المندوب');
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في الاتصال — حاول تاني');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _loadShopData(_shopIndex).catchError((_) {});
  }

  Timer? _pickupTimer;

  /// تحديث حي كل 5 ثواني لطلبات المندوب الشغالة وإنت فاتح تبويب «اطلب مندوب».
  /// بيقف فورًا لما كل الطلبات توصل لحالة نهائية (مسلَّم/ملغي/مرفوض)،
  /// ولما تسيب التبويب أو تنزل التطبيق للخلفية.
  void _syncPickupTimer() {
    final items = _pickupsByShop.length > _shopIndex ? _pickupsByShop[_shopIndex] : const <Map>[];
    final active = _liveMode && _tab == 3 && items.any((x) => !courierRequestFinal.contains('${x['status']}'));
    if (!active) {
      _pickupTimer?.cancel();
      _pickupTimer = null;
    } else {
      _pickupTimer ??= Timer.periodic(const Duration(seconds: 5), (_) async {
        if (!mounted) return;
        try {
          final r = await live.client.ownerShopDeliveryRequests(_liveShopIds[_shopIndex]);
          if (!mounted) return;
          setState(() => _pickupsByShop[_shopIndex] = ((r['items'] as List?) ?? const []).whereType<Map>().toList());
          _syncPickupTimer(); // لو كل الطلبات خلصت، وقّف البولينج فورًا
        } catch (_) {}
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pickupTimer?.cancel();
    super.dispose();
  }

  Future<void> _markPickupDelivered(int sid, int orderId) async {
    setState(() => _busy = true);
    try {
      await live.client.ownerShopDeliveryDelivered(sid, orderId);
      if (mounted) showAppSnack(context, 'الطلب اتقفل مسلَّم');
    } on api.ApiError catch (e) {
      if (mounted) showAppSnack(context, e.message);
    } catch (_) {
      if (mounted) showAppSnack(context, 'حصل خطأ في الاتصال — حاول تاني');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    _refreshCurrent();
  }

  Widget _shopPicker() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader(title: 'محلاتك'),
        const SizedBox(height: 4),
        Text('اختار المحل اللي عايز تديره — كل محل ليه منيو وطلبات لوحده.',
            style: caption),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < _shops.length; i++)
              SizedBox(width: 160, child: _shopChip(i)),
          ],
        ),
      ],
    );
  }

  Widget _shopChip(int index) {
    final s = _shops[index];
    final selected = _shopIndex == index;
    final open = _openStates[index];
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _switchShop(index),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.navy : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.navy : AppColors.line),
          ),
          child: Column(
            children: [
              Icon(s.icon,
                  color: selected ? Colors.white : AppColors.orange,
                  size: 22),
              const SizedBox(height: 4),
              Text(s.name,
                  style: t(13,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink),
                  textAlign: TextAlign.center),
              const SizedBox(height: 2),
              Text(open ? 'مفتوح' : 'مقفول',
                  style: t(11,
                      weight: FontWeight.w700,
                      color: selected
                          ? Colors.white70
                          : (open ? AppColors.green : AppColors.red))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabButton(int index, String label, IconData icon) {
    final selected = _tab == index;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() { _tab = index; _syncPickupTimer(); }),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.orange : AppColors.card,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? AppColors.orange : AppColors.line),
          ),
          child: Column(
            children: [
              Icon(icon,
                  color: selected ? Colors.white : AppColors.muted, size: 20),
              const SizedBox(height: 4),
              Text(label,
                  style: t(12,
                      weight: FontWeight.w800,
                      color: selected ? Colors.white : AppColors.ink)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _shopTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _openCloseCard(),
        const SizedBox(height: 12),
        _identityCard(),
        const SizedBox(height: 12),
        _deliveryStateCard(),
      ],
    );
  }

  Widget _openCloseCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('حالة المحل', style: titleSm),
                    const SizedBox(height: 2),
                    Text(
                      _isOpen
                          ? 'المحل مفتوح — العملاء يقدروا يطلبوا.'
                          : 'المحل مقفول — العملاء مش هيقدروا يطلبوا.',
                      style: caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: _isOpen,
                activeThumbColor: AppColors.green,
                onChanged: (v) => _toggleOpen(v),
              ),
            ],
          ),
          if (!_isOpen) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('المحل مقفول حاليًا',
                      style: t(14,
                          weight: FontWeight.w800, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text('المنيو مش ظاهر للعملاء لحد ما تفتح المحل تاني.',
                      style: caption),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _identityCard() {
    final cover = _shop.coverImage;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'هوية المحل'),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: cover != null
                ? Image.asset(
                    cover,
                    height: 120,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _coverFallback(),
                  )
                : _coverFallback(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: _shop.from.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: AppColors.line),
                ),
                child: Icon(_shop.icon, color: _shop.from, size: 28),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_shop.name, style: titleSm),
                    const SizedBox(height: 2),
                    Text('${_shop.type} • ${_shop.address}', style: caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _changeIdentity('logo'),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.orange),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('غيّر اللوجو',
                      style: t(13,
                          weight: FontWeight.w800, color: AppColors.orange)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _changeIdentity('cover'),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.orange),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text('غيّر الغلاف',
                      style: t(13,
                          weight: FontWeight.w800, color: AppColors.orange)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _coverFallback() {
    return Container(
      height: 120,
      width: double.infinity,
      color: AppColors.cream,
      child: Icon(_shop.icon, color: AppColors.orange, size: 40),
    );
  }

  Widget _deliveryStateCard() {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('التوصيل لمحلك', style: titleSm),
                    const SizedBox(height: 2),
                    Text(
                      _deliveryOpen
                          ? 'التوصيل مفتوح لمحلك — الطلبات بتوصل للعملاء.'
                          : 'التوصيل مقفول لمحلك.',
                      style: caption,
                    ),
                  ],
                ),
              ),
              Switch(
                value: _deliveryOpen,
                activeThumbColor: AppColors.green,
                // الوضع الحقيقي: التفعيل للأدمن فقط — السويتش للعرض.
                onChanged: _liveMode ? null : _toggleDelivery,
              ),
            ],
          ),
          if (!_deliveryOpen) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amber.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('التوصيل مقفول لمحلك',
                      style: t(14,
                          weight: FontWeight.w800, color: AppColors.ink)),
                  const SizedBox(height: 2),
                  Text(
                    'الأدمن هو اللي بيفتح التوصيل لمحلك — لو محتاج تفتحه كلم الإدارة.',
                    style: caption,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _menuTab() {
    final noItems = _menu.every((c) => c.products.isEmpty);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
            title: 'أقسام المنيو',
            action: 'أضف قسم',
            onAction: _showAddCategory),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          height: 44,
          child: FilledButton.icon(
            key: const Key('shop_add_item_top'),
            onPressed: () {
              if (_liveMode) {
                _liveItemForm();
              } else if (_menu.isNotEmpty) {
                _showAddProduct(0);
              }
            },
            icon: const Icon(Icons.add, size: 20),
            label: Text('＋ إضافة صنف جديد',
                style: t(14, weight: FontWeight.w800, color: Colors.white)),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.orange,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ),
        if (noItems) ...[
          const SizedBox(height: 8),
          Text('مفيش منتجات في المنيو لسه. ضيف صنف أو قسم من فوق، والمنتجات هتظهر هنا.',
              key: const Key('shop_menu_empty_hint'), style: caption),
        ],
        const SizedBox(height: 4),
        Text('رتّب الأقسام والمنتجات بالأسهم — الترتيب ده هو ترتيب المنيو اللي بيشوفه العميل.',
            style: caption),
        const SizedBox(height: 12),
        ..._menu.asMap().entries.map((e) {
          final ci = e.key;
          final cat = e.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(cat.name, style: titleSm)),
                      IconButton(
                        icon: const Icon(Icons.arrow_upward, size: 20),
                        color: AppColors.orange,
                        onPressed: ci == 0
                            ? null
                            : () => _moveCategory(ci, -1),
                      ),
                      IconButton(
                        icon: const Icon(Icons.arrow_downward, size: 20),
                        color: AppColors.orange,
                        onPressed: ci == _menu.length - 1
                            ? null
                            : () => _moveCategory(ci, 1),
                      ),
                    ],
                  ),
                  if (cat.products.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('القسم ده فاضي — ضيف أول منتج.',
                          style: caption),
                    ),
                  ...cat.products.asMap().entries.map((pe) {
                    final pi = pe.key;
                    final p = pe.value;
                    final confirming = _confirmDeleteId == p.id;
                    return Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          _productThumb(p),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(p.name, style: bodyBold),
                                Text(trArgs('{0} ج', [p.price]), style: caption),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_upward, size: 18),
                            color: AppColors.muted,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: pi == 0
                                ? null
                                : () => _moveProduct(ci, pi, -1),
                          ),
                          IconButton(
                            icon: const Icon(Icons.arrow_downward, size: 18),
                            color: AppColors.muted,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: pi == cat.products.length - 1
                                ? null
                                : () => _moveProduct(ci, pi, 1),
                          ),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            color: AppColors.orange,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _showEditProduct(ci, pi),
                          ),
                          if (_liveMode)
                            IconButton(
                              icon: const Icon(Icons.tune, size: 20),
                              color: AppColors.heading,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(),
                              tooltip: tr('خيارات الصنف'),
                              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                                  builder: (_) => ShopItemOptionsScreen(
                                      shopId: _liveShopIds[_shopIndex],
                                      itemId: int.parse(p.id),
                                      itemName: p.name))),
                            ),
                          const SizedBox(width: 4),
                          TextButton(
                            onPressed: () => _deleteProduct(ci, pi),
                            style: TextButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: Text(confirming ? 'تأكيد؟' : 'حذف',
                                style: t(12,
                                    weight: FontWeight.w800,
                                    color: AppColors.red)),
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 40,
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _showAddProduct(ci),
                      icon: const Icon(Icons.add_outlined, size: 18),
                      label: Text('أضف منتج',
                          style: t(13,
                              weight: FontWeight.w800,
                              color: AppColors.orange)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.orange),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _productThumb(_ShopProduct p) {
    if (p.image != null) {
      final network = p.image!.startsWith('http');
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: network
            ? Image.network(
                p.image!,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _thumbFallback(),
              )
            : Image.asset(
                p.image!,
                width: 44,
                height: 44,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _thumbFallback(),
              ),
      );
    }
    return _thumbFallback();
  }

  Widget _thumbFallback() {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.cream,
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.fastfood_outlined,
          color: AppColors.orange, size: 22),
    );
  }

  Widget _ordersTab() {
    // طلبات السلة (قرار المالك 10:45): محطة المحل جوه أوردر واحد فيه أكتر من
    // محل. بتظهر فوق طلبات main — نفس دورة المحل (قبول ثم تم التجهيز).
    final cartSection = _liveMode && _liveShopIds.isNotEmpty
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: OutlinedButton.icon(
                key: Key('open_shop_delivery_dash'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => DeliveryDashboardPage(base: '/owner/shops/${_liveShopIds[_shopIndex]}', shop: true))),
                icon: Icon(Icons.insights_outlined, size: 20),
                label: const Text('لوحة الدليفري'),
              ),
            ),
            ShopCartStopsSection(shopId: _liveShopIds[_shopIndex]),
          ])
        : const SizedBox.shrink();
    if (_orders.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          cartSection,
          _emptyCard(
            'مفيش طلبات لسه',
            'طلبات العملاء من محلك هتظهر هنا.',
            _refreshCurrent,
          ),
        ],
      );
    }
    final hasPicked = _orders.any((o) => o.status == OrderStatus.picked);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        cartSection,
        Row(
          children: [
            const Expanded(child: SectionHeader(title: 'طلبات المحل')),
            if (hasPicked)
              TextButton(
                onPressed: _clearPickedOrders,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                child: Text('مسح الطلبات المسلَّمة',
                    style: t(12,
                        weight: FontWeight.w800, color: AppColors.red)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text('جهّز الطلب واضغط «تم التجهيز للاستلام» — العميل بيستلم بكود الاستلام.',
            style: caption),
        const SizedBox(height: 12),
        ..._orders.asMap().entries.map((e) {
          final i = e.key;
          final o = e.value;
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                          child: Text(
                              trArgs('طلب {0}{1}', [o.id, o.customer.isNotEmpty ? ' • ${o.customer}' : '']),
                              style: titleSm)),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.cream,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(o.status.label,
                            style: t(12,
                                weight: FontWeight.w800,
                                color: AppColors.orange)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(o.items, style: body),
                  const SizedBox(height: 2),
                  Text(trArgs('الإجمالي: {0} ج', [o.total]), style: caption),
                  const SizedBox(height: 10),
                  if (o.status == OrderStatus.newOrder)
                    _orderActionButton('قبول الطلب', AppColors.navy,
                        () => _advanceOrder(i, OrderStatus.accepted)),
                  if (o.status == OrderStatus.accepted)
                    _orderActionButton('تم التجهيز للاستلام',
                        AppColors.orange, () => _advanceOrder(i, OrderStatus.ready)),
                  if (o.status == OrderStatus.ready && !_liveMode)
                    _orderActionButton('تم الاستلام', AppColors.green,
                        () => _advanceOrder(i, OrderStatus.picked)),
                  if (o.status == OrderStatus.ready && _liveMode)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.cream,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text('جاهز — في انتظار المندوب يستلمه',
                          style: bodyBold),
                    ),
                  if (o.status == OrderStatus.picked)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: AppColors.greenSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                          _liveMode
                              ? 'المندوب استلم الطلب من المحل'
                              : 'تم تسليم الطلب للعميل — تجريبي',
                          style: bodyBold),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _orderActionButton(
      String label, Color color, VoidCallback onPressed) {
    return SizedBox(
      height: 44,
      width: double.infinity,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        child: Text(label,
            style:
                t(13, weight: FontWeight.w800, color: Colors.white)),
      ),
    );
  }

  Widget _emptyCard(String title, String sub, VoidCallback onAction) {
    return AppCard(
      child: Column(
        children: [
          Icon(Icons.inbox_outlined, color: AppColors.muted, size: 40),
          const SizedBox(height: 8),
          Text(title, style: titleSm),
          const SizedBox(height: 4),
          Text(sub, style: caption, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          SizedBox(
            height: 44,
            width: double.infinity,
            child: OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppColors.orange),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
              child: Text('تحديث البيانات',
                  style:
                      t(13, weight: FontWeight.w800, color: AppColors.orange)),
            ),
          ),
        ],
      ),
    );
  }
}
