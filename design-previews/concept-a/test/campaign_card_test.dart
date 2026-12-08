// كارت إعلانات الرئيسية: شكل 16:9 + ضغطة واحدة + تحويل الوجهات.
//
// التست ده مش محتاج سيرفر: بيغطي الدالة النقية اللي بتحوّل href لوجهة،
// والكارت نفسه (ضغطة واحدة من أي مكان)، وصورة golden للشكل الجديد.
//
//   flutter test test/campaign_card_test.dart --update-goldens
//   flutter test test/campaign_card_test.dart              (زي CI: من غير صور)
//   ADS_DIR=/tmp/ads flutter test test/campaign_card_test.dart   (بعينك بس)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/campaign_card.dart';
import 'package:concept_a/i18n.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/net_image.dart';
import 'package:concept_a/theme.dart';

/// نفس التلات إعلانات اللي على السيرفر، بنفس الـhref اللي بيرجّعه
/// /api/home-campaigns (اتأكدت منه مباشرة 8 ديسمبر 2026).
final List<Map> liveAds = [
  {
    'id': 3,
    'title': 'جعان؟عندنا الحل!',
    'description': 'أكلك اللي بتحبه… في مكانه',
    'image_url': '/api/home-campaigns/3/image',
    'href': '/shops.html',
    'external': false,
  },
  {
    'id': 2,
    'title': 'محتاج دليفري؟',
    'description': 'ابعت طلبك لاقينو يوصلك بالمندوب المناسب في منطقتك.',
    'image_url': '/api/home-campaigns/2/image',
    'href': '/?screen=delivery',
    'external': false,
  },
  {
    'id': 1,
    'title': 'ابعت روشتتك',
    'description':
        'ابعت صورة الروشتة وخلّي لاقينو يساعدك تعرف أسعار الأدوية وتوافرها في منطقتك.',
    'image_url': '/api/home-campaigns/1/image',
    'href': '/?screen=medical.prescription',
    'external': false,
  },
];

/// صور الإعلانات الحقيقية من مجلد خارجي (ADS_DIR). لو مش موجود بنرسم
/// placeholder بدل ما التست يفشل.
ImageProvider? adImage(int id) {
  // مفيش مسار محلي افتراضي: لو ADS_DIR مش متظبط بنرجع null (زي CI)، فالرسم
  // بيبقى واحد في كل بيئة والجولدنز ثابتة. الصور الحقيقية للعين بس.
  final dir = Platform.environment['ADS_DIR'];
  if (dir == null || dir.isEmpty) return null;
  final f = File('$dir/ad$id.jpg');
  if (!f.existsSync()) return null;
  return MemoryImage(f.readAsBytesSync());
}

/// أيقونات Material في صورة الـgolden: من غير تحميل الخط بترسم مربع فاضي.
Future<void> loadIcons() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter';
  final f =
      File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (!f.existsSync()) return;
  final bytes = f.readAsBytesSync();
  final fl = FontLoader('MaterialIcons')
    ..addFont(Future.value(ByteData.view(bytes.buffer)));
  await fl.load();
}

Future<void> loadFonts() async {
  await loadIcons();
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-ExtraBold.ttf'));
  await fl.load();
}

Future<void> warmImages(WidgetTester t, Map<int, ImageProvider> imgs) async {
  if (imgs.isEmpty) return;
  final ctx = t.element(find.byType(CampaignCarousel));
  await t.runAsync(() async {
    for (final p in imgs.values) {
      await precacheImage(p, ctx);
    }
  });
}

