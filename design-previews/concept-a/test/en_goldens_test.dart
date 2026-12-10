// جولدنز إنجليزي (LTR): بيحمي التخطيط في وضع en اللي مفيش عليه أي صورة قبل كده.
//   flutter test --update-goldens test/en_goldens_test.dart
// الصور: test/goldens/en_*.png — التسامح 0.5% زي flutter_test_config.dart.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:concept_a/cart.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/directory_live.dart';
import 'package:concept_a/screens/cart_page.dart';
import 'package:concept_a/screens/home.dart';
import 'package:concept_a/screens/live_screens.dart';
import 'package:concept_a/screens/product_details_page.dart';
import 'package:concept_a/screens/restaurants.dart';
import 'package:concept_a/theme.dart';
import 'package:concept_a/ui.dart';

import 'icon_font.dart';

const _size = Size(430, 932);

/// عربي؟ (للتحقق النصي: في وضع en ممنوع يظهر عربي في الحقول اللي لها name_en)
final _arabic = RegExp(r'[\u0600-\u06FF]');

Future<void> _fonts() async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  // خط الأيقونات: من غير تحميله الأيقونات بتطلع مربعات فاضية والصور تبقى غير
  // قابلة للمراجعة. بنجيبه من مساعد الريبو (بيوصله من FLUTTER_ROOT أو من مسار
  // dart اللي التست شغال بيه) بدل مسار مطلق على جهاز واحد.
  await loadMaterialIcons();
}

Widget _wrap(Widget child) => Directionality(
      textDirection:
          AppSettings.instance.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        home: child,
      ),
    );

MenuItem _item(int id, String ar, String en, int price,
        {String desc = 'Freshly made'}) =>
    MenuItem(
      ar,
      desc,
      price,
      Icons.fastfood_outlined,
      Colors.orange,
      Colors.red,
      id: id,
      nameAr: ar,
      nameEn: en,
    );


void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _fonts();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.instance.setLang(AppLang.en);
  });

  tearDown(() async {
    RestaurantPage.debugMenuLoader = null;
    // الاختبارات اللي بتفتح الشاشات الحية بتظبط live.active، وبنرجّعه هنا عشان
    // ما يسيحش على اللي بعده (جولدنز العربي اتولّدت وactive مقفول).
    live.active = false;
    await AppSettings.instance.setLang(AppLang.ar);
  });

  Future<void> pumpShot(WidgetTester t, Widget w, String name) async {
    await t.binding.setSurfaceSize(_size);
    t.view.physicalSize = _size;
    t.view.devicePixelRatio = 1.0;
    await t.pumpWidget(_wrap(w));
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    await expectLater(
        find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
    // تنظيف: شاشات فيها مؤقتات (الرئيسية بتعمل poll) لازم تتقفل قبل نهاية التست.
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
  }

  testWidgets('en_home', (t) async {
    final cart = CartModel();
    await pumpShot(
        t,
        Scaffold(
          body: HomeTab(cart: cart, onGoToTab: (_) {}, active: true),
        ),
        'en_home');
  });

  testWidgets('en_cart_shop', (t) async {
    final cart = CartModel();
    cart.setOwner('u1');
    cart.add(_item(11, 'برجر لحم', 'Beef burger', 50),
        shop: 'Al Nakheel Restaurant', shopId: 7);
    cart.add(_item(12, 'بيتزا مارجريتا', 'Margherita pizza', 70),
        shop: 'Al Nakheel Restaurant', shopId: 7);
    await pumpShot(t, CartPage(cart: cart), 'en_cart_shop');
    // تأكيد نصي: أسماء الأصناف إنجليزي ومفيش عربي في نصوصها
    // ملاحظة: نصوص السلة بتترسم عبر WordBoundText، فـfind.text/RichText ما بيلقطهاش
    // (شوف التقرير) — الصورة نفسها هي الدليل على الوضع الإنجليزي.
  });

  testWidgets('en_cart_pharmacy', (t) async {
    final cart = CartModel();
    cart.setOwner('u1');
    cart.setPharmacyQty(
      providerId: 3,
      providerName: 'صيدلية النور',
      offerId: 9,
      name: 'بانادول 500',
      price: 45,
      qty: 2,
      nameAr: 'بانادول 500',
      nameEn: 'Panadol 500',
    );
    await pumpShot(t, LiveCartPage(cart: cart), 'en_cart_pharmacy');
  });

  testWidgets('en_restaurant_menu', (t) async {
    RestaurantPage.debugMenuLoader = (shopId, {int? categoryId, String q = ''}) async => (
          categories: [
            api.MenuCategory(1, 'مشويات', 'Grills', 1),
            api.MenuCategory(2, 'بيتزا', 'Pizza', 2),
          ],
          items: [
            _item(11, 'برجر لحم', 'Beef burger', 50),
            _item(12, 'بيتزا مارجريتا', 'Margherita pizza', 70),
          ],
        );
    final cart = CartModel();
    const r = Restaurant('مطعم النخيل', 'مطاعم', 'الدقي', 'شارع التحرير 12', 12,
        Icons.restaurant_outlined, Colors.orange, Colors.red,
        id: 7);
    live.active = true; // من غيره _loadMenu ما بيتناداش والشاشة تفضل حالة فاضية
    await pumpShot(t, RestaurantPage(cart: cart, restaurant: r),
        'en_restaurant_menu');
  });

  testWidgets('en_product_details', (t) async {
    final cart = CartModel();
    await pumpShot(
        t,
        ProductDetailsPage(
          product: const {
            'id': 101,
            'title': 'بانادول 500',
            'title_ar': 'بانادول 500',
            'title_en': 'Panadol 500',
            'brand': 'GSK',
            'price': 45,
            'image_ids': <int>[],
          },
          pharmacyId: 3,
          pharmacyName: 'صيدلية النور',
          pharmacyAddress: 'شارع النصر 10',
          initialQty: 1,
        ),
        'en_product_details');
  });

  // جولدنز الدليل (أطباء/معامل): لسه مش مغطاة — محتاجة حقن region في Live
  // (resolveRegion بيمشي على عميل السيرفر) — مذكورة في التقرير.

  testWidgets('ar_home', (t) async {
    await AppSettings.instance.setLang(AppLang.ar);
    final cart = CartModel();
    await pumpShot(
        t,
        Scaffold(
          body: HomeTab(cart: cart, onGoToTab: (_) {}, active: true),
        ),
        'ar_home');
  });

  testWidgets('ar_section_header', (t) async {
    await AppSettings.instance.setLang(AppLang.ar);
    await pumpShot(
        t,
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionHeader(title: 'أحدث الإعلانات', action: 'عرض الكل', onAction: () {}),
                const SizedBox(height: 24),
                SectionHeader(title: 'صيدليات قريبة منك', action: 'كل الصيدليات', onAction: () {}),
                const SizedBox(height: 24),
                SectionHeader(title: 'أقسام طبية'),
              ],
            ),
          ),
        ),
        'ar_section_header');
  });
}
