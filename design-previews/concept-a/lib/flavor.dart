import 'package:flutter/services.dart';

/// نسخة التطبيق: preview (com.tarekmarket.preview) ولا app (com.tarekmarket.app).
///
/// الـflavor بيتقرأ من الـapplicationId الحقيقي اللي أندرويد بيرجّعه
/// (MainActivity على نفس القناة بتاعة الإشعارات). لو القناة مش متاحة بنتعامل
/// مع التطبيق كنسخة تجربة — الأمان أهم من التحذير اللي ممكن يظهر غلط.
class AppFlavor {
  static const _channel = MethodChannel('laqino/notifications');
  static String? _appId;
  static bool _loaded = false;

  static String? get appId => _appId;

  /// عارفين إن دي نسخة تجربة.
  static bool get isPreviewKnown =>
      _appId != null && _appId!.endsWith('.preview');

  /// نسخة تجربة، أو مش عارفين: نتعامل بحرص.
  static bool get isPreviewOrUnknown =>
      _appId == null || _appId!.endsWith('.preview');

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _appId = await _channel.invokeMethod<String>('appId');
    } catch (_) {}
  }

  /// للاختبارات: تحديد النسخة من غير القناة.
  static void debugSet(String? id) {
    _appId = id;
    _loaded = true;
  }

  /// سيرفرات الإنتاج — نسخة التجربة ممنوعة تتوجّه ليها عشان ما تتسجلش
  /// توكنات ومستخدمين تجريبيين على قاعدة الإنتاج.
  static const productionHosts = {'laqino.tech', 'www.laqino.tech'};

  static bool isProductionUrl(String url) {
    var u = url.trim();
    if (u.isEmpty) return false;
    if (!u.startsWith('http')) u = 'https://$u';
    try {
      final host = Uri.parse(u).host.toLowerCase();
      if (host.isEmpty) return false;
      return productionHosts.contains(host);
    } catch (_) {
      return false;
    }
  }
}
