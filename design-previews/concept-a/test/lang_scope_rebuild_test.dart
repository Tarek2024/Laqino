// نطاق اللغة (AppLangScope) — التبديل الفوري في التطبيق كله.
//
//  1) دورة نقر حقيقية: من تاب تاني → الإعدادات → تغيير اللغة → كل التابات
//     اتقلبت من غير ما تتفتح (إنجليزي ورجوع عربي).
//  2) notifyListeners بيعيد بناء كل اللي بيقرا النطاق مرة واحدة بالظبط.
//  3) زمن التبديل أقل من نص ثانية.
//
//   flutter test test/lang_scope_rebuild_test.dart
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/main.dart' as app_main;
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

final _ar = RegExp(r'[\u0600-\u06FF]');
const _brand = 'لاقينو';

/// نص مرسوم فعلاً (m.Text جوه ui.Text) وبيسجّل نفسه في النطاق.
List<String> drawnArabic(WidgetTester t) => t
    .widgetList<m.Text>(find.byType(m.Text))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .where((s) => _ar.hasMatch(s) && !s.contains(_brand))
    .toSet()
    .toList();

List<String> drawnAll(WidgetTester t) => t
    .widgetList<m.Text>(find.byType(m.Text))
    .map((w) => w.data ?? w.textSpan?.toPlainText() ?? '')
    .toList();

/// عدّاد إعادة البناء: أي widget بيقرا النطاق بيتبني تاني لما اللغة تتغير.
class _Probe extends StatelessWidget {
  const _Probe(this.id, {super.key});
  final String id;
  static int builds = 0;
  @override
  Widget build(BuildContext context) {
    AppLangScope.of(context);
    builds++;
    return Text(tr('السوق'), key: Key('probe_$id'));
  }
}

class _TabBody extends StatelessWidget {
  const _TabBody(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => ListView(children: [
        Text(label),
        Text('الإشعارات'),
        Text('حسابي'),
        Text('المحلات'),
        _Probe(label),
      ]);
}

class _SettingsRoute extends StatelessWidget {
  const _SettingsRoute();
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: Column(children: [
          TextButton(
              key: const Key('pick_en'),
              onPressed: () => AppSettings.instance.setLang(AppLang.en),
              child: const Text('English')),
          TextButton(
              key: const Key('pick_ar'),
              onPressed: () => AppSettings.instance.setLang(AppLang.ar),
              child: const Text('العربية')),
        ]),
      );
}

class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  int _tab = 2; // واقف على «السوق»
  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: const [
          _TabBody('الرئيسية'),
          _TabBody('المحلات'),
          _TabBody('السوق'),
          _TabBody('الصحة'),
          _TabBody('حسابي'),
        ]),
        floatingActionButton: IconButton(
          key: const Key('open_settings'),
          icon: const Icon(Icons.settings),
          onPressed: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const _SettingsRoute())),
        ),
        bottomNavigationBar: app_main.AppBottomNav(
          selectedIndex: _tab,
          onSelect: (i) => setState(() => _tab = i),
        ),
      );
}

Widget _app(Widget home) => AppLangScope(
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
  // من غير الموك ده setLang بيستنى SharedPreferences الحقيقي فالتست بيعلّق.
  SharedPreferences.setMockInitialValues({});

  testWidgets('دورة نقر: تبديل من الإعدادات وكل التابات مفتوحة بتتقلب', (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    _Probe.builds = 0;

    await t.pumpWidget(_app(const _Shell()));
    await t.pumpAndSettle();
    expect(drawnArabic(t), isNotEmpty, reason: 'البداية عربي');

    // ١) نروح لتاب الصحة (مش التاب اللي هنغيّر منه)
    await t.tap(find.byIcon(Icons.health_and_safety_outlined));
    await t.pumpAndSettle();
    // ٢) نفتح الإعدادات من فوق التاب ده
    await t.tap(find.byKey(const Key('open_settings')));
    await t.pumpAndSettle();
    expect(find.text('الإعدادات'), findsOneWidget);
    // ٣) نغيّر اللغة وإحنا جوّه الإعدادات
    _Probe.builds = 0;
    await t.tap(find.byKey(const Key('pick_en')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));

    // الشاشة المفتوحة (الإعدادات) اتقلبت من غير ما تتقفل
    expect(drawnArabic(t), isEmpty,
        reason: 'لسه فيه عربي: ${drawnArabic(t)}');

    // ٤) نرجع: التابات اللي ما اتفتحتش لازم تكون إنجليزي برضه
    await t.tap(find.byTooltip('Back').evaluate().isEmpty
        ? find.byType(BackButton)
        : find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(drawnArabic(t), isEmpty,
        reason: 'تاب لسه عربي بعد الرجوع: ${drawnArabic(t)}');
    expect(drawnAll(t).any((s) => s.contains('Notifications') || s.contains('My account')),
        isTrue, reason: 'نصوص التابات اتقلبت: ${drawnAll(t)}');
    // لابلات التابس
    final labels = (t
            .widget<NavigationBar>(find.byType(NavigationBar))
            .destinations as List)
        .map((d) => (d as NavigationDestination).label)
        .toList();
    expect(labels, contains('Home'));
    expect(labels.any((l) => _ar.hasMatch(l)), isFalse,
        reason: 'لابل تاب لسه عربي: $labels');
    // إعادة بناء واحدة بالظبط لكل widget بيقرا النطاق (مش لوب)
    expect(_Probe.builds, 5, reason: 'خمس بروبات = إعادة بناء واحدة لكل واحدة');

    // ٥) ونرجع عربي من نفس الشاشة
    await t.tap(find.byKey(const Key('open_settings')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('pick_ar')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(drawnArabic(t), isNotEmpty, reason: 'الرجوع لعربي لازم يقلب كله');
  });

  testWidgets('التبديل بيخلص في أقل من نص ثانية', (t) async {
    t.view.physicalSize = const Size(430, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final samples = <int>[];
    for (var i = 0; i < 5; i++) {
      AppSettings.instance.resetForTest(lang: AppLang.ar);
      await t.pumpWidget(_app(const _Shell()));
      await t.pumpAndSettle();
      final sw = Stopwatch()..start();
      await AppSettings.instance.setLang(AppLang.en);
      await t.pump();
      sw.stop();
      samples.add(sw.elapsedMilliseconds);
      await t.pumpAndSettle();
    }
    samples.sort();
    final median = samples[samples.length ~/ 2];
    // ignore: avoid_print
    print('SWITCH_MS samples=$samples median=$median');
    expect(median, lessThan(500), reason: 'التبديل خد $median ms');
  });
}
