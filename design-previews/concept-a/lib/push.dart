import 'package:flutter/foundation.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// إشعارات FCM. آمنة: لو الـ build من غير google-services.json (أو السيرفر
/// مش مفعّل FCM) التطبيق يكمل عادي من غير إشعارات.
class Push {
  static bool _ready = false;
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
