import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n_en.dart';

/// لغة التطبيق.
enum AppLang { ar, en }

/// إعدادات اللغة والوضع (فاتح/غامق).
///
/// بتتحفظ في SharedPreferences وبتتحمّل قبل `runApp` عشان أول فريم يطلع
/// باللغة والوضع الصح من غير أي وميض أو قلب للاتجاه.
class AppSettings extends ChangeNotifier {
  static final AppSettings instance = AppSettings._();
  AppSettings._();

  static const _kLang = 'app_lang';
  static const _kDark = 'app_dark';

  AppLang _lang = AppLang.ar;
  bool _dark = false;

  AppLang get lang => _lang;
  bool get isArabic => _lang == AppLang.ar;
  bool get dark => _dark;
  TextDirection get direction =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;
  Locale get locale => Locale(isArabic ? 'ar' : 'en');
  String get langCode => isArabic ? 'ar' : 'en';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getString(_kLang);
    if (l == 'en') _lang = AppLang.en;
    if (l == 'ar') _lang = AppLang.ar;
    _dark = p.getBool(_kDark) ?? false;
  }

  Future<void> setLang(AppLang l) async {
    if (_lang == l) return;
    _lang = l;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLang, l == AppLang.en ? 'en' : 'ar');
  }

  Future<void> setDark(bool v) async {
    if (_dark == v) return;
    _dark = v;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kDark, v);
  }

  /// للاختبارات: نرجع الحالة الافتراضية من غير لمس التخزين.
  void resetForTest({AppLang lang = AppLang.ar, bool dark = false}) {
    _lang = lang;
    _dark = dark;
  }
}

/// ترجمة نص عربي للإنجليزي. لو النص مش في القاموس بيرجع زي ما هو
/// (عشان أسماء المنتجات والصيدليات والداتا الجاية من السيرفر تفضل زي ما هي).
String tr(String ar) {
  if (AppSettings.instance.isArabic) return ar;
  return enStrings[ar] ?? ar;
}

/// فاصل القوائم: «، » في العربي و", " في الإنجليزي.
String sep() => AppSettings.instance.isArabic ? '، ' : ', ';

/// ضم عناصر قائمة بالفاصل الصح للغة الحالية.
String joinList(Iterable<Object?> items) => items.join(sep());

/// رسالة خطأ عامة للسيرفر: في الإنجليزي منعرضش نص السيرفر العربي، بنقول رسالة
/// عامة مترجمة بدل ما العربي يتسرّب لواجهة إنجليزية.
String apiErrorText(Object e, {String fallback = 'حصل خطأ، جرّب تاني'}) {
  if (AppSettings.instance.isArabic) {
    return e is String ? e : '$e';
  }
  var code = '';
  try {
    final c = (e as dynamic).status;
    if (c is int && c > 0) code = ' ($c)';
  } catch (_) {}
  return '${tr(fallback)}$code';
}

/// نسخة للاستخدام مع نصوص فيها متغيرات: `trArgs('مرحبا {0}', ['محمد'])`.
String trArgs(String ar, List<Object?> args) {
  var out = tr(ar);
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', '${args[i]}');
  }
  return out;
}

/// لاحقة السعر: " ج" في العربي و " EGP" في الإنجليزي.
String moneySuffix() => AppSettings.instance.isArabic ? ' ج' : ' EGP';

/// تنسيق الأرقام: أرقام لاتينية زي هوية التطبيق، مع فواصل الآلاف.
/// (في العربي والإنجليزي الاتنين — عشان الأسعار وأرقام الطلبات تبان واحدة.)
String fmtNum(num v) {
  final s = v.toStringAsFixed(v is int || v == v.roundToDouble() ? 0 : 2);
  final parts = s.split('.');
  final intPart = parts[0].replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
  return parts.length > 1 ? '$intPart.${parts[1]}' : intPart;
}
