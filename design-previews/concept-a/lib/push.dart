import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'screens/courier_dashboard.dart';
import 'screens/my_delivery_orders.dart';
import 'screens/order_router.dart';

/// إشعارات FCM. آمنة: لو الـ build من غير google-services.json (أو السيرفر
/// مش مفعّل FCM) التطبيق يكمل عادي من غير إشعارات.
class Push {
  static bool _ready = false;
  /// مفتاح الملاحة العام: الضغط على إشعار يفتح الشاشة المناسبة.
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static bool _listenersSet = false;

  /// الضغط على إشعار: حدّد الوجهة من data.kind اللي السيرفر بيبعته.
  static void _openMessage(RemoteMessage m) {
    final kind = '${m.data['kind'] ?? ''}';
    final nav = navigatorKey.currentState;
    if (nav == null) return;
    // نقطة 4: الإشعار يفتح صفحة الطلب نفسها، مش الرئيسية.
    // السيرفر بيبعت رقم الطلب في data.oid (إضافة جديدة)؛ لو مش موجود نرجع للقائمة.
    final oid = int.tryParse('${m.data['oid'] ?? ''}');
    final kindOfOrder = orderKindOf(oidKind: '${m.data['oid_kind'] ?? ''}');
    if (kind == 'order') {
      // طلب جديد للمندوب → لوحة المندوب مباشرة
      nav.push(MaterialPageRoute(builder: (_) => const CourierDashboardScreen()));
    } else if (kind == 'order_update') {
      if (oid != null && oid > 0) {
        // نفس شاشة التتبع اللي بيوصلها من السلة/طلباتي — حسب نوع الطلب.
        openOrderTracking(nav.context, oid, kindOfOrder);
      } else {
        nav.push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage()));
      }
    } else if (kind == 'shop_update' || kind == 'product_update') {
      // تحديث طلب منتجات/محل → طلباتي
      nav.push(MaterialPageRoute(builder: (_) => const MyDeliveryOrdersPage()));
    }
  }

  static void _setupOpenListeners() {
    if (_listenersSet) return;
    _listenersSet = true;
    FirebaseMessaging.onMessageOpenedApp.listen(_openMessage);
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
