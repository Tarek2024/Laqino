import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:concept_a/ui.dart' show AppDirectionality;
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:shared_preferences/shared_preferences.dart';

/// تقديم صيدلية: الحقلين الإنجليزي اختياريين، LTR، وaddress_en بيتبعت بس لو
/// فيه قيمة.
class FakeApplyApi extends api.LaqinoApi {
  String? nameAr;
  String? nameEn;
  String? address;
  String? addressEn;
  int? regionId;

  @override
  Future<dynamic> raw(String method, String path,
      [dynamic body, Map<String, String>? headers]) async {
    if (path.startsWith('/regions')) {
      // أبناء المحافظة: مفيش، فالشيت بيعرض تاب «اختر «القاهرة»».
      if (path.contains('parent_id')) return <Map<String, dynamic>>[];
      return [
        {
          'id': 5,
          'name_ar': 'القاهرة',
          'name_en': 'Cairo',
          'level': 'governorate',
          'is_active': true,
        },
      ];
    }
    return {};
  }

  @override
  Future<Map> providerApply(
      {required String nameAr,
      required int regionId,
      String? address,
      String? nameEn,
      String? addressEn}) async {
    this.nameAr = nameAr;
    this.regionId = regionId;
    this.address = address;
    this.nameEn = nameEn;
    this.addressEn = addressEn;
    return {'ok': true};
  }
}

void main() {
  testWidgets('الحقلين الإنجليزي بيوصلوا للسيرفر، وaddress_en بس لو مكتوب',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    t.view.physicalSize = const Size(430, 1400);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.resetPhysicalSize);
    final fake = FakeApplyApi();
    live.client = fake;
    live.active = true;

    await t.pumpWidget(MaterialApp(
      home: AppDirectionality(
        child: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute(
                  builder: (_) => const ProviderApplyPage())),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();

    // الحقلين موجودين، اختياريين، وبيتكتبوا LTR.
    for (final label in [
      'الاسم بالإنجليزي (اختياري)',
      'العنوان بالإنجليزي (اختياري)'
    ]) {
      final f = t.widget<TextField>(find.widgetWithText(TextField, label));
      expect(f.textDirection, TextDirection.ltr, reason: label);
      expect(f.maxLength, label.contains('العنوان') ? 200 : 80, reason: label);
    }

    await t.enterText(find.widgetWithText(TextField, 'اسم الصيدلية'), 'صيدلية النور');
    // السيرفر بيرجّع أبناء فاضية للمحافظة: الضغطة الواحدة بقت كفاية —
    // المنتقي بيسأل السيرفر وبيختار فورًا، مفيش تاب تأكيد زيادة.
    await t.tap(find.byType(RegionPickerField));
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsWidgets, reason: 'الشيت فتح وفيه مناطق');
    await t.tap(find.widgetWithText(ListTile, 'القاهرة'));
    await t.pumpAndSettle();
    expect(find.textContaining('اختر «'), findsNothing,
        reason: 'مفيش تاب تأكيد زيادة بعد الاختيار الفوري');
    expect(find.text('القاهرة'), findsWidgets, reason: 'المنطقة اتاختارت');

    await t.enterText(
        find.widgetWithText(TextField, 'الاسم بالإنجليزي (اختياري)'),
        'Nour Pharmacy');
    await t.enterText(
        find.widgetWithText(TextField, 'العنوان بالإنجليزي (اختياري)'),
        '12 Tahrir St, Cairo');
    await t.pump();

    await t.ensureVisible(find.text('قدّم طلب انضمام'));
    await t.pumpAndSettle();
    await t.tap(find.text('قدّم طلب انضمام'));
    await t.pumpAndSettle();

    expect(fake.nameAr, 'صيدلية النور');
    expect(fake.regionId, 5);
    expect(fake.nameEn, 'Nour Pharmacy');
    expect(fake.addressEn, '12 Tahrir St, Cairo');
  });
}
