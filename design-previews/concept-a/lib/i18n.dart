import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'i18n_en.dart';
import 'package:laqino_api/laqino_api.dart' as api;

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
  /// مصدر واحد لتغيير اللغة: أي كتابة للغة بتظبط كمان لغة الطلبات (هيدر X-Lang)
  /// اللي السيرفر بيختار بيها اسم التخصص/المنطقة.
  void _setLang(AppLang l) {
    _lang = l;
    api.LaqinoApi.lang = l == AppLang.en ? 'en' : 'ar';
  }

  bool get isArabic => _lang == AppLang.ar;
  bool get dark => _dark;
  TextDirection get direction =>
      isArabic ? TextDirection.rtl : TextDirection.ltr;
  Locale get locale => Locale(isArabic ? 'ar' : 'en');
  String get langCode => isArabic ? 'ar' : 'en';

  /// لغة الجهاز: النظام إنجليزي = إنجليزي، وأي لغة تانية = عربي (العربي هو الأصل).
  static AppLang deviceLang() {
    try {
      final code = WidgetsBinding.instance.platformDispatcher.locale.languageCode.toLowerCase();
      return code == 'en' ? AppLang.en : AppLang.ar;
    } catch (_) {
      return AppLang.ar;
    }
  }

  /// مصدر واحد للغة، بيتحدد مرة عند الإقلاع:
  /// تفضيل الحساب المحفوظ على الجهاز → لغة الجهاز → عربي.
  /// بعد كده [LaqinoApi.lang] عمره ما يبقى null، فكل طلب بيطلع بهيدر X-Lang،
  /// حتى لو اللغة هي الافتراضية (10 ديسمبر 2026).
  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final l = p.getString(_kLang);
    // الترتيب (تصحيح 10 ديسمبر 2026): تفضيل محفوظ، وإلا لغة الجهاز، وإلا عربي.
    _setLang(l == 'en' ? AppLang.en : (l == 'ar' ? AppLang.ar : deviceLang()));
    // الأعلام المحفوظة من جلسة سابقة: كل قيمة ليها علم لوحدها، عشان فشل رفع
    // اللغة ما يتشالش بنجاح رفع الوضع (والعكس).
    _pendingLang = p.getBool(_kPendingLang) ?? false;
    _pendingTheme = p.getBool(_kPendingTheme) ?? false;
    // توافق مع النسخة اللي كان فيها علم واحد: معناه الاتنين لسه ما اترفعوش.
    if (p.getBool(_kPendingSyncOld) ?? false) {
      _pendingLang = true;
      _pendingTheme = true;
      try {
        await p.remove(_kPendingSyncOld);
      } catch (_) {}
    }
    _dark = p.getBool(_kDark) ?? false;
  }

  /// كتابة التفضيلات على الحساب (بيتظبط من live بعد الدخول). null = مش مسجل
  /// أو لسه ما دخلش، فالتغيير بيفضل محلي زي الأول.
  Future<void> Function(String lang, String theme)? onSync;

  Future<void> setLang(AppLang l) async {
    if (_lang == l) return;
    _setLang(l);
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLang, l == AppLang.en ? 'en' : 'ar');
    _sync(lang: true);
  }

  Future<void> setDark(bool v) async {
    if (_dark == v) return;
    _dark = v;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kDark, v);
    _sync(theme: true);
  }

  /// مزامنة الحساب في الخلفية: فشلها ما يرجّعش التغيير ولا بيوقف الواجهة
  /// (الحفظ المحلي تم خلاص).
  /// تعديل محلي لسه ما وصلش للسيرفر: بيفضل محلي، وبيرجع يتجرّب لوحده بعدين،
  /// وما بيسمحش لتفضيل الحساب القديم إنه يقلب لغة الواجهة عند الدخول الجاي.
  /// علم لكل قيمة لوحده: تغيير اللغة وتغيير الوضع بيتزامنوا مع الحساب
  /// في نفس الطلب، لكن نجاح واحد ما بيمسحش فشل التاني.
  bool _pendingLang = false;
  bool _pendingTheme = false;
  bool get hasPendingSync => _pendingLang || _pendingTheme;

  /// مفاتيح الأعلام على القرص: لو التطبيق اتقفل قبل ما الرفع ينجح، العلم لازم
  /// يفضل موجود بعد الفتح، وإلا التغيير المحلي بيتوه بصمت.
  static const _kPendingLang = 'prefs_pending_lang';
  static const _kPendingTheme = 'prefs_pending_theme';
  /// المفتاح القديم (علم واحد للاتنين) — بيتقرا مرة عند التحميل وبيتشال.
  static const _kPendingSyncOld = 'prefs_pending_sync';

  /// حفظ الأعلام على القرص best-effort: لو فشل، الذاكرة لسه صح في الجلسة دي.
  Future<void> _savePending() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (_pendingLang) {
        await p.setBool(_kPendingLang, true);
      } else {
        await p.remove(_kPendingLang);
      }
      if (_pendingTheme) {
        await p.setBool(_kPendingTheme, true);
      } else {
        await p.remove(_kPendingTheme);
      }
    } catch (_) {
      // القرص مش متاح: القيم في الذاكرة كفاية للجلسة الحالية.
    }
  }

  /// [lang]/[theme] = القيم اللي اتغيّرت فعلًا، فبتتعلم هي بس إنها محتاجة رفع.
  void _sync({bool lang = false, bool theme = false}) {
    final s = onSync;
    // مش مسجل دخول (أو لسه ما دخلش): التغيير يفضل محلي لحد ما يدخل.
    if (lang) _pendingLang = true;
    if (theme) _pendingTheme = true;
    _savePending();
    if (s == null) return;
    // بنقارن بالقيمة اللي اتبعتت فعلًا: لو المستخدم غيّر تاني في النص،
    // التغيير الجديد بيفضل معلّم إنه محتاج رفع.
    final sentLang = langCode;
    final sentTheme = _dark ? 'dark' : 'light';
    Future(() => s(sentLang, sentTheme)).then((_) {
      // الرفع نجح للقيمتين اللي اتبعتوا: بيتشال علم اللي قيمته الحالية هي
      // نفس اللي اترفعت. اللي اتغيّر في النص بيفضل معلّم.
      if (langCode == sentLang) _pendingLang = false;
      if ((_dark ? 'dark' : 'light') == sentTheme) _pendingTheme = false;
      _savePending();
    }).catchError((_) {
      // فشل الرفع: القيم اللي كانت مطلوبة تفضل معلّمة ومحلية.
      if (lang) _pendingLang = true;
      if (theme) _pendingTheme = true;
      _savePending();
    });
  }

  /// إعادة محاولة رفع التغيير المحلي اللي فشل (بتتنادى عند الدخول وعند فتح
  /// التطبيق). لازم تتنادى بعد ما [onSync] يتوصّل، وإلا بترجع من غير رفع.
  Future<void> retryPendingSync() async {
    if (!hasPendingSync) return;
    if (onSync == null) return;
    _sync(lang: _pendingLang, theme: _pendingTheme);
  }

  /// تطبيق تفضيلات الحساب عند الدخول (main: GET /api/me/prefs): بتتكتب محليًا
  /// وبتتطبق فورًا، وما بترجعش تتبعت للسيرفر تاني. null = الحقل مش محفوظ،
  /// فالمحلي بيفضل زي ما هو.
  Future<void> applyRemote({String? lang, String? theme}) async {
    // تعديل محلي لسه ما اترفعش = هو الأحدث، فبنحاول نرفعه. القيمة اللي ليها
    // تعديل معلّق بتفضل زي ما هي، والقيمة التانية بتتطبّق من السيرفر (قبل كده
    // كان أي تعديل معلّق بيمنع تطبيق التفضيلين كلهم).
    if (hasPendingSync) { await retryPendingSync(); }
    var changed = false;
    if (!_pendingLang) {
      if (lang == 'en' && _lang != AppLang.en) {
        _setLang(AppLang.en);
        changed = true;
      } else if (lang == 'ar' && _lang != AppLang.ar) {
        _setLang(AppLang.ar);
        changed = true;
      }
    }
    if (!_pendingTheme && theme != null) {
      final d = theme == 'dark';
      if (d != _dark) {
        _dark = d;
        changed = true;
      }
    }
    if (!changed) return;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLang, _lang == AppLang.en ? 'en' : 'ar');
    await p.setBool(_kDark, _dark);
  }

  /// للاختبارات: نرجع الحالة الافتراضية من غير لمس التخزين.
  void resetForTest({AppLang lang = AppLang.ar, bool dark = false}) {
    _setLang(lang);
    _dark = dark;
    _pendingLang = false;
    _pendingTheme = false;
  }
}

