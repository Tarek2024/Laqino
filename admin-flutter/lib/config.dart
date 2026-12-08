/// إعدادات التطبيق الثابتة.
///
/// [apiBase] بيتبني وقت البناء: الافتراضي الإنتاج، وأي بناء تاني بيحدد
/// `--dart-define=API_BASE=...` (سيرفر اختبار مثلًا).
class AppConfig {
  const AppConfig._();

  static const String apiBase = String.fromEnvironment(
    'API_BASE',
    defaultValue: 'https://laqino.tech',
  );

  static const String appName = 'إدارة لاقينو';

  /// أدوار لوحة الإدارة. أي دور تاني (customer / courier / provider) بيترفض،
  /// ومفيش أي مسار في التطبيق بيوديه لواجهة المستخدم.
  static const Set<String> adminRoles = {'admin', 'staff'};

  static bool isAdminRole(String? role) => role != null && adminRoles.contains(role);

  /// قناة الإشعارات اللي السيرفر بيبعت عليها (`channel_id` في fcm.build_message).
  static const String notificationChannelId = 'laqino_alerts';
  static const String notificationChannelName = 'تنبيهات الإدارة';
}
