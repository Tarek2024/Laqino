import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:laqino_api/laqino_api.dart' as api;

/// إشعارات FCM. آمنة: لو الـ build من غير google-services.json (أو السيرفر
/// مش مفعّل FCM) التطبيق يكمل عادي من غير إشعارات.
class Push {
  static bool _ready = false;
  static String? _token;

  static Future<bool> _init() async {
    if (_ready) return true;
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (_) {}
    return _ready;
  }

  /// بعد تسجيل الدخول: اطلب الإذن واسجّل توكن الجهاز على السيرفر.
  static Future<void> register(api.LaqinoApi client) async {
    try {
      if (!await _init()) return;
      final m = FirebaseMessaging.instance;
      await m.requestPermission();
      final t = await m.getToken();
      if (t == null) return;
      _token = t;
      await client.fcmRegister(t);
      m.onTokenRefresh.listen((n) {
        _token = n;
        client.fcmRegister(n).catchError((_) {});
      });
    } catch (_) {}
  }

  static Future<void> unregister(api.LaqinoApi client) async {
    try {
      final t = _token;
      if (t != null) await client.fcmUnregister(t);
    } catch (_) {}
  }
}
