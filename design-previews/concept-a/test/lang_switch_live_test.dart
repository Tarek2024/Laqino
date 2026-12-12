import 'dart:io';
// تحويل اللغة وقت التشغيل (12 ديسمبر 2026):
//  1) الشاشة المفتوحة كـroute بتتقلب فورًا — مش لازم تتقفل وتتفتح.
//  2) widget ثابت (const) شايل نص عربي بيتقلب هو كمان.
//  3) كل النصوص اللي كانت بتسرّب عربي ليها ترجمة في القاموس.
//  4) رسالة «خطأ 400» العامة بتتترجم.
//  5) لابلات التابس بتتقلب بعد ما شيلنا setState على الجذر (توفير 87ms).
//   flutter test test/lang_switch_live_test.dart
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';
import 'package:concept_a/screens/circle/trust_points.dart';
import 'package:concept_a/main.dart' as app_main;

final _ar = RegExp(r'[\u0600-\u06FF]');
// «لاقينو» شعار/اسم علامة: بيفضل عربي في اللغتين بقرار المالك.
const _brand = 'لاقينو';

List<String> arabicTexts(WidgetTester t) {
  final out = <String>[];
  // النص المرسوم فعلاً = m.Text جوه ui.Text (data بتاعة الـwrapper هي المدخل العربي)
  for (final w in t.widgetList<m.Text>(find.byType(m.Text))) {
    final s = w.data ?? w.textSpan?.toPlainText() ?? '';
    if (_ar.hasMatch(s) && !s.contains(_brand)) out.add(s);
  }
  return out.toSet().toList();
}

class _Fake extends api.LaqinoApi {
  _Fake() : super(base: 'http://127.0.0.1:9');
  @override
  Future<Map> me() async => {'id': 5, 'name': 'Test', 'role': 'customer', 'region_id': 7};
  @override
  Future<List<api.Shop>> shops({int? typeId, String? q, int? regionId}) async => const [];
  @override
  Future<List> shopTypes() async => const [];
}

