// مصدر واحد للغة في التطبيق (10 ديسمبر 2026):
//   تفضيل الحساب المحفوظ على الجهاز → عربي. التطبيق ما بيتبعش لغة الجهاز
//   (قرار لاقينو 10 ديسمبر 2026)، فجهاز إنجليزي من غير تفضيل بيفتح عربي.
// بيتحدد مرة عند الإقلاع، وبعد كده LaqinoApi.lang عمره ما يبقى null،
// فكل طلب بيطلع بهيدر X-Lang حتى لو اللغة هي الافتراضية.
// flutter test test/lang_resolution_test.dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:laqino_api/laqino_api.dart' as api;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppSettings.instance.resetForTest();
    AppSettings.instance.onSync = null;
    api.LaqinoApi.lang = null;
  });

  testWidgets('تفضيل الحساب المحفوظ (إنجليزي) بيكسب لغة الجهاز العربي', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('ar', 'EG');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({'app_lang': 'en'});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.en);
    expect(api.LaqinoApi.lang, 'en');
  });

  testWidgets('تفضيل الحساب المحفوظ (عربي) بيكسب جهاز إنجليزي', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.ar);
    expect(api.LaqinoApi.lang, 'ar');
  });

  // قرار لاقينو 10 ديسمبر 2026: لا يتبع لغة الجهاز. الجهاز الإنجليزي من غير
  // تفضيل محفوظ لازم يفتح عربي، والهيدر يطلع 'ar' برضه.
  testWidgets('مفيش تفضيل + جهاز إنجليزي = عربي (مش بيتبع الجهاز)', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.ar, reason: 'لغة الجهاز ما تتنداش في مسار الإقلاع');
    expect(api.LaqinoApi.lang, 'ar', reason: 'الهيدر لازم يتبعت حتى لو اللغة هي الافتراضية');
  });

  testWidgets('جهاز إنجليزي + تفضيل عربي محفوظ = عربي', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.ar);
  });

  testWidgets('مفيش تفضيل + جهاز عربي = عربي', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('ar', 'EG');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.ar);
    expect(api.LaqinoApi.lang, 'ar');
  });

  testWidgets('مفيش تفضيل + جهاز بلغة تالتة (فرنسي) = عربي', (tester) async {
    tester.platformDispatcher.localeTestValue = const Locale('fr', 'FR');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.load();
    expect(AppSettings.instance.lang, AppLang.ar);
    expect(api.LaqinoApi.lang, 'ar');
  });

  testWidgets('بعد الإقلاع الهيدر مش null في أي حالة من التلاتة', (tester) async {
    for (final setup in <Map<String, String>>[{}, {'app_lang': 'ar'}, {'app_lang': 'en'}]) {
      SharedPreferences.setMockInitialValues(setup);
      AppSettings.instance.resetForTest();
      api.LaqinoApi.lang = null;
      await AppSettings.instance.load();
      expect(api.LaqinoApi.lang, isNotNull, reason: 'إعداد: $setup');
      expect(['ar', 'en'], contains(api.LaqinoApi.lang));
    }
  });
}
