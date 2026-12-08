// إعادة إنتاج: منتقي المنطقة في نماذج الانضمام (join.dart).
// بيشغّل الودجت الحقيقي (RegionPickerField + _RegionSheet) بنقر فعلي،
// وبيحقن ردود /api/regions **بالحرف** زي ما رجعت من الإنتاج (7 ديسمبر 2026):
//   GET /api/regions                     → صف واحد: مصر (country)
//   GET /api/regions?parent_id=1         → 5 محافظات، مفيش has_children في أي صف
//   GET /api/regions?parent_id=26        → صف واحد: الدقي - تجربة (markaz)
//   GET /api/regions?parent_id=29        → []
// القاعدة اللي بنختبرها: السيرفر هو الحكم، مش `level`. النداء اللي بيرجع []
// معناه دي آخر مستوى، والاختيار يتم فورًا — مفيش شاشة فاضية ولا تاب تأكيد.
//   flutter test test/region_picker_drill_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/data.dart';
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/join.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// نفس شكل الصف اللي راجع من الإنتاج بالحرف (بدون has_children).
Map<String, dynamic> _row(int id, String level, String ar,
        {String? en, String? slug, int? parent}) =>
    {
      if (parent != null) 'parent_id': parent,
      'id': id,
      'level': level,
      'name_ar': ar,
      if (en != null) 'name_en': en,
      'slug': slug ?? 'r-$id',
      'is_active': 1,
    };

class FakeRegionApi extends api.LaqinoApi {
  FakeRegionApi() : super(base: 'http://127.0.0.1:9');
  final calls = <String>[];

  /// لما نحب نجرّب منطقة السيرفر قال عنها بنفسه إن ليها أبناء.
  Map<int, bool> explicitHasChildren = {};

  Map<String, dynamic> _withKids(Map<String, dynamic> row) {
    final flag = explicitHasChildren[row['id'] as int];
    if (flag == null) return row;
    return {...row, 'has_children': flag};
  }

  @override
  Future<dynamic> raw(String method, String path,
      [Map? body, Map<String, String>? headers]) async {
    calls.add('$method $path');
    if (path == '/regions') {
      // المستوى الأعلى: صف واحد بس (total: 1) — زي الإنتاج.
      return [_withKids(_row(1, 'country', 'مصر'))];
    }
    if (path == '/regions?parent_id=1') {
      return [
        _withKids(_row(28, 'governorate', '6 أكتوبر - تجربة', parent: 1)),
        _withKids(_row(26, 'governorate', 'الجيزة - تجربة',
            en: 'giza-test', parent: 1)),
        _withKids(_row(24, 'governorate', 'الشرقية - تجربة', parent: 1)),
        _withKids(_row(27, 'governorate', 'الهرم - تجربة', parent: 1)),
        _withKids(_row(2, 'governorate', 'كفر الشيخ', parent: 1)),
      ];
    }
    if (path == '/regions?parent_id=26') {
      return [
        _withKids(_row(29, 'markaz', 'الدقي - تجربة',
            en: 'dokki-test', slug: 'r-mxdcxvxx', parent: 26)),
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
  testWidgets('منتقي المنطقة: مصر ← الجيزة ← الدقي (ردود الإنتاج الحقيقية)',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeRegionApi();
    live.client = fake;
    Region? picked;
    await t.pumpWidget(host(Scaffold(
        body: RegionPickerField(value: null, onPicked: (r) => picked = r))));
    await settle(t);

    // 1) فتح الشيت: نداء الجذور من غير parent_id، وبيظهر صف مصر الوحيد.
    await t.tap(find.text('اختار منطقتك'));
    await settle(t);
    expect(fake.calls.where((c) => c.startsWith('GET /regions')).toList(),
        ['GET /regions'],
        reason: 'الفتح بينادي الجذور مرة واحدة بس (لوج الأسباب بيروح لـ/app/error)');
    expect(find.text('مصر'), findsWidgets, reason: 'الشيت فتح وفيه جذر مصر');

    // 2) مصر → المحافظات الخمسة.
    await t.tap(find.text('مصر').last);
    await settle(t);
    expect(fake.calls, contains('GET /regions?parent_id=1'),
        reason: 'الضغط على مصر لازم يسأل السيرفر عن المحافظات');
    expect(find.text('الجيزة - تجربة'), findsOneWidget,
        reason: 'قائمة المحافظات ظهرت بعد الضغط على مصر');
    expect(find.text('6 أكتوبر - تجربة'), findsOneWidget);

    // 3) الجيزة → الدقي (صف واحد level=markaz من غير has_children).
    await t.tap(find.text('الجيزة - تجربة'));
    await settle(t);
    expect(fake.calls, contains('GET /regions?parent_id=26'),
        reason: 'الضغط على المحافظة لازم يسأل السيرفر عن المراكز');
    expect(find.text('الدقي - تجربة'), findsOneWidget,
        reason: 'قائمة المراكز ظهرت — «المستوى التاني فتح»');

    // 4) الدقي → السيرفر رجّع []، يبقى دي آخر مستوى: اختيار فوري.
    await t.tap(find.text('الدقي - تجربة'));
    await settle(t);
    expect(fake.calls.where((c) => c == 'GET /regions?parent_id=29').length, 1,
        reason: 'نداء واحد بس لأبناء الدقي، مفيش إعادة محاولة على شاشة فاضية');
    expect(find.textContaining('اختر «'), findsNothing,
        reason: 'مفيش تاب تأكيد زيادة — الاختيار تم لوحده');
    expect(find.textContaining('مفيش مناطق'), findsNothing,
        reason: 'مفيش شاشة فاضية');
    expect(picked, isNotNull, reason: 'المنطقة اتاختارت من غير أي ضغطة زيادة');
    expect(picked!.id, 29);
    expect(picked!.path, contains('الجيزة - تجربة'),
        reason: 'المسار الكامل اتبنى من الـtrail');
    expect(picked!.path, contains('الدقي - تجربة'));
  });

  testWidgets('السيرفر قال has_children=false: اختيار فوري من غير أي نداء زيادة',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final fake = FakeRegionApi()..explicitHasChildren = {1: false};
    live.client = fake;
    Region? picked;
    await t.pumpWidget(host(Scaffold(
        body: RegionPickerField(value: null, onPicked: (r) => picked = r))));
    await settle(t);
    await t.tap(find.text('اختار منطقتك'));
    await settle(t);
    await t.tap(find.text('مصر').last);
    await settle(t);
    expect(picked, isNotNull, reason: 'has_children=false من السيرفر = اختيار');
    expect(picked!.id, 1);
    expect(fake.calls.where((c) => c.startsWith('GET /regions')).toList(),
        ['GET /regions'],
        reason: 'مفيش أي نداء أبناء زيادة لما السيرفر قال إنها ورقة');
  });
}