/// نفس بنية التطبيق: MaterialApp + AppSettingsScope + Directionality + route.
Widget app(Widget home) => AppLangScope(
      settings: AppSettings.instance,
      child: AnimatedBuilder(
      animation: AppSettings.instance,
      builder: (context, _) => MaterialApp(
        locale: AppSettings.instance.locale,
        theme: AppTheme.build(lightPalette),
        builder: (context, child) => Directionality(
            textDirection: AppSettings.instance.direction, child: child!),
        home: home,
      ),
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    api.LaqinoApi.lang = 'ar';
    live.client = _Fake();
    live.active = true;
    live.activeRegion = const Region(7, 'الجيزة', level: 1);
    live.gpsRegionTried = true;
  });

  testWidgets('شاشة مفتوحة كـroute بتتقلب مع اللغة من غير ما تتقفل', (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const _RouteHost()));
    await t.tap(find.text('افتح الشاشة'));
    await t.pumpAndSettle();
    expect(arabicTexts(t), isNotEmpty, reason: 'الشاشة عربي في وضع ar');
    await AppSettings.instance.setLang(AppLang.en);
    await t.pumpAndSettle();
    expect(arabicTexts(t), isEmpty,
        reason: 'الشاشة المفتوحة لازم تتقلب من غير إغلاق وفتح');
  });

  testWidgets('widget ثابت (const) شايل نص عربي بيتقلب', (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(const Scaffold(body: Center(child: _ConstArabic()))));
    expect(find.text('دكاترة'), findsOneWidget);
    await AppSettings.instance.setLang(AppLang.en);
    await t.pumpAndSettle();
    expect(find.text('دكاترة'), findsNothing, reason: 'النص العربي اختفى');
    expect(find.text('Doctors'), findsOneWidget, reason: 'وبقى إنجليزي');
  });

  test('كل النصوص اللي كانت بتسرّب ليها ترجمة في القاموس', () {
    const leaked = [
      'مش عارفين نفتح الصور — اسمح للتطبيق بالصور وجرّب تاني',
      'الصورة اترفعت',
      'منطقتك لسه بتتجمع — القبول بيفتح لما المنطقة تتفعّل.',
      'مستندات الهوية للطلب ده',
      'التوثيق محتاج إعادة رفع — الصور دي هتتربط بالطلب نفسه.',
      'تعذّر تحديث حالة الصيدلية، حاول تاني',
      'مش عارفين نفتح صور الموبايل — اسمح للتطبيق بالصور وجرّب تاني',
      'مش عارفين نقرا الصورة دي — جرّب صورة تانية',
      'الصورة اترفعت بس السيرفر ماسجلهاش — جرّب تاني',
      'قيمة الطلب: ',
      'الأجرة: ',
      ' • محجوز لطلبات جارية: {0} ج',
      ' ({0} طلبات)',
      ' — إجمالي المؤكد {0} ج',
      'لسه ماعملتش طلبات في الدايرة',
      'الإعدادات اتحفظت',
      'إبلاغاتي',
      'ما بلّغتش عن حاجة لسه.',
      'جار',
    ];
    AppSettings.instance.resetForTest(lang: AppLang.en);
    for (final s in leaked) {
      expect(tr(s), isNot(s), reason: 'نص بدون ترجمة: $s');
      expect(_ar.hasMatch(tr(s)), isFalse, reason: 'الترجمة نفسها فيها عربي: $s');
    }
  });

  test('رسالة «خطأ 400» العامة بتتترجم في وضع en', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    final txt = apiErrorText(api.ApiError(400, 'خطأ 400', null));
    expect(_ar.hasMatch(txt), isFalse, reason: 'مفيش عربي: $txt');
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    expect(apiErrorText(api.ApiError(400, 'خطأ 400', null)), 'خطأ 400');
  });

  test('مفيش نص عربي خام في خصائص نصوص Flutter (tooltip/hintText/labelText)', () {
    const keys = [
      'labelText', 'hintText', 'tooltip', 'helperText', 'errorText',
      'semanticLabel', 'counterText', 'prefixText', 'suffixText',
    ];
    final ar = RegExp(r'[\u0600-\u06FF]');
    final bad = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (!ar.hasMatch(line)) continue;
        for (final k in keys) {
          if (!line.contains('$k:')) continue;
          if (line.contains('tr(') || line.contains('trArgs(')) continue;
          bad.add('${f.path}:${i + 1} [$k] ${line.trim()}');
        }
      }
    }
    expect(bad, isEmpty, reason: 'نصوص عربية خام:\n${bad.join('\n')}');
  });

  test('النص المركّب «جار • لقبك الحالي» بيتقلب كله', () {
    AppSettings.instance.resetForTest(lang: AppLang.en);
    // الشكل القديم: النص المركّب كمفتاح واحد — مش في القاموس، فبيسرّب عربي.
    expect(_ar.hasMatch(tr('جار • لقبك الحالي')), isTrue,
        reason: 'الشكل القديم بيسرّب عربي (وده اللي بنصلحه)');
    // الشكل الجديد من الكود الفعلي: كل جزء بيتترجم لوحده قبل التركيب.
    final fixed = trustTitleLabel('جار', true);
    expect(_ar.hasMatch(fixed), isFalse, reason: 'المركّب الجديد: $fixed');
    expect(fixed, contains('•'), reason: 'الفاصل لسه موجود');
  });

  testWidgets('لابلات التابس بتتقلب مع اللغة (بعد شيل setState على الجذر)',
      (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    await t.pumpWidget(app(m.Scaffold(
      bottomNavigationBar: app_main.AppBottomNav(
        selectedIndex: 0,
        onSelect: (_) {},
      ),
    )));
    String label() =>
        (t.widget<NavigationBar>(find.byType(NavigationBar)).destinations.first
                as NavigationDestination)
            .label;
    expect(label(), 'الرئيسية');
    await AppSettings.instance.setLang(AppLang.en);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(label(), 'Home', reason: 'لابل التاب لازم يتقلب من غير setState على الجذر');
  });
}

class _RouteHost extends StatelessWidget {
  const _RouteHost();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const _PushedScreen())),
            child: const Text('افتح الشاشة'),
          ),
        ),
      );
}

class _PushedScreen extends StatelessWidget {
  const _PushedScreen();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الدعم')),
        body: const Column(children: [Text('قانوني'), Text('سياسة الخصوصية')]),
      );
}

class _ConstArabic extends StatelessWidget {
  const _ConstArabic();
  @override
  Widget build(BuildContext context) => const Text('دكاترة');
}

/// شريط تابس مصغّر بنفس نمط main: NavigationDestination بياخد نص جاهز،
/// فالمترجم لازم يتنفّذ في build.
class _NavHost extends StatelessWidget {
  const _NavHost();
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: AppSettings.instance,
        builder: (context, _) => NavigationBar(
          selectedIndex: 0,
          onDestinationSelected: (_) {},
          destinations: [
            NavigationDestination(icon: const Icon(Icons.home), label: tr('الرئيسية')),
            NavigationDestination(icon: const Icon(Icons.search), label: tr('السوق')),
          ],
        ),
      );
}
