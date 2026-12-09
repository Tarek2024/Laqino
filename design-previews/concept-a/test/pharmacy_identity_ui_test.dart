// صورة الصيدلية (لوجو + غلاف): بلوك في لوحة الصيدلية بيرفع عبر /files وبعدها
// POST /api/provider/identity، والعرض بيتحدّث فورًا، والإزالة بتبعت null.
//   flutter test test/pharmacy_identity_ui_test.dart
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/pharmacy_dashboard.dart';

class FakeIdentityApi extends api.LaqinoApi {
  FakeIdentityApi() : super(base: 'http://127.0.0.1:9');
  Map<String, dynamic> identity = {'id': 9, 'logo_file_id': 40, 'cover_file_id': null};
  final calls = <Map<String, dynamic>>[];
  int uploads = 0;

  @override
  Future<List> providerInquiries() async => const [];
  @override
  Future<List> providerPrescriptions() async => const [];
  @override
  Future<List> providerDeliveries() async => const [];
  @override
  Future<List> providerStockList() async => const [];
  @override
  Future<Map> providerDeliveryRequests() async => {'enabled': false, 'items': const []};
  @override
  Future<Map> providerIdentityInfo() async => identity;
  @override
  Future<int> uploadFileBase64(String dataB64) async => 700 + (++uploads);
  @override
  Future<Map> providerIdentity(
      {int? logoFileId, int? coverFileId, bool clearLogo = false, bool clearCover = false}) async {
    final body = <String, dynamic>{
      if (logoFileId != null) 'logo_file_id': logoFileId,
      if (clearLogo) 'logo_file_id': null,
      if (coverFileId != null) 'cover_file_id': coverFileId,
      if (clearCover) 'cover_file_id': null,
    };
    calls.add(body);
    identity = {...identity, ...body};
    return identity;
  }
}

Widget host(Widget w) => MaterialApp(
      key: UniqueKey(),
      theme: ThemeData(fontFamily: 'Cairo'),
      home: Directionality(textDirection: TextDirection.rtl, child: w),
    );

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<FakeIdentityApi> setup(WidgetTester t) async {
  final fl = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))
    ..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
  await fl.load();
  final f = FakeIdentityApi();
  live.client = f;
  live.active = true;
  live.userName = 'صيدلية النور';
  t.view.physicalSize = const Size(430, 2600);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  addTearDown(() => pickIdentityImage = _realPicker);
  return f;
}

final _realPicker = pickIdentityImage;

