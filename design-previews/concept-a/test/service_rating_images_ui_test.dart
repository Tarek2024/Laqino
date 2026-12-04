// Group 10: service ratings (edit/delete/report) + request images (real server).
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/screens/service_requests_live.dart';

const _png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

void main() {
  final url = Platform.environment['API_URL'];
  testWidgets('تقييم الخدمة: تعديل/حذف + بلاغ المقدم + صور الطلب', (t) async {
    if (url == null) return;
    HttpOverrides.global = null;
    final fl = FontLoader('Cairo')..addFont(rootBundle.load('assets/fonts/Cairo-Regular.ttf'))..addFont(rootBundle.load('assets/fonts/Cairo-Bold.ttf'));
    await fl.load();
    final c = api.LaqinoApi(base: url);
    final owner = api.LaqinoApi(base: url);
    late int rid, rid2;
    await t.runAsync(() async {
      final db = '/tmp/gaptest/t.db';
      ProcessResult q(String sql) => Process.runSync('sqlite3', [db, sql]);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      q("delete from throttle; delete from service_rating_reports; delete from service_ratings; delete from service_requests where type_id=901; insert or ignore into service_types(id,name_ar,name_norm,is_active) values(901,'سباكة اختبار','سباكه اختبار',1);"
        "insert or ignore into service_providers(id,name_ar,name_norm,type_id,region_id,is_published,created_at,updated_at,owner_user_id) values(901,'فني الاختبار','فني الاختبار',901,3,1,$now,$now,246);"
        "insert into service_requests(user_id,type_id,region_id,description,status,created_at,updated_at,provider_id) values(245,901,3,'طلب خدمة منتهي للاختبار','done',$now,$now,901);");
      rid = int.parse((q('select max(id) from service_requests').stdout as String).trim());
      q("insert into service_requests(user_id,type_id,region_id,description,status,created_at,updated_at) values(245,901,3,'طلب مفتوح للصور','open',$now,$now);");
      rid2 = int.parse((q('select max(id) from service_requests').stdout as String).trim());
      await c.login('01199200001', 'password1');
      await owner.login('01199200011', 'password1');
    });
    live.client = c;
    live.active = true;
    t.view.physicalSize = const Size(430, 3000);
    t.view.devicePixelRatio = 1.0;
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }
    Widget app(Widget w) => MaterialApp(theme: ThemeData(fontFamily: 'Cairo'), home: Directionality(textDirection: TextDirection.rtl, child: w));
    // تقييم بتعليق من الشاشة
    await t.pumpWidget(app(ServiceRequestDetailPage(id: rid)));
    await settle();
    await t.enterText(find.byKey(const Key('svc_rate_comment')), 'شغل ممتاز');
    await t.tap(find.byKey(const Key('svc_rate_4')));
    await settle();
    expect(find.byKey(const Key('svc_my_rating')), findsOneWidget);
    await t.runAsync(() async {
      final d = await c.serviceRequest(rid);
      expect((d['rating'] as Map)['stars'], 4);
      expect((d['rating'] as Map)['comment'], 'شغل ممتاز');
    });
    // تعديل
    await t.tap(find.byKey(const Key('svc_rate_edit')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('svc_edit_star_2')));
    await t.pump();
    await t.enterText(find.byKey(const Key('svc_edit_comment')), 'اتغير رأيي');
    await t.tap(find.byKey(const Key('svc_edit_save')));
    await settle();
    await t.runAsync(() async {
      final d = await c.serviceRequest(rid);
      expect((d['rating'] as Map)['stars'], 2);
      expect((d['rating'] as Map)['comment'], 'اتغير رأيي');
    });
    // بلاغ المقدم
    live.client = owner;
    await t.pumpWidget(app(const ServiceJobsPage()));
    await settle();
    final rt = await t.runAsync(() => owner.myServiceRatings());
    final gid = ((rt!.first as Map)['id'] as num).toInt();
    expect(find.byKey(Key('svc_rating_$gid')), findsOneWidget);
    await t.ensureVisible(find.byKey(Key('svc_rating_report_$gid')));
    await t.tap(find.byKey(Key('svc_rating_report_$gid')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(find.byKey(const Key('svc_report_reason')), 'تقييم مش حقيقي');
    await t.tap(find.byKey(const Key('svc_report_send')));
    await settle();
    final rt2 = await t.runAsync(() => owner.myServiceRatings());
    expect((rt2!.first as Map)['my_report'], isNotNull);
    // حذف التقييم
    live.client = c;
    await t.pumpWidget(app(ServiceRequestDetailPage(id: rid)));
    await settle();
    await t.tap(find.byKey(const Key('svc_rate_delete')));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byKey(const Key('confirm_yes')));
    await settle();
    await t.runAsync(() async {
      final d = await c.serviceRequest(rid);
      expect(d['rating'], isNull);
    });
    // صور
    await t.runAsync(() async {
      final u = await c.uploadServiceRequestImage(rid2, _png);
      expect((u['images'] as List).length, 1);
    });
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(ServiceRequestDetailPage(id: rid2)));
    await settle();
    expect(find.byKey(const Key('svc_images_card')), findsOneWidget);
    final fid = await t.runAsync(() async => ((await c.serviceRequest(rid2))['images'] as List).first as int);
    expect(find.byKey(Key('svc_img_del_$fid')), findsOneWidget);
    await t.tap(find.byKey(Key('svc_img_del_$fid')));
    await settle();
    await t.runAsync(() async => expect(((await c.serviceRequest(rid2))['images'] as List), isEmpty));
  });
}
