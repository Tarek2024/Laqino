import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../config.dart';
import 'push.dart';

/// إشعارات الأندرويد الحقيقية: نفس مشروع Firebase (laqino-e48cf) ونفس
/// الباكدج com.tarekmarket.app.admin اللي السيرفر بيبعت له.
class NativePushService implements PushService {
  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();
  StreamSubscription<RemoteMessage>? _onOpenSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  PushOpenHandler? _onOpen;

  @override
  Future<String?> start(PushOpenHandler onOpen) async {
    _onOpen = onOpen;
    try {
      await Firebase.initializeApp();
      await _initLocalNotifications();
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      _onOpenSub = FirebaseMessaging.onMessageOpenedApp.listen(_dispatch);
      _onMessageSub = FirebaseMessaging.onMessage.listen(_showForeground);
      final initial = await messaging.getInitialMessage();
      if (initial != null) _dispatch(initial);
      return await messaging.getToken();
    } catch (_) {
      // مفيش google-services.json في البناء أو الـplugin مش متاح: التطبيق يشتغل
      // عادي من غير push (الشاشات والجرس الداخلي شغالين).
      return null;
    }
  }

  Future<void> _initLocalNotifications() async {
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
    );
    await _local.initialize(settings);
    final android = _local.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        AppConfig.notificationChannelId,
        AppConfig.notificationChannelName,
        description: 'طلبات الدليفري والروشتات الجديدة',
        importance: Importance.high,
      ),
    );
  }

  void _dispatch(RemoteMessage message) {
    final kind = '${message.data['kind'] ?? ''}';
    final oid = message.data['oid'] == null ? null : '${message.data['oid']}';
    _onOpen?.call(kind, oid);
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    await _local.show(
      notification.hashCode,
      notification.title,
      notification.body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          AppConfig.notificationChannelId,
          AppConfig.notificationChannelName,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  @override
  Future<void> stop() async {
    await _onOpenSub?.cancel();
    await _onMessageSub?.cancel();
    _onOpenSub = null;
    _onMessageSub = null;
  }
}

PushService createPushService() => NativePushService();
