import 'push.dart';

/// نسخة الويب (تُستخدم لمعاينة الشاشات في المتصفح فقط): مفيش push.
class NoopPushService implements PushService {
  @override
  Future<String?> start(PushOpenHandler onOpen) async => null;

  @override
  Future<void> stop() async {}
}

PushService createPushService() => NoopPushService();
