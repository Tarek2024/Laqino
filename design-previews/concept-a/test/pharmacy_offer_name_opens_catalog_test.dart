// تبويب «صحة»: اسم الصيدلية في رد الروشتة (جوه شيت «شوف الرد») لازم يفتح
// كتالوج الصيدلية الحقيقي (LivePharmacyPage) بالـprovider_id اللي السيرفر
// رجّعه، مش صفحة الديمو الفاضية. ولو الـid مش موجود بنرجع للسلوك القديم.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/cart.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:concept_a/screens/pharmacy_storefront.dart';

class FakePharmacyApi extends api.LaqinoApi {
  FakePharmacyApi() : super(base: 'http://127.0.0.1:9');
  List<api.Prescription> list = const [];
  @override
  Future<List<api.Prescription>> prescriptions() async => list;
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async => {'id': id, 'items': []};
}

api.Prescription rxWithReply(int id, int providerId, String name) =>
    api.Prescription(id, 'rx', 'forwarded', '', 0, 'quoted', '', const [],
        [api.RxOffer(providerId, name, 'available', 90, '', 0, null)]);

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> openNameInSheet(WidgetTester t, int rxId, String name) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final list = [rxRef!];
  live.client = FakePharmacyApi()..list = list;
  live.active = true;
  live.prescriptions = list;
  t.view.physicalSize = const Size(430, 3600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: PharmacyTab(cart: CartModel())))));
  await settle(t);
  final row = find.byKey(Key('rx_row_$rxId'));
  final view = find.byKey(Key('rx_view_$rxId'));
  await t.tap(row.evaluate().isNotEmpty ? row.first : view.first);
  await settle(t);
  final inSheet = find.descendant(
      of: find.byType(DraggableScrollableSheet), matching: find.text(name));
  expect(inSheet, findsWidgets, reason: 'اسم الصيدلية لازم يظهر جوه الشيت');
  await t.tap(inSheet.first);
  await settle(t);
}

api.Prescription? rxRef;

Future<void> end(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  live.active = false;
  live.prescriptions = [];
}

void main() {
  testWidgets('اسم الصيدلية في رد الروشتة يفتح كتالوجها الحقيقي بالـid', (t) async {
    rxRef = rxWithReply(51, 246, 'صيدلية النور');
    await openNameInSheet(t, 51, 'صيدلية النور');
    final page = t.widget<LivePharmacyPage>(find.byType(LivePharmacyPage));
    expect(page.pharmacyId, 246);
    expect(page.name, 'صيدلية النور');
    expect(find.byType(PharmacyStorefrontPage), findsNothing);
    await end(t);
  });

  testWidgets('لو الـid مش موجود: بيفضل على السلوك القديم', (t) async {
    rxRef = rxWithReply(52, 0, 'صيدلية بلا رقم');
    await openNameInSheet(t, 52, 'صيدلية بلا رقم');
    expect(find.byType(PharmacyStorefrontPage), findsOneWidget);
    expect(find.byType(LivePharmacyPage), findsNothing);
    await end(t);
  });
}
