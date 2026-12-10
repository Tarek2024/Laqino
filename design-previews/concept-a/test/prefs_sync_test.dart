// اللغة والوضع الداكن بيتزامنوا مع الحساب (main: GET/POST /api/me/prefs):
// بتتقرا عند الدخول، وبتتكتب عند أي تغيير، والحفظ المحلي زي ما هو.
//   flutter test test/prefs_sync_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';

class FakePrefsApi extends api.LaqinoApi {
  FakePrefsApi() : super(base: 'http://127.0.0.1:9');
  Map remote = {'lang': 'en', 'theme': 'dark'};
  final saves = <Map<String, String>>[];

  @override
  Future<Map> accountPrefs() async => remote;

  @override
  Future<Map> saveAccountPrefs({String? lang, String? theme}) async {
    saves.add(<String, String>{
      if (lang != null) 'lang': lang,
      if (theme != null) 'theme': theme,
    });
    remote = {...remote, ...saves.last};
    return {'ok': true, ...remote};
  }
}

Future<void> flush() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakePrefsApi f;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSettings.instance.resetForTest();
    AppSettings.instance.onSync = null;
    f = FakePrefsApi();
    live.client = f;
    // الجلسة الحقيقية دايمًا معاها توكن: live بيحط client.token قبل active =
    // true في استرجاع الجلسة وبعد الدخول. والرمي جوه onSync مقصود عشان
    // التغيير ما يتبلّعش لو مفيش جلسة (i18n بيسيبه معلّم للرفع بعدين).
    f.token = 'test-token';
    live.active = true;
  });

  test('الدخول: تفضيلات الحساب بتتقرا وبتتطبق محليًا', () async {
    await live.syncPrefsFromAccount();
    await flush();

    expect(AppSettings.instance.langCode, 'en', reason: 'لغة الحساب اتطبقت');
    expect(AppSettings.instance.dark, isTrue, reason: 'الوضع الداكن اتطبق');
    expect(f.saves, isEmpty, reason: 'القراءة ما بترجعش تكتب على السيرفر');
    final p = await SharedPreferences.getInstance();
    expect(p.getString('app_lang'), 'en', reason: 'الحفظ المحلي زي ما هو');
  });

  test('التغيير: بيتكتب على الحساب مع الحفظ المحلي', () async {
    await live.syncPrefsFromAccount();
    await flush();

    await AppSettings.instance.setLang(AppLang.ar);
    await flush();
    expect(f.saves, isNotEmpty, reason: 'POST /api/me/prefs عند تغيير اللغة');
    expect(f.saves.last['lang'], 'ar');
    expect(f.saves.last['theme'], 'dark');

    await AppSettings.instance.setDark(false);
    await flush();
    expect(f.saves.last['theme'], 'light');
    final p = await SharedPreferences.getInstance();
    expect(p.getString('app_lang'), 'ar');
    expect(p.getBool('app_dark'), isFalse);
  });

  test('مفيش حساب (خروج): التغيير بيفضل محلي من غير كتابة', () async {
    live.active = false;
    AppSettings.instance.onSync = null;
    await AppSettings.instance.setDark(true);
    await flush();
    expect(f.saves, isEmpty);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('app_dark'), isTrue);
  });
}