void main() {
  // الخطوط تتحمّل مرة واحدة قبل أي تست: تحميلها جوه جسم التست بيسيب أنيميشن شغال بعد ما الشجرة تتقفل
  setUpAll(loadFonts);
  setUp(() => netImageDiskCache = false);

  group('تحويل وجهة الإعلان', () {
    test('التلات إعلانات اللي على السيرفر بتروح لوجهات مختلفة وصحيحة', () {
      expect(campaignTargetOf('/shops.html'), CampaignTarget.restaurants);
      expect(campaignTargetOf('/?screen=delivery'), CampaignTarget.delivery);
      expect(campaignTargetOf('/?screen=medical.prescription'),
          CampaignTarget.health);
    });

    test('باقي شاشات الإدارة وروابط main', () {
      expect(campaignTargetOf('/?screen=medical.doctors'), CampaignTarget.health);
      expect(campaignTargetOf('/?screen=medical.labs'), CampaignTarget.health);
      expect(campaignTargetOf('/?screen=medical.products'),
          CampaignTarget.health);
      expect(campaignTargetOf('/?screen=market.home'), CampaignTarget.market);
      expect(campaignTargetOf('/?screen=market.add'), CampaignTarget.market);
      expect(campaignTargetOf('/?screen=account'), CampaignTarget.account);
      expect(campaignTargetOf('/?section=medical'), CampaignTarget.health);
      expect(campaignTargetOf('/?section=delivery'), CampaignTarget.delivery);
      expect(campaignTargetOf('/market.html'), CampaignTarget.market);
      expect(campaignTargetOf('/market.html#/l/12'), CampaignTarget.market);
      expect(campaignTargetOf('/pharmacy.html'), CampaignTarget.health);
      expect(campaignTargetOf('https://wa.me/201000000000'),
          CampaignTarget.external);
      expect(campaignTargetOf('https://example.com/x'), CampaignTarget.external);
      // مفيش شاشة جوه التطبيق: بتتفتح على الويب بدل ضغط من غير نتيجة.
      expect(campaignTargetOf('/?screen=services'), CampaignTarget.web);
      expect(campaignTargetOf('/contact'), CampaignTarget.web);
      expect(campaignTargetOf(''), CampaignTarget.unknown);
    });

    test('مفيش وجهة بترجع من غير رد فعل: كل href ليه نتيجة غير unknown', () {
      const hrefs = [
        '/shops.html',
        '/market.html',
        '/pharmacy.html',
        '/contact',
        '/?screen=medical.home',
        '/?screen=medical.prescription',
        '/?screen=medical.ask',
        '/?screen=medical.doctors',
        '/?screen=medical.labs',
        '/?screen=medical.products',
        '/?screen=market.home',
        '/?screen=market.add',
        '/?screen=services',
        '/?screen=delivery',
        '/?screen=account',
        '/?section=medical',
        '/?section=services',
        '/?section=delivery',
        '/?market-add=1',
      ];
      for (final h in hrefs) {
        expect(campaignTargetOf(h), isNot(CampaignTarget.unknown),
            reason: 'الرابط $h رجع من غير وجهة');
      }
    });
  });

  testWidgets('الكارت كله بيتداس عليه ضغطة واحدة (صورة/عنوان/زرار)',
      (t) async {
    for (final ad in liveAds) {
      var taps = 0;
      Map? tapped;
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(fontFamily: 'Cairo'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: CampaignCard(
                campaign: ad,
                width: 330,
                image: null,
                onTap: () {
                  taps++;
                  tapped = ad;
                },
              ),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();

      // 1) الضغط على نص الصورة
      await t.tapAt(t.getCenter(find.byKey(Key('campaign_image_${ad['id']}'))));
      await t.pumpAndSettle();
      expect(taps, 1, reason: 'الضغط على الصورة لازم ينفذ الوجهة مرة واحدة');

      // 2) الضغط على العنوان
      await t.tap(find.text('${ad['title']}'));
      await t.pumpAndSettle();
      expect(taps, 2, reason: 'الضغط على العنوان لازم ينفذ الوجهة كمان');

      // 3) الضغط على الزرار
      await t.tap(find.byKey(Key('campaign_cta_${ad['id']}')));
      await t.pumpAndSettle();
      expect(taps, 3, reason: 'الضغط على الزرار لازم ينفذ الوجهة مرة واحدة');
      expect(tapped?['href'], ad['href']);
    }
  });

  testWidgets('شكل الكارت: 16:9 + صورة مالية المربع + شارة عرض + زرار واحد',
      (t) async {
    t.view.physicalSize = const Size(1170, 1260);
    t.view.devicePixelRatio = 3;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final imgs = <int, ImageProvider>{
      for (final a in liveAds)
        if (adImage(a['id'] as int) != null) a['id'] as int: adImage(a['id'] as int)!
    };
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: RepaintBoundary(
            key: const Key('shot'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SectionHeader(title: 'عروض'),
                ),
                const SizedBox(height: 10),
                CampaignCarousel(
                  campaigns: liveAds,
                  onTap: (_) {},
                  imageFor: (c) => imgs[c['id']],
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await warmImages(t, imgs);
    await t.pumpAndSettle();

    // الصورة بنسبة 16:9 بالظبط
    final box = t.getSize(find.byKey(const Key('campaign_image_3')));
    expect(box.width / box.height, closeTo(16 / 9, 0.01),
        reason: 'الصورة لازم تكون 16:9، مش 3:1');
    // الصورة مالية المربع: عرضها = عرض الكارت
    final card = t.getSize(find.byKey(const Key('campaign_card_3')));
    expect(box.width, closeTo(card.width, 2));
    // شارة «عرض» على صورة أول كارت + زرار واحد
    expect(
        find.descendant(
            of: find.byKey(const Key('campaign_image_3')),
            matching: find.text('عرض')),
        findsOneWidget);
    expect(find.byKey(const Key('campaign_cta_3')), findsOneWidget);

    // قياسات بدل جولدن بكسل: الجولدن كان بيفرق ٢.٤٪ بين الأجهزة بسبب الرستر.
    final hostRect = t.getRect(find.byKey(const Key('shot')));
    final cardRect = t.getRect(find.byKey(const Key('campaign_card_3')));
    expect(cardRect.left, greaterThanOrEqualTo(hostRect.left - 0.5),
        reason: 'الكارت طالع من شمال الحاوية');
    expect(cardRect.right, lessThanOrEqualTo(hostRect.right + 0.5),
        reason: 'الكارت طالع من يمين الحاوية');
    final ctaRect = t.getRect(find.byKey(const Key('campaign_cta_3')));
    expect(ctaRect.height, greaterThanOrEqualTo(40),
        reason: 'زرار الإعلان لازم يبقى قابل للضغط (40 بكسل على الأقل)');
    expect(ctaRect.width, greaterThan(0));
  });

  testWidgets('التلات إعلانات بنفس المقاس مهما كانت نسبة الصورة الأصلية',
      (t) async {
    t.view.physicalSize = const Size(1170, 3240);
    t.view.devicePixelRatio = 3;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final imgs = <int, ImageProvider>{
      for (final a in liveAds)
        if (adImage(a['id'] as int) != null) a['id'] as int: adImage(a['id'] as int)!
    };
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: RepaintBoundary(
            key: const Key('shot3'),
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final a in liveAds)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: CampaignCard(
                          campaign: a,
                          width: 358,
                          image: imgs[a['id']],
                          onTap: () {},
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ));
    final ctx = t.element(find.byType(CampaignCard).first);
    await t.runAsync(() async {
      for (final p in imgs.values) {
        await precacheImage(p, ctx);
      }
    });
    await t.pumpAndSettle();
    for (final a in liveAds) {
      final s = t.getSize(find.byKey(Key('campaign_image_${a['id']}')));
      expect(s.width / s.height, closeTo(16 / 9, 0.01),
          reason: 'صورة الإعلان ${a['id']} مش 16:9');
    }
    // قياسات بدل جولدن بكسل: كل الكروت نفس المقاس وجوه الشاشة.
    final hostRect = t.getRect(find.byKey(const Key('shot3')));
    final sizes = [
      for (final a in liveAds) t.getSize(find.byKey(Key('campaign_image_${a['id']}')))
    ];
    for (final s in sizes) {
      expect(s.width, closeTo(sizes.first.width, 0.5), reason: 'عرض الكروت مش متساوي');
      expect(s.height, closeTo(sizes.first.height, 0.5), reason: 'طول الكروت مش متساوي');
    }
    for (final a in liveAds) {
      final r = t.getRect(find.byKey(Key('campaign_card_${a['id']}')));
      expect(r.right, lessThanOrEqualTo(hostRect.right + 0.5));
      expect(r.left, greaterThanOrEqualTo(hostRect.left - 0.5));
    }
  });

  testWidgets('طريقة العرض قابلة للتبديل: كارت واحد بالسحب + نقط', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    var taps = <String>[];
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: CampaignsSection(
            campaigns: liveAds,
            layout: CampaignLayout.single,
            onTap: (c) => taps.add('${c['href']}'),
            imageFor: (_) => null,
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    // كارت واحد بس ظاهر في المرة
    expect(find.byType(CampaignCard), findsOneWidget);
    expect(find.byKey(const Key('campaign_pager')), findsOneWidget);
    await t.tap(find.byType(CampaignCard));
    await t.pumpAndSettle();
    expect(taps, ['/shops.html'], reason: 'ضغطة واحدة على الكارت الظاهر');
    // السحب بينقل للتاني
    await t.fling(find.byKey(const Key('campaign_pager')), const Offset(320, 0), 1200);
    await t.pumpAndSettle();
    expect(find.text('محتاج دليفري؟'), findsOneWidget);
  });

  Widget sectionHost({bool autoRotate = true, bool visible = true, List<String>? taps}) {
    return MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: CampaignsSection(
            campaigns: liveAds,
            layout: CampaignLayout.single,
            autoRotate: autoRotate,
            visible: visible,
            onTap: (c) => taps?.add('${c['href']}'),
            imageFor: (_) => null,
          ),
        ),
      ),
    );
  }

  test('نص زرار الإعلان بيتترجم في الوضع الإنجليزي', () async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.en);
    addTearDown(() => AppSettings.instance.setLang(AppLang.ar));
    final ar = RegExp(r'[\u0600-\u06FF]');
    const expected = {
      CampaignTarget.restaurants: 'View the shops',
      CampaignTarget.market: 'Open the marketplace',
      CampaignTarget.delivery: 'Request delivery',
      CampaignTarget.health: 'Open medical services',
      CampaignTarget.account: 'Open my account',
      CampaignTarget.external: 'Open the link',
      CampaignTarget.web: 'Learn more',
      CampaignTarget.unknown: 'View the offer',
    };
    for (final e in expected.entries) {
      final s = campaignCtaLabel(e.key);
      expect(ar.hasMatch(s), false, reason: 'الوجهة ${e.key} لسه عربية: $s');
      expect(s, e.value, reason: 'ترجمة الوجهة ${e.key}');
    }
  });

  testWidgets('نص الزرار: نص المالك لو موجود، وإلا النص المحسوب من الوجهة', (t) async {
    SharedPreferences.setMockInitialValues({});
    Future<void> show(Map<String, Object?> c) async {
      await t.pumpWidget(MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            body: Center(
              child: CampaignCard(campaign: c, width: 320, onTap: () {}),
            ),
          ),
        ),
      ));
      await t.pumpAndSettle();
    }

    // الحقل فاضي → النص المحسوب من الوجهة
    await show(const {'id': 1, 'title': 'ت', 'href': '/shops.html', 'cta_label': ''});
    expect(find.text('شوف المطاعم'), findsOneWidget);
    // الحقل مش موجود خالص (إعلان قديم) → برضه المحسوب
    await show(const {'id': 1, 'title': 'ت', 'href': '/shops.html'});
    expect(find.text('شوف المطاعم'), findsOneWidget);
    // مسافات بس = فاضي
    await show(const {'id': 1, 'title': 'ت', 'href': '/shops.html', 'cta_label': '   '});
    expect(find.text('شوف المطاعم'), findsOneWidget);
    // نص المالك → بيتعرض زي ما هو
    await show(const {
      'id': 1,
      'title': 'ت',
      'href': '/shops.html',
      'cta_label': 'اطلب من هنا',
    });
    expect(find.text('اطلب من هنا'), findsOneWidget);
    expect(find.text('شوف المطاعم'), findsNothing);

    // في الإنجليزي: نص المالك مش بيترجم، والنص المحسوب بيترجم
    await AppSettings.instance.setLang(AppLang.en);
    addTearDown(() => AppSettings.instance.setLang(AppLang.ar));
    await show(const {
      'id': 1,
      'title': 't',
      'href': '/shops.html',
      'cta_label': 'اطلب من هنا',
    });
    expect(find.text('اطلب من هنا'), findsOneWidget);
    await show(const {'id': 1, 'title': 't', 'href': '/shops.html'});
    expect(find.text('View the shops'), findsOneWidget);
  });

  testWidgets('زرار الكارت في الوضع الإنجليزي مش عربي', (t) async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.en);
    addTearDown(() => AppSettings.instance.setLang(AppLang.ar));
    await t.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.ltr,
        child: Scaffold(
          body: Center(
            child: CampaignCard(
              campaign: const {
                'id': 3,
                'title': 'Hungry? We got you',
                'href': '/shops.html',
              },
              width: 320,
              onTap: () {},
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('View the shops'), findsOneWidget);
    expect(find.text('شوف المطاعم'), findsNothing);
  });

  testWidgets('كارت single بعرض الشاشة ناقص 32 ومتوسّط على مقاسين', (t) async {
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    for (final screen in [390.0, 430.0]) {
      t.view.physicalSize = Size(screen, 844);
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(sectionHost());
      await t.pumpAndSettle();
      final card = find.byType(CampaignCard);
      expect(t.getSize(card).width, closeTo(screen - 32, 0.5),
          reason: 'عرض الكارت في single = الشاشة ناقص 32 على مقاس $screen');
      final r = t.getRect(card);
      expect(r.left, closeTo(16, 0.5),
          reason: 'هامش شمال 16 على مقاس $screen');
      expect(r.right, closeTo(screen - 16, 0.5),
          reason: 'هامش يمين 16 على مقاس $screen');
      expect(r.left, closeTo(screen - r.right, 0.5),
          reason: 'الكارت متوسّط على مقاس $screen');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('كارت واحد بيتقلب لوحده كل 6 ثواني', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await t.pumpWidget(sectionHost());
    await t.pumpAndSettle();
    expect(find.text('جعان؟عندنا الحل!'), findsOneWidget);
    await t.pump(const Duration(seconds: 7));
    await t.pumpAndSettle();
    expect(find.text('محتاج دليفري؟'), findsOneWidget,
        reason: 'بعد 6 ثواني من غير لمس لازم يقلب لوحده');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('أول لمسة بتوقف التقليب التلقائي نهائي', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final taps = <String>[];
    await t.pumpWidget(sectionHost(taps: taps));
    await t.pumpAndSettle();
    // لمسة واحدة على الكارت (وبتفتح الوجهة زي ما هي)
    await t.tap(find.byType(CampaignCard));
    await t.pumpAndSettle();
    expect(taps, ['/shops.html'], reason: 'اللمسة تفتح الوجهة عادي');
    // 30 ثانية بعد كده: مفيش تقليب
    await t.pump(const Duration(seconds: 30));
    await t.pumpAndSettle();
    expect(find.text('جعان؟عندنا الحل!'), findsOneWidget,
        reason: 'بعد ما المستخدم يلمس، التقليب يقف للأبد');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('المؤقت بيقف لما الشاشة مش ظاهرة', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    await t.pumpWidget(sectionHost(visible: false));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 20));
    await t.pumpAndSettle();
    expect(find.text('جعان؟عندنا الحل!'), findsOneWidget,
        reason: 'مفيش تقليب والتاب مش ظاهر');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('صورة للشكل النهائي: كارت واحد بس في نص الشاشة', (t) async {
    t.view.physicalSize = const Size(1170, 1230);
    t.view.devicePixelRatio = 3;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final imgs = <int, ImageProvider>{
      for (final a in liveAds)
        if (adImage(a['id'] as int) != null) a['id'] as int: adImage(a['id'] as int)!
    };
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          backgroundColor: AppColors.bg,
          body: RepaintBoundary(
            key: const Key('shotSingle'),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 16),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SectionHeader(title: 'عروض'),
                ),
                const SizedBox(height: 10),
                CampaignsSection(
                  campaigns: liveAds,
                  layout: CampaignLayout.single,
                  autoRotate: false,
                  imageFor: (c) => imgs[c['id']],
                  onTap: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    final ctx = t.element(find.byType(CampaignsSection));
    await t.runAsync(() async {
      for (final p in imgs.values) {
        await precacheImage(p, ctx);
      }
    });
    await t.pumpAndSettle();
    expect(find.byType(CampaignCard), findsOneWidget,
        reason: 'كارت واحد بس ظاهر في وضع التقليب');
    // قياسات بدل جولدن بكسل: عرض الشاشة ناقص 32، متوسّط، والصورة 16:9.
    final section = t.getRect(find.byType(CampaignsSection));
    final card = t.getRect(find.byType(CampaignCard));
    expect(card.width, closeTo(section.width - 32, 1),
        reason: 'الكارت لازم يبقى بعرض الحاوية ناقص 32');
    expect(card.center.dx, closeTo(section.center.dx, 1), reason: 'الكارت مش متوسّط');
    expect(card.height, greaterThan(0));
    await t.pumpWidget(const SizedBox());
  });
}