/// ترجمة نص عربي للإنجليزي. لو النص مش في القاموس بيرجع زي ما هو
/// (عشان أسماء المنتجات والصيدليات والداتا الجاية من السيرفر تفضل زي ما هي).
/// نطاق اللغة: InheritedNotifier فوق MaterialApp.
///
/// أي widget بيقرا منه بـ[of] بيتسجل كـdependent عند الـInheritedWidget، فتغيير
/// اللغة بيوصل له في نفس اللحظة — حتى لو الشاشة مفتوحة كـroute أو الـwidget
/// const ومش بيتبني من جديد مع الشجرة. من غير أي listener يدوي ولا setState
/// على الجذر.
class AppLangScope extends InheritedNotifier<AppSettings> {
  const AppLangScope({
    super.key,
    required AppSettings settings,
    required super.child,
  }) : super(notifier: settings);

  /// اللغة الحالية + تسجيل dependency (بتتنادى جوه build).
  static AppLang? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppLangScope>()?.notifier?.lang;

  /// اللغة الحالية بدون تسجيل dependency (للاستخدام بره build).
  static AppLang? peek(BuildContext context) => context
      .getInheritedWidgetOfExactType<AppLangScope>()
      ?.notifier
      ?.lang;
}

String tr(String ar) {
  if (AppSettings.instance.isArabic) return ar;
  return enStrings[ar] ?? ar;
}

