// إعادة إنتاج: منتقي المنطقة في نماذج الانضمام (join.dart).
// بيشغّل الودجت الحقيقي (RegionPickerField + _RegionSheet) بنقر فعلي،
// وبيحقن ردود /api/regions بنفس شكل الإنتاج (نفس أسماء ومناطق السيرفر).
//   flutter test test/region_picker_drill_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/join.dart';

Map<String, dynamic> _region(int id, int? parent, String level, String ar,
        {String? en, double? lat, double? lng}) =>
    {
      'id': id,
      'parent_id': parent,
      'level': level,
      'slug': 'r-$id',
      'name_ar': ar,
      'name_en': en,
      'is_active': 1,
      'lat': lat,
      'lng': lng,
      'name': en ?? ar,
    };

class FakeRegionApi extends api.LaqinoApi {
  FakeRegionApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];

  @override
  Future<dynamic> raw(String method, String path,
      [Map? body, Map<String, String>? headers]) async {
    calls.add('$method $path');
    if (path == '/regions') {
      return [
        _region(1, null, 'country', 'مصر'),
      ];
    }
    if (path == '/regions?parent_id=1') {
      return [
        _region(26, 1, 'governorate', 'الجيزة - تجربة',
            en: 'giza-test', lat: 30.0131, lng: 31.2089),
        _region(2, 1, 'governorate', 'كفر الشيخ', lat: 31.11, lng: 30.94),
      ];
    }
    if (path == '/regions?parent_id=26') {
      return [
        _region(29, 26, 'markaz', 'الدقي - تجربة',
            en: 'dokki-test', lat: 30.0384, lng: 31.2116),
      ];
    }
    if (path == '/regions?parent_id=29') return const [];
    throw api.ApiError(404, 'no route $path');
  }
}

Widget host(Widget w) => MaterialApp(
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  testWidgets('منتقي المنطقة: مصر ← الجيزة ← الدقي', (t) async {
    final fake = FakeRegionApi();
    live.client = fake;
    Region? picked;
    await t.pumpWidget(host(Scaffold(
        body: RegionPickerField(value: null, onPicked: (r) => picked = r))));
    await settle(t);

    // 1) فتح الشيت: لازم يجيب الجذور (مصر).
    await t.tap(find.text('اختار منطقتك'));
    await settle(t);
    expect(find.text('مصر'), findsWidgets, reason: 'الشيت فتح وفيه جذر مصر');

    // 2) الضغط على مصر: لازم ينزل مستوى ويعرض المحافظات.
    await t.tap(find.text('مصر').last);
    await settle(t);
    expect(fake.calls, contains('GET /regions?parent_id=1'),
        reason: 'الضغط على مصر لازم يطلب المستوى التاني');
    expect(find.text('الجيزة - تجربة'), findsOneWidget,
        reason: 'قائمة المحافظات ظهرت بعد الضغط على مصر');

    // 3) الضغط على المحافظة: لازم يعرض المركز.
    await t.tap(find.text('الجيزة - تجربة'));
    await settle(t);
    expect(fake.calls, contains('GET /regions?parent_id=26'),
        reason: 'الضغط على المحافظة لازم يطلب المراكز');
    expect(find.text('الدقي - تجربة'), findsOneWidget,
        reason: 'قائمة المراكز ظهرت');

    // 4) الضغط على المركز (مالوش أبناء): لازم يظهر صف تأكيد صريح بدل السكوت.
    await t.tap(find.text('الدقي - تجربة'));
    await settle(t);
    expect(fake.calls, contains('GET /regions?parent_id=29'),
        reason: 'الضغط على المركز بيطلب أبناءه');
    final confirmTile = find.textContaining('اختر «');
    expect(confirmTile, findsOneWidget,
        reason: 'مركز بلا أبناء لازم يعرض صف تأكيد صريح');
    await t.tap(confirmTile);
    await settle(t);
    expect(picked, isNotNull, reason: 'المنطقة اتاختارت');
    expect(picked!.id, 29);
    expect(picked!.lat, closeTo(30.0384, 1e-9),
        reason: 'إحداثيات المنطقة نفسها لازم تكون متاحة للتطبيق');
  });
}
