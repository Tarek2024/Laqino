import './ui.dart';
import 'live.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'screens/chat_list.dart';
import 'screens/circle/circle_home.dart';
import 'screens/courier_dashboard.dart';
import 'screens/inquiries_live.dart';
import 'screens/my_delivery_orders.dart';
import 'screens/my_listings_live.dart';
import 'screens/notifications.dart';
import 'screens/order_router.dart';
import 'screens/pharmacy_dashboard.dart';
import 'screens/pharmacy_live.dart';
import 'screens/rx_router.dart';
import 'screens/shop_dashboard.dart';
import 'theme.dart';

/// إشعارات FCM. آمنة: لو الـ build من غير google-services.json (أو السيرفر
/// مش مفعّل FCM) التطبيق يكمل عادي من غير إشعارات.
class Push {
  static bool _ready = false;
  /// مفتاح الملاحة العام: الضغط على إشعار يفتح الشاشة المناسبة.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  /// مفتاح الـScaffoldMessenger: بانر الإشعار والتطبيق مفتوح (onMessage).
  static final GlobalKey<ScaffoldMessengerState> messengerKey = GlobalKey<ScaffoldMessengerState>();
  static bool _listenersSet = false;

  /// قناة أندرويد اللي السيرفر بيبعت عليها (domains/fcm.py: CHANNEL = laqino_alerts).
  /// من غير إنشاء التطبيق ليها، أندرويد 8+ بيعمل قناة بديلة بأهمية واطية أو
  /// يخفي التنبيه — عشان كده بتتنشأ عند بدء التطبيق بأهمية عالية وصوت.
  static const MethodChannel _androidChannel = MethodChannel('laqino/notifications');

  /// إنشاء قنوات الإشعارات (idempotent: آمنة تتنده كل مرة يفتح التطبيق).
  /// على غير أندرويد أو في الاختبارات مفيش MethodChannel فبترجع بهدوء.
  static Future<void> createChannels() async {
    try {
      await _androidChannel.invokeMethod('createChannels');
    } catch (_) {
      // مش أندرويد (أو اختبار ويدجت): مفيش قنوات، والتطبيق يكمل عادي.
    }
  }

  /// الضغط على إشعار: حدّد الوجهة من data.kind اللي السيرفر بيبعته.
  static void _openMessage(RemoteMessage m) => openData(m.data);