/// فاصل القوائم: «، » في العربي و", " في الإنجليزي.
String sep() => AppSettings.instance.isArabic ? '، ' : ', ';

/// نص السيرفر جوّه reasons في /api/courier/status لما آخر نبضة من التطبيق قديمة.
/// مش نص واجهة (السيرفر هو اللي بيبعته بالعربي) — بنقارن بيه عشان نمسح التحذير
/// أول ما النبضة ترجع تنجح. أي تعديل لنص السيرفر لازم يتعدل هنا معاه.
const String staleConnectionReason = 'لا توجد إشارة اتصال حديثة من التطبيق';

/// ضم عناصر قائمة بالفاصل الصح للغة الحالية.
String joinList(Iterable<Object?> items) => items.join(sep());

/// رسالة خطأ عامة للسيرفر: في الإنجليزي منعرضش نص السيرفر العربي، بنقول رسالة
/// عامة مترجمة بدل ما العربي يتسرّب لواجهة إنجليزية. وفي العربي نفس القاعدة:
/// نص السيرفر (String) يعدّي زي ما هو، وأي استثناء تقني (SocketException /
/// ClientException / TimeoutException) بياخد fallback المكلّم. قبل كده كان
/// بيرجّع '$e' فالسطر الخام كان بيظهر للعميل:
/// «ClientException with SocketException: Connection refused ... uri=...».
String apiErrorText(Object e, {String fallback = 'حصل خطأ، جرّب تاني'}) {
  if (e is api.ApiError) {
    // رسالة عامة من طبقة الـAPI ("خطأ 400") مش مفتاح قاموس، فكانت بتطلع
    // عربي في وضع en على أي خطأ سيرفر من غير رسالة. بنترجمها بـplaceholder.
    if (e.status != 0 && RegExp(r'^خطأ \d+$').hasMatch(e.message)) {
      return trArgs('خطأ {0}', ['${e.status}']);
    }
    return e.message; // متترجم بالكود جوّه ApiError
  }
  if (AppSettings.instance.isArabic) return e is String ? e : fallback;
  return tr(fallback);
}

