// عيوب السوق والتوجيه (9 ديسمبر 2026):
//   1) حقل بحث السوق: التركيز، المسح، والبحث اللي بيتجاهل اختلافات الكتابة.
//   2) حقل سعر الإعلان: أرقام عربية-هندية (١٥٠٠٠) كانت بتخلي السعر «غير صحيح».
//   3) أسهم التنقل: chevron_left مثبّت كان بيشاور غلط في الإنجليزي (LTR).
//   flutter test test/market_focus_rtl_test.dart
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/screens/add_listing.dart';
import 'package:concept_a/screens/market.dart';
import 'package:concept_a/ui.dart';

Widget _wrap(Widget child, {TextDirection dir = TextDirection.rtl}) =>
    MaterialApp(
      home: Directionality(
        textDirection: dir,
        child: Scaffold(body: child),
      ),
    );

Finder _editable(Finder field) =>
    find.descendant(of: field, matching: find.byType(EditableText));

bool _focused(WidgetTester t, Finder field) {
  final e = _editable(field);
  if (e.evaluate().isEmpty) return false;
  return t.widget<EditableText>(e.first).focusNode.hasFocus;
}

/// حقل السعر = الحقل اللي لوحة مفاتيحه رقمية.
Finder _priceField(WidgetTester t) {
  for (final e in find.byType(TextField).evaluate()) {
    final w = e.widget as TextField;
    if (w.keyboardType == TextInputType.number) return find.byWidget(w);
  }
  return const Key('price_missing').toWidgetFinder();
}