  /// كل أنواع البوش اللي السيرفر بيبعتها (domains/fcm.py → TEXTS) وكل نوع
  /// بيفتح شاشته: مفيش نوع بيرجع للرئيسية ولا «يظهر العدد وبس».
  /// - order (مندوب) / product (صيدلية) / shop (محل) / inquiry (صيدلية)
  ///   وmedical: لو البيانات جاية من نسخة الصيدلية (data.url فيها
  ///   pharmacy.html) تفتح لوحة الصيدلية. للعميل: لو الإشعار جاي برقم
  ///   الروشتة نفتح الروشتة نفسها (زي main)، ومن غير رقم نرجع لشاشة
  ///   الإشعارات — مش للرئيسية.
  /// - order_update / shop_update / product_update: طلب العميل نفسه.
  /// - cart_update: تتبع السلة (عميل) / لوحة المندوب. community: الدايرة.
  /// - chat: قائمة المحادثات. market: إعلاناتي.
  static void openData(Map<String, dynamic> data) {
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    final kind = '${data['kind'] ?? ''}';
    final url = '${data['url'] ?? ''}';
    // نقطة 4: الإشعار يفتح صفحة الطلب نفسها، مش الرئيسية.
    // السيرفر بيبعت رقم الطلب في data.oid؛ لو مش موجود نرجع للقائمة.
    final oid = int.tryParse('${data['oid'] ?? ''}');
    final kindOfOrder = orderKindOf(oidKind: '${data['oid_kind'] ?? ''}');
    void push(Widget screen) =>
        nav.push(MaterialPageRoute(builder: (_) => screen));
    switch (kind) {
      case 'delivery': // نفس معنى order: طلب توصيل جديد للمندوب (fcm.py TEXTS)
      case 'order':
        if (!showsToCurrentAccount(data)) {
          push(const NotificationsScreen());
          break;
        }
        // طلب جديد للمندوب → لوحة المندوب على تاب «متاح» على كارت الطلب نفسه.
        // طلبات السلة (oid_kind=cart) أرقامها في مساحة تانية عن طلبات
        // التوصيل: بتروح focusCartOrderId عشان ما تطابقش طلب توصيل بنفس الرقم.
        final okind = '${data['oid_kind'] ?? ''}'.toLowerCase();
        final isCart = okind == 'cart' || okind == 'product';
        openCourierOrder(nav.context,
            deliveryOrderId: isCart ? null : oid,
            cartOrderId: isCart ? oid : null);
      case 'order_update':
        // إشعار الصيدلية (طلب توصيل من ردّها): url فيه pharmacy والطلب مش
        // طلب العميل — فتح تتبع العميل بيطلّع «الطلب غير موجود». بنفتح
        // تاب «توصيلات» في لوحة الصيدلية.
        if (url.contains('pharmacy')) {
          push(const PharmacyDashboardScreen(initialTab: 3));
        } else if (oid != null && oid > 0) {
          // نفس شاشة التتبع اللي بيوصلها من السلة/طلباتي — حسب نوع الطلب.
          openOrderTracking(nav.context, oid, kindOfOrder);
        } else if (live.isCourierAccount) {
          // من غير رقم طلب (مسار المحلات: قاومة/تحديث للمندوب): لوحة المندوب.
          push(const CourierDashboardScreen(initialTab: 1));
        } else {
          push(const MyDeliveryOrdersPage());
        }
      case 'courier_order':
        // تحديث طلب للمندوب: لوحته مع إبراز الطلب (مش تتبع العميل).
        openCourierOrder(nav.context,
            deliveryOrderId: (oid != null && oid > 0) ? oid : null,
            initialTab: 1);
      case 'cart_update':
        // السيرفر (cart.py) بيبعته للعميل وللمندوب: المندوب لوحته، والعميل
        // تتبع السلة بنفس الرقم (oid_kind=cart).
        if (live.isCourierAccount) {
          openCourierOrder(nav.context,
              cartOrderId: (oid != null && oid > 0) ? oid : null,
              initialTab: 1);
        } else if (oid != null && oid > 0) {
          openOrderTracking(nav.context, oid, OrderKind.cart);
        } else {
          push(const MyDeliveryOrdersPage());
        }
      case 'community':
        // تحديث في «الدايرة» → صفحة الدايرة.
        push(const CircleHomePage());
      case 'shop_update':
        // تحديث طلب محل: بيتحوّل لطلب توصيل، فمكانه «طلباتي» (الدليفري) وعلى
        // الطلب نفسه لما الرقم موجود.
        push(MyDeliveryOrdersPage(
            focusOrderId: (oid != null && oid > 0) ? oid : null));
      case 'product_update':
        // تحديث طلب منتجات: نفس اللي الإشعار المخزّن بيفتحه (طلبات المنتجات).
        push(MyProductOrdersPage(
            focusOrderId: (oid != null && oid > 0) ? oid : null));
      case 'product':
        // طلب منتجات جديد → الصيدلية تقبله من لوحتها (تاب المنتجات)
        push(const PharmacyDashboardScreen());
      case 'shop':
        // طلب جديد من عميل → لوحة المحل
        push(const ShopDashboardScreen());
      case 'inquiry':
        // استفسار دواء جديد → تاب الاستفسارات في لوحة الصيدلية (مش شاشة العميل)
        push(const PharmacyDashboardScreen(initialTab: 1));
      case 'medical':
        // روشتة/رد طبي: نسخة الصيدلية توصلها بـ data.url = /pharmacy.html
        if (url.contains('pharmacy')) {
          // تاب «روشتات» (2) بس لما السيرفر يقول صراحةً إن ده إشعار روشتة
          // (oid_kind=prescription). أي medical تاني للصيدلية (زي «تم توصيل
          // الطلب» اللي بييجي بـoid=رقم طلب الدليفري بدون oid_kind) يفضل
          // على تاب التوصيلات (3) زي الأول — الـoid الخام مش دليل إنه روشتة.
          final oidKind = '${data['oid_kind'] ?? ''}'.toLowerCase();
          if (oidKind == 'prescription') {
            final rxId = _medicalRxId(data);
            if (rxId != null && rxId > 0) {
              push(PharmacyDashboardScreen(initialTab: 2, focusRxId: rxId));
              break;
            }
          }
          push(const PharmacyDashboardScreen(initialTab: 3));
          break;
        }
        // العميل: رد صيدلية على استفسار دواء → «استعلاماتي» على نفس الاستفسار (مش شاشة الإشعارات).
        final inqId = medicalInquiryId(data);
        if (inqId != null && inqId > 0) {
          push(MedicineInquiriesPage(focusInquiryId: inqId));
          break;
        }
        // العميل: رقم الروشتة في data يفتح الروشتة نفسها (زي main).
        final rxId = _medicalRxId(data);
        if (rxId != null && rxId > 0) {
          // oid_kind='prescription': نفس شاشة الروشتة اللي المسار الداخلي
          // والإشعار بيفتحوها — مش شاشة الإشعارات.
          openRxReplies(nav.context, rxId);
        } else {
          push(const NotificationsScreen());
        }
      case 'chat':
        // شات: نفتح المحادثة نفسها لو الرقم معانا، وإلا القايمة.
        push(ChatListScreen(openThreadId: oid));
      case 'market':
        // حالة إعلان في السوق (نُشر/اترفض) → إعلاناتي
        push(const MyListingsPage());
      default:
        // نوع جديد من السيرفر: نفتح شاشة الإشعارات بدل ما نرمي المستخدم للرئيسية.
        push(const NotificationsScreen());
    }
  }