void main() {
  testWidgets('بلوك صورة الصيدلية: رفع لوجو بيحدّث العرض، وإزالة بتبعت null', (t) async {
    final f = await setup(t);
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);

    expect(find.byKey(const Key('pharmacy_identity_btn')), findsOneWidget,
        reason: 'زر الصورة ظاهر في هيدر لوحة الصيدلية');
    await t.tap(find.byKey(const Key('pharmacy_identity_btn')));
    await settle(t);

    expect(find.text('صورة الصيدلية'), findsOneWidget);
    expect(find.byKey(const Key('pharmacy_logo_preview')), findsOneWidget,
        reason: 'اللوجو الحالي (40) معروض');

    // رفع لوجو جديد
    pickIdentityImage =
        () async => XFile.fromData(Uint8List.fromList([1, 2, 3, 4]), name: 'logo.png');
    await t.tap(find.byKey(const Key('pharmacy_logo_change')));
    await settle(t);

    expect(f.uploads, 1, reason: 'الصورة اترفعت على /files');
    expect(f.calls.last, {'logo_file_id': 701},
        reason: 'وبعدها الربط بالصيدلية بنفس الـfile id');
    expect(find.byKey(const Key('pharmacy_logo_preview')), findsOneWidget,
        reason: 'العرض اتحدّث فورًا من غير إعادة تشغيل');

    // إزالة اللوجو
    await t.tap(find.byKey(const Key('pharmacy_logo_remove')));
    await settle(t);

    expect(f.calls.last, {'logo_file_id': null},
        reason: 'الإزالة بتبعت null صريح، مش مفتاح غائب');
    expect(find.byKey(const Key('pharmacy_logo_preview')), findsNothing,
        reason: 'المعاينة اختفت بعد الإزالة');
    expect(find.byKey(const Key('pharmacy_logo_change')), findsOneWidget,
        reason: 'لسه فيه طريق يرفع صورة تانية');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  testWidgets('الصورة بتتعرض من مسار معاينة المزوّد مش المسار العام اللي بيتطلب اعتماد',
      (t) async {
    await setup(t);
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);

    final avatar = t.widget<Image>(find.descendant(of: find.byKey(const Key('pharmacy_logo_avatar')), matching: find.byType(Image)));
    final url = (avatar.image as NetworkImage).url;
    expect(url, contains('/api/provider/identity/images/40'),
        reason: 'الهيدر بيستخدم معاينة المزوّد (بتخدم قبل الاعتماد)');
    expect(url.contains('/api/medical/pharmacies/'), isFalse,
        reason: 'المسار العام بيتطلب status=approved فمينفعش هنا');

    await t.tap(find.byKey(const Key('pharmacy_identity_btn')));
    await settle(t);
    final preview = t.widget<Image>(find.descendant(of: find.byKey(const Key('pharmacy_logo_preview')), matching: find.byType(Image)));
    expect((preview.image as NetworkImage).url,
        contains('/api/provider/identity/images/40'),
        reason: 'نفس المسار في شيت «صورة الصيدلية»');

    pickIdentityImage =
        () async => XFile.fromData(Uint8List.fromList([1, 2, 3]), name: 'new.png');
    await t.tap(find.byKey(const Key('pharmacy_logo_change')));
    await settle(t);
    final after = t.widget<Image>(find.descendant(of: find.byKey(const Key('pharmacy_logo_preview')), matching: find.byType(Image)));
    expect((after.image as NetworkImage).url,
        contains('/api/provider/identity/images/701'),
        reason: 'الصورة الجديدة بتظهر فورًا من غير انتظار الاعتماد');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });

  // عيب 8 ديسمبر 2026: اللوجو/الغلاف ما كانوش بيظهروا في لوحة الصيدلية، لأن
  // netImage بيرجع CachedNetworkImageProvider من غير هيدر توكن و
  // /api/provider/identity/images/<fid> بيرجّع 401 من غيره. الإصلاح:
  // Live.authImage = NetworkImage بهيدر Authorization Bearer.
  testWidgets('اللوجو والغلاف بيتطلبوا بالتوكن — مسار المزوّد بيرجّع 401 من غيره',
      (t) async {
    final f = await setup(t);
    f.token = 'tok-identity';
    await t.pumpWidget(host(const PharmacyDashboardScreen()));
    await settle(t);

    final avatar = t.widget<Image>(find.descendant(
        of: find.byKey(const Key('pharmacy_logo_avatar')),
        matching: find.byType(Image)));
    final provider = avatar.image as NetworkImage;
    expect(provider.url, contains('/api/provider/identity/images/40'),
        reason: 'مسار معاينة المزوّد (بيخدم قبل الاعتماد)');
    expect(provider.headers?['Authorization'], 'Bearer tok-identity',
        reason: 'من غير الهيدر السيرفر بيرجّع 401 واللوجو ما بيظهرش في الهيدر');

    await t.tap(find.byKey(const Key('pharmacy_identity_btn')));
    await settle(t);

    final preview = t.widget<Image>(find.descendant(
        of: find.byKey(const Key('pharmacy_logo_preview')),
        matching: find.byType(Image)));
    final previewProvider = preview.image as NetworkImage;
    expect(previewProvider.url, contains('/api/provider/identity/images/40'));
    expect(previewProvider.headers?['Authorization'], 'Bearer tok-identity',
        reason: 'نفس التوكن في شيت «صورة الصيدلية»');

    // الصورة الجديدة بعد الرفع كمان بتتطلب بالتوكن.
    pickIdentityImage =
        () async => XFile.fromData(Uint8List.fromList([9, 9, 9]), name: 'new.png');
    await t.tap(find.byKey(const Key('pharmacy_logo_change')));
    await settle(t);
    final after = t.widget<Image>(find.descendant(
        of: find.byKey(const Key('pharmacy_logo_preview')),
        matching: find.byType(Image)));
    final afterProvider = after.image as NetworkImage;
    expect(afterProvider.url, contains('/api/provider/identity/images/701'));
    expect(afterProvider.headers?['Authorization'], 'Bearer tok-identity');

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  });
}
