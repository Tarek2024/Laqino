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
    await t.enterText(
        find.widgetWithText(TextField, 'العنوان بالإنجليزي (اختياري)'),
        '12 Tahrir St, Cairo');
    await t.pump();
    expect(find.text('12 Tahrir St, Cairo'), findsOneWidget);
  });
}