/// أكواد الأخطاء الثابتة من السيرفر → نص إنجليزي حقيقي.
/// العربي بيفضل شايف نص السيرفر، والكود المجهول بيرجع الرسالة العامة.
const Map<String, String> enErrorCodes = {
  'bad_request': 'Some of the details are not valid. Check them and try again.',
  'unauthorized': 'Your session expired. Please sign in again.',
  'insufficient_balance': 'Your balance is not enough for this.',
  'forbidden': 'You do not have permission to do this.',
  'OUT_OF_REGION': "This item isn't in your area.",  // صفحات دكتور/معمل/صيدلية/إعلان برّه نطاق الطالب
  'not_found': 'We could not find that. It may have been removed.',
  'method_not_allowed': 'This action is not supported here.',
  'conflict': 'That conflicts with the current state. Refresh and try again.',
  'payload_too_large': 'That file or request is too large.',
  'unsupported_media': 'That file type is not supported.',
  'invalid': 'Some of the values are not valid. Check them and try again.',
  'rate_limited': 'Too many attempts. Wait a moment and try again.',
  'server_error': 'Something went wrong on our side. Try again.',
  'unavailable': 'The service is unavailable right now. Try again shortly.',
  'REGION_INACTIVE':
      'This area is not available yet. Choose another area to continue.',
  'REGION_FEE_MISSING': 'Delivery is not priced in your area yet.',
  'REGION_UNRESOLVED': 'We could not work out your area.',
  // حماية منطقة السلة (8 ديسمبر 2026): الأكواد دي جاية من cart.py عبر
  // core/helpers.py، وقبل كده كانت بتقع على الرسالة العامة في الإنجليزي.
  'CART_SHOP_OUT_OF_REGION':
      'This shop is in a different area. You can only add items from shops in your own area.',
  'CART_REGION_CLOSED':
      'Your area is closed or no longer available. Choose your area from your account first.',
  'CART_NO_REGION':
      'No area is set for your account. Choose your area first, then add to the cart.',
  'CART_OLD_REGION':
      "Your cart has items from a different area (your area changed). We won't empty it: clear the cart or switch back to your old area.",
};

/// أنواع إشعارات البوش (kind) → عنوان إنجليزي. العربي بياخد نص السيرفر.
const Map<String, String> enNotifKinds = {
  'order': 'New delivery order',
  'order_update': 'Your order was updated',
  'shop': 'New order for your shop',
  'shop_update': 'Your shop order was updated',
  'product': 'New product order',
  'product_update': 'Your product order was updated',
  'medical': 'Medical update',
  'inquiry': 'New medicine inquiry',
  'market': 'Listing update',
  'chat': 'New message',
};

/// عنوان الإشعار بالإنجليزي حسب النوع. فاضي = سيب نص السيرفر (عربي).
String notifKindText(String kind) {
  if (AppSettings.instance.isArabic) return '';
  return enNotifKinds[kind] ?? '';
}

/// تركيب مترجم الأخطاء على ApiError: بيتنده مرة واحدة في main.
void installApiErrorLocalizer() {
  api.ApiError.localizer = (status, code, ar) {
    if (AppSettings.instance.isArabic) return ar;
    return enErrorCodes[code ?? ''] ?? tr('حصل خطأ، جرّب تاني');
  };
}

