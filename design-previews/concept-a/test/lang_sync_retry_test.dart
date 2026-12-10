// حفظ تفضيل اللغة مايفشلش بصمت (10 ديسمبر 2026):
//   - لو رفع التفضيل للسيرفر فشل، التغيير يفضل محلي وبيرجع يتجرّب.
//   - تفضيل الحساب القديم مايقلبش لغة الواجهة عند الدخول الجاي طالما فيه تغيير محلي لسه ما اترفعش.
// flutter test test/lang_sync_retry_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    AppSettings.instance.onSync = null;
    AppSettings.instance.resetForTest();
  });

  test('رفع التفضيل فشل: التغيير يفضل محلي ويتسجل إنه معلّق', () async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    var calls = 0;
    AppSettings.instance.onSync = (lang, theme) async { calls++; throw Exception('شبكة مقطوعة'); };
    await AppSettings.instance.setLang(AppLang.en);
    await _settle();
    expect(calls, 1);
    expect(AppSettings.instance.lang, AppLang.en, reason: 'الواجهة تفضل على اختيار المستخدم');
    expect(AppSettings.instance.hasPendingSync, isTrue);
  });

  test('إعادة المحاولة بعد ما الشبكة ترجع', () async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    var calls = 0;
    var fail = true;
    final sent = <String>[];
    AppSettings.instance.onSync = (lang, theme) async { calls++; if (fail) throw Exception('x'); sent.add(lang); };
    await AppSettings.instance.setLang(AppLang.en);
    await _settle();
    expect(AppSettings.instance.hasPendingSync, isTrue);
    fail = false;
    await AppSettings.instance.retryPendingSync();
    await _settle();
    expect(calls, 2);
    expect(sent, ['en'], reason: 'اللي اترفع هو الاختيار المحلي مش القديم');
    expect(AppSettings.instance.hasPendingSync, isFalse);
  });

  test('تفضيل الحساب القديم مايقلبش اللغة لما يكون فيه تغيير محلي معلّق', () async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    AppSettings.instance.onSync = (lang, theme) async { throw Exception('x'); };
    await AppSettings.instance.setLang(AppLang.en);
    await _settle();
    expect(AppSettings.instance.hasPendingSync, isTrue);
    // السيرفر لسه شايف عربي قديم — مايصحّش يقلب شاشة المستخدم
    await AppSettings.instance.applyRemote(lang: 'ar', theme: null);
    await _settle();
    expect(AppSettings.instance.lang, AppLang.en);
  });

  test('من غير تغيير معلّق: تفضيل الحساب بيتطبق عادي', () async {
    SharedPreferences.setMockInitialValues({'app_lang': 'ar'});
    await AppSettings.instance.load();
    await AppSettings.instance.applyRemote(lang: 'en', theme: null);
    expect(AppSettings.instance.lang, AppLang.en);
  });
}