void main() {
  setUp(() {
    marketAds = [
      MarketAd('عربية تويوتا للبيع', 'سيارات', 150000, 'مدينة نصر',
          Icons.directions_car, const Color(0xFF1E3A8A), const Color(0xFF3B82F6)),
      MarketAd('لاب توب للبيع', 'أجهزة', 9000, 'المعادي', Icons.laptop,
          const Color(0xFF1E3A8A), const Color(0xFF3B82F6)),
    ];
  });

  group('حقل بحث السوق', () {
    testWidgets('الضغط على أي حتة في شريط البحث بيركّز الحقل', (t) async {
      await t.pumpWidget(_wrap(MarketTab(cart: CartModel())));
      await t.pump(const Duration(seconds: 1)); // توقيت الـ skeleton
      final field = find.byKey(const Key('market_search'));
      expect(field, findsOneWidget);

      // 1) الضغط على الحقل نفسه.
      await t.tap(field);
      await t.pump(const Duration(milliseconds: 100));
      expect(_focused(t, field), isTrue,
          reason: 'الضغط على الحقل لازم يركّزه');

      // 2) تركيز الحقل يروح، وبعدين الضغط على أيقونة البحث (بره الحقل) يرجّعه.
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump(const Duration(milliseconds: 100));
      expect(_focused(t, field), isFalse);
      await t.tap(find.byIcon(Icons.search_outlined));
      await t.pump(const Duration(milliseconds: 100));
      expect(_focused(t, field), isTrue,
          reason: 'الضغط على الشريط كله (الأيقونة والحواف) لازم يركّز الحقل');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('البحث بيتجاهل اختلافات الكتابة العربية + المسح بيرجّع الكل',
        (t) async {
      await t.pumpWidget(_wrap(MarketTab(cart: CartModel())));
      await t.pump(const Duration(seconds: 1));
      final field = find.byKey(const Key('market_search'));

      // «عربيه» بالهاء لازم تلاقي «عربية» بالتاء المربوطة.
      await t.enterText(field, 'عربيه');
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('عربية تويوتا للبيع'), findsOneWidget);
      expect(find.text('لاب توب للبيع'), findsNothing);

      // زرار المسح ظاهر وبيرجّع كل الإعلانات.
      expect(find.byKey(const Key('market_search_clear')), findsOneWidget);
      await t.tap(find.byKey(const Key('market_search_clear')));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('عربية تويوتا للبيع'), findsOneWidget);
      expect(find.text('لاب توب للبيع'), findsOneWidget);
      expect(t.widget<TextField>(field).controller!.text, isEmpty);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('بحث مفيش عليه نتيجة: رسالة واضحة + مسح البحث', (t) async {
      await t.pumpWidget(_wrap(MarketTab(cart: CartModel())));
      await t.pump(const Duration(seconds: 1));
      await t.enterText(find.byKey(const Key('market_search')), 'zzzxx');
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('مفيش نتائج'), findsOneWidget,
          reason: 'قائمة فاضية بسبب البحث ≠ «مفيش إعلانات في السوق»');
      expect(find.text('مفيش إعلانات في السوق دلوقتي'), findsNothing);
      await t.tap(find.byKey(const Key('market_search_clear_empty')));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.text('عربية تويوتا للبيع'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  });

  group('حقل سعر الإعلان', () {
    testWidgets('الضغط بيركّز + الأرقام العربية بتتحوّل ASCII', (t) async {
      await t.pumpWidget(_wrap(const AddListingScreen()));
      await t.pump(const Duration(milliseconds: 100));
      final price = _priceField(t);
      expect(price, findsOneWidget);

      await t.tap(price);
      await t.pump(const Duration(milliseconds: 100));
      expect(_focused(t, price), isTrue, reason: 'الضغط على حقل السعر يركّزه');

      // ١٥٠٠٠ (أرقام عربية-هندية) = 15000.
      await t.enterText(price, '١٥٠٠٠');
      await t.pump(const Duration(milliseconds: 100));
      expect(t.widget<TextField>(price).controller!.text, '15000');

      // أي حاجة مش رقم بتترمي (فاصلة/مسافة/حروف).
      await t.enterText(price, '15,000 ج.م');
      await t.pump(const Duration(milliseconds: 100));
      expect(t.widget<TextField>(price).controller!.text, '15000');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('السعر بالأرقام العربية بيعدّي التحقق', (t) async {
      // شاشة طويلة: زرار النشر آخر الفورم، لازم يكون مبني عشان يتدوس.
      t.view.physicalSize = const Size(430, 2400);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      await t.pumpWidget(_wrap(const AddListingScreen()));
      await t.pump(const Duration(milliseconds: 100));
      await t.enterText(
          find.byType(TextField).first, 'عربية للبيع بحالة ممتازة');
      await t.enterText(_priceField(t), '١٥٠٠٠');
      await t.pump(const Duration(milliseconds: 100));

      await t.ensureVisible(find.text('نشر الإعلان'));
      await t.tap(find.text('نشر الإعلان'));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('اكتب سعر صحيح بالجنيه'), findsNothing,
          reason: 'السعر ١٥٠٠٠ اتكتب صح، مينفعش يطلع خطأ سعر');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  });

  group('أسهم التنقل: الاتجاه من المعنى والـ framework بيقلبها لوحده', () {
    // شيفرونات Material معلّمة بـ matchTextDirection، فالـ framework بيقلبها
    // في العربي لوحده. يعني السهم بيتحدد بالمعنى بس: التقدّم = chevron_right،
    // والرجوع = arrow_back_ios. أي قلب يدوي فوق ده بيقلبها مرتين (ترجع غلط).
    testWidgets('ForwardChevron = chevron_right في الاتجاهين', (t) async {
      await t.pumpWidget(_wrap(const ForwardChevron()));
      expect(t.widget<Icon>(find.byType(Icon)).icon, Icons.chevron_right);
      expect(Icons.chevron_right.matchTextDirection, isTrue);

      await t.pumpWidget(
          _wrap(const ForwardChevron(outlined: true), dir: TextDirection.ltr));
      expect(
          t.widget<Icon>(find.byType(Icon)).icon, Icons.chevron_right_outlined);
      expect(Icons.chevron_right_outlined.matchTextDirection, isTrue);
    });

    testWidgets('BackChevron = arrow_back_ios / chevron_left_outlined',
        (t) async {
      await t.pumpWidget(_wrap(const BackChevron()));
      expect(t.widget<Icon>(find.byType(Icon)).icon, Icons.arrow_back_ios);
      expect(Icons.arrow_back_ios.matchTextDirection, isTrue);

      await t.pumpWidget(_wrap(const BackChevron(outlined: true)));
      expect(t.widget<Icon>(find.byType(Icon)).icon,
          Icons.chevron_left_outlined);
      expect(Icons.chevron_left_outlined.matchTextDirection, isTrue);
    });

    test('مفيش سهم اتجاه مثبّت في lib/ (كله بيعدي من ForwardChevron/BackChevron)',
        () {
      // أي سهم من دول مثبّت مش بيتقلب لوحده، فبيشاور غلط في اتجاه منهم.
      const banned = [
        'Icons.chevron_left',
        'Icons.chevron_right',
        'Icons.chevron_left_outlined',
        'Icons.chevron_right_outlined',
        'Icons.arrow_back_ios',
        'Icons.arrow_forward_ios',
      ];
      final offenders = <String>[];
      for (final f in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
        if (f.path.endsWith('lib/ui.dart')) continue; // التعريف نفسه
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          if (line.trimLeft().startsWith('//')) continue;
          if (banned.any(line.contains)) {
            offenders.add('${f.path}:${i + 1}  ${line.trim()}');
          }
        }
      }
      expect(offenders, isEmpty,
          reason: 'أسهم اتجاه مثبّتة مش بتتقلب مع اللغة:\n'
              '${offenders.join('\n')}');
    });
  });
}

extension on Key {
  Finder toWidgetFinder() => find.byKey(this);
}