  /// رقم الروشتة من بيانات إشعار طبي.
  /// السيرفر (domains/fcm.py) بيبعت `oid` = رقم الروشتة كنص مع
  /// `oid_kind='prescription'`، وبس في إشعارات الروشتة — لما مفيش رقم
  /// الـpayload زي ما كان. وبنقبل أسماء تانية احتياطيًا، وبنستبعد oid لو
  /// جا معاه نوع طلب توصيل/منتجات/محل/سلة (ده مش روشتة).
  /// رقم استفسار الدواء من بيانات إشعار طبي (رد صيدلية على استفسار).
  /// السيرفر (domains/fcm.py) بيبعت `oid` = رقم الاستفسار مع `oid_kind='inquiry'`.
  static int? medicalInquiryId(Map<String, dynamic> data) {
    if ('${data['oid_kind'] ?? ''}'.toLowerCase() != 'inquiry') return null;
    final v = int.tryParse('${data['oid'] ?? ''}');
    return (v != null && v > 0) ? v : null;
  }

  static int? _medicalRxId(Map<String, dynamic> data) {
    final oidKind = '${data['oid_kind'] ?? ''}'.toLowerCase();
    if (oidKind == 'prescription') {
      final v = int.tryParse('${data['oid'] ?? ''}');
      if (v != null && v > 0) return v;
    }
    final notRx = const {'delivery', 'product', 'shop', 'cart', 'inquiry'}.contains(oidKind);
    for (final key in const ['rx_id', 'prescription_id', 'rx']) {
      final v = int.tryParse('${data[key] ?? ''}');
      if (v != null && v > 0) return v;
    }
    if (notRx) return null;
    for (final key in const ['oid', 'order_id']) {
      final v = int.tryParse('${data[key] ?? ''}');
      if (v != null && v > 0) return v;
    }
    return null;
  }

  /// التطبيق مفتوح: أندرويد مش بيعرض إشعار FCM في الفورجراوند، فبنعرضه هنا
  /// كبانر جوّه التطبيق بنفس النص، والضغط عليه بيفتح نفس الشاشة.
  static void _showForeground(RemoteMessage m) => showBanner(
        title: m.notification?.title ?? 'لاقينو',
        body: m.notification?.body ?? '',
        data: m.data,
      );

  /// نوع «order» = طلب توصيل جديد لمندوب: لحساب المندوب فقط (live.isCourierAccount من /me + /courier/status).
  static bool showsToCurrentAccount(Map<String, dynamic> data) {
    final k = '${data['kind'] ?? ''}';
    if ((k == 'order' || k == 'delivery') && live.active && !live.isCourierAccount) return false;
    return true;
  }

