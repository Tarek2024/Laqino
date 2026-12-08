// صفحة الصيدلية: خطأ الشبكة لازم يطلع معاه زرار «إعادة المحاولة» بيعيد النداء،
// زي المحلات/السوق/الإشعارات. قبل كده كانت رسالة نص بس.
import 'package:concept_a/i18n.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_live.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;

class _Flaky extends api.LaqinoApi {
  _Flaky() : super(base: 'https://laqino.test');
  int pages = 0;
  int counts = 0;
  @override
  Future<Map> pharmacyPage(int id, {int limit = 50, int offset = 0, int? categoryId}) async {
    pages++;
    if (pages == 1) throw StateError('شبكة واقعة');
    return {
      'id': id,
      'name_ar': 'صيدلية الاختبار',
      'region_name': 'الجيزة',
      'address': 'شارع',
      'items': <dynamic>[],
      'total': 0
    };
  }

  @override
  Future<List> pharmacyCategoryCounts(int id) async {
    counts++;
    return <dynamic>[];
  }
}

void main() {
  late _Flaky client;
  setUp(() {
    AppSettings.instance.resetForTest(lang: AppLang.ar);
    client = _Flaky();
    live.client = client;
  });

  testWidgets('خطأ الشبكة: زرار إعادة المحاولة موجود وبعيد النداء', (t) async {
    await t.pumpWidget(const MaterialApp(
        home: LivePharmacyPage(pharmacyId: 5, name: 'صيدلية')));
    await t.pumpAndSettle();

    expect(find.byKey(const Key('ph_retry')), findsOneWidget);
    expect(client.pages, 1);

    await t.tap(find.byKey(const Key('ph_retry')));
    await t.pumpAndSettle();

    expect(client.pages, 2); // النداء اتعاد
    expect(find.byKey(const Key('ph_retry')), findsNothing); // الشاشة رجعت تعرض
  });
}