/// اسم كيان من رد السيرفر: name_en الأول في الإنجليزي (السيرفر بيبعته لما يكون مسجَّل)،
/// وبعده name ثم name_ar — فلو مفيش اسم إنجليزي بنقع على العربي ومش بنعرض فراغ.
/// وفي العربي name_ar الأول لو موجود عشان مانعرضش إنجليزي في واجهة عربية.
String entityName(dynamic m) {
  if (m is! Map) return '';
  final order = AppSettings.instance.isArabic
      ? const ['name_ar', 'name', 'name_en']
      : const ['name_en', 'name', 'name_ar'];
  for (final k in order) {
    final v = m[k];
    if (v is String && v.trim().isNotEmpty) return v;
  }
  return '';
}

/// عنوان كيان (منتج أو إعلان) من رد السيرفر: title_en في الإنجليزي لو السيرفر بعته،
/// وإلا title زي ما هو. مفيش عنوان فاضي.
String entityTitle(dynamic m) {
  if (m is! Map) return '';
  if (!AppSettings.instance.isArabic) {
    final en = m['title_en'];
    if (en is String && en.trim().isNotEmpty) return en;
  }
  final t = m['title'];
  return t is String ? t : '';
}

/// حروف RTL (عربي/عبري) — بتحدد اتجاه النص.
final RegExp _rtlChars = RegExp(r'[\u0590-\u05FF\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]');
bool _hasRtl(String s) => _rtlChars.hasMatch(s);

/// نسخة للاستخدام مع نصوص فيها متغيرات: `trArgs('مرحبا {0}', ['محمد'])`.
///
/// الوسيط اللي اتجاهه مختلف عن اتجاه الجملة بيتلف بـ FSI (U+2068) و PDI (U+2069):
/// من غير العزل، bidi بيعرض المقطع العربي كوحدة RTL جوه جملة إنجليزي فيقلب
/// ترتيبه («first الحجم Choose»). العزل بيحل الحالة في كل الاستخدامات (٣٢٥ موضع)
/// وبيخلّي النص العربي زي ما هو بالحرف لما الاتجاهين يبقوا واحد.
String trArgs(String ar, List<Object?> args) {
  final template = tr(ar);
  final tplRtl = _hasRtl(template);
  var out = template;
  for (var i = 0; i < args.length; i++) {
    // نص ثابت عربي ماشي كمتغير (حالة، وحدة، «صورة/صور»...) بيتترجم كمان؛
    // أي نص تاني (اسم من السيرفر مثلًا) مالوش مفتاح فبيفضل زي ما هو.
    final a = args[i];
    final v = a is String ? tr(a) : '$a';
    // العزل لما الجملة إنجليزي والوسيط عربي بس: ده الحالة اللي bidi بيقلب فيها الترتيب.
    // العربي بيفضل زي ما هو بالحرف (وسيط لاتيني جوه جملة عربي بيرندر صح أصلاً).
    final iso = (!tplRtl && v.isNotEmpty && _hasRtl(v)) ? '\u2068$v\u2069' : v;
    out = out.replaceAll('{$i}', iso);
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

/// اختيار اسم من خريطة جاية من السيرفر وقت الرسم (قرار لاقينو 10 ديسمبر 2026):
/// يفضّل `base_ar` / `base_en` حسب لغة الواجهة، ويرجع الحقل القديم `base`
/// لو الحقلين مش موجودين — فالردود القديمة تفضل شغالة زي ما هي.
String pickName(Map m, String base) {
  final ar = (m['${base}_ar'] ?? '').toString().trim();
  final en = (m['${base}_en'] ?? '').toString().trim();
  final en2 = !AppSettings.instance.isArabic;
  if (en2 && en.isNotEmpty) return en;
  if (!en2 && ar.isNotEmpty) return ar;
  final old = (m[base] ?? '').toString().trim();
  if (old.isNotEmpty) return old;
  return ar.isNotEmpty ? ar : en;
}