  /// بانر الإشعار جوّه التطبيق (منفصل عن [_showForeground] عشان يتختبر).
  static void showBanner({
    required String title,
    required String body,
    required Map<String, dynamic> data,
  }) {
    final messenger = messengerKey.currentState;
    if (messenger == null) return;
    // إشعارات المندوبين (طلب توصيل جديد) ما تظهرش لحساب مش مندوب حتى لو وصلت (الفلتر هنا كمان مش بس السيرفر).
    if (!showsToCurrentAccount(data)) return;
    // إنجليزي: نص الإشعار بيتترجم من kind، والعربي بيفضل نص السيرفر.
    final kindTitle = notifKindText('${data['kind'] ?? ''}');
    final showTitle = kindTitle.isNotEmpty ? kindTitle : title;
    final showBody = kindTitle.isNotEmpty ? '' : body;
    messenger.hideCurrentMaterialBanner();
    messenger.showMaterialBanner(MaterialBanner(
      key: const Key('push_banner'),
      backgroundColor: AppColors.navy,
      leading: const Icon(Icons.notifications_active_outlined, color: AppColors.orange),
      content: Text(
        showBody.isEmpty ? showTitle : '$showTitle\n$showBody',
        style: t(13, weight: FontWeight.w700, color: Colors.white),
      ),
      actions: [
        TextButton(
          key: const Key('push_banner_open'),
          onPressed: () {
            messenger.hideCurrentMaterialBanner();
            openData(data);
          },
          child: Text('عرض', style: t(13, weight: FontWeight.w800, color: AppColors.orange)),
        ),
        TextButton(
          key: const Key('push_banner_close'),
          onPressed: messenger.hideCurrentMaterialBanner,
          child: Text('إغلاق', style: t(13, color: Colors.white70)),
        ),
      ],
    ));
  }

  static void _setupOpenListeners() {
    if (_listenersSet) return;
    _listenersSet = true;
    // أي إشعار واصل = الطلبات اتغيرت: الشاشات المفتوحة تتحدّث فورًا.
    FirebaseMessaging.onMessage.listen((m) {
      bumpOrders();
      _showForeground(m);
    });
    FirebaseMessaging.onMessageOpenedApp.listen((m) {
      bumpOrders();
      _openMessage(m);
    });
    // التطبيق كان مقفول تمامًا واتفتح بالضغط على إشعار:
    FirebaseMessaging.instance.getInitialMessage().then((m) {
      if (m != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _openMessage(m));
      }
    });
  }
  /// null = لسه ما اتحاولش، true = الجهاز مسجّل على السيرفر، false = الإشعارات مش مفعّلة (السبب في [lastError]).
  static final ValueNotifier<bool?> enabled = ValueNotifier(null);
  static String? lastError;
  static String? _token;

  static Future<bool> _init() async {
    if (_ready) return true;
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (e) {
      lastError = 'firebase: $e';
      debugPrint('Push init failed: $e');
    }
    return _ready;
  }

  /// بعد تسجيل الدخول: اطلب الإذن واسجّل توكن الجهاز على السيرفر.
  static Future<void> register(api.LaqinoApi client) async {
    try {
      if (!await _init()) {
        enabled.value = false;
        return;
      }
      // القناة بتتنشأ تاني هنا بعد إذن الإشعارات (أول تشغيل ممكن يكون
      // التطبيق فتح قبل ما المستخدم يسمح).
      await createChannels();
      final m = FirebaseMessaging.instance;
      await m.requestPermission();
      final t = await m.getToken();
      if (t == null) {
        lastError = 'no token';
        enabled.value = false;
        return;
      }
      _token = t;
      await client.fcmRegister(t);
      enabled.value = true;
      _setupOpenListeners();
      m.onTokenRefresh.listen((n) {
        _token = n;
        client.fcmRegister(n).catchError((_) {});
      });
    } catch (e) {
      lastError = 'register: $e';
      debugPrint('Push register failed: $e');
      enabled.value = false;
    }
  }

  static Future<void> unregister(api.LaqinoApi client) async {
    try {
      final t = _token;
      if (t != null) await client.fcmUnregister(t);
    } catch (e) {
      debugPrint('Push unregister failed: $e');
    }
    enabled.value = null;
  }
}
