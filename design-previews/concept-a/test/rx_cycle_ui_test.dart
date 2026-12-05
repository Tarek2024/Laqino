// Connected verification of the prescription cycle (customer + pharmacy).
// Self-contained: setUpAll starts tools/rx_test_server.py (temp DB, auto distribution,
// 2 enrolled pharmacies) on a free port and reads its seed from stdout; tearDownAll kills it.
// Needs python3 on PATH. No manual preparation.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:laqino_api/laqino_api.dart' as api;
import 'package:concept_a/live.dart';
import 'package:concept_a/data.dart';
import 'package:concept_a/screens/rx_customer.dart';
import 'package:concept_a/screens/rx_pharmacy.dart';

class RealZoneClient extends http.BaseClient {
  final Zone zone;
  final http.Client inner = http.Client();
  RealZoneClient(this.zone);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) => zone.run(() => inner.send(r));
}

Widget app(Widget w) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: w));
/// Lets chained real HTTP calls finish: alternate real delays with fake-clock pumps.
Future<void> wait(WidgetTester t, [int ms = 1200]) async {
  for (var i = 0; i < 10; i++) {
    await t.runAsync(() => Future.delayed(Duration(milliseconds: ms ~/ 4)));
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Waits (real time) until [f] matches, up to ~15s, so slow machines do not make the test flaky.
Future<void> until(WidgetTester t, Finder f) async {
  for (var i = 0; i < 10 && f.evaluate().isEmpty; i++) {
    await wait(t, 1500);
  }
}

/// Hosts one pharmacy prescription card, re-reading the provider list after every action like the dashboard does.
class ProviderHost extends StatefulWidget {
  final api.LaqinoApi client;
  final int rxId;
  const ProviderHost(this.client, this.rxId, {super.key});
  @override
  State<ProviderHost> createState() => _PH();
}

class _PH extends State<ProviderHost> {
  Map? rx;
  Future<void> load() async {
    final l = await widget.client.providerPrescriptions();
    final m = l.cast<Map>().where((x) => x['id'] == widget.rxId);
    if (mounted) setState(() => rx = m.isEmpty ? null : m.first);
  }

  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  Widget build(BuildContext c) {
    live.client = widget.client;
    return Scaffold(
        body: SingleChildScrollView(
            child: rx == null
                ? const Text('GONE', key: Key('gone'))
                : RxProviderBody(key: const ValueKey('b'), rx: rx!, onChanged: load)));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String url;
  late Map seedData;
  Process? srv;
  setUpAll(() async {
    final sock = await ServerSocket.bind('127.0.0.1', 0);
    final port = sock.port;
    await sock.close();
    srv = await Process.start('python3', ['../../tools/rx_test_server.py'],
        environment: {'LAQINO_WA_VERIFY': '0', 'PORT': '$port'});
    final ready = Completer<void>();
    srv!.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (l.startsWith('SEED ')) seedData = jsonDecode(l.substring(5)) as Map;
      if (l == 'READY' && !ready.isCompleted) ready.complete();
    });
    srv!.stderr.drain();
    await ready.future.timeout(const Duration(seconds: 60));
    url = 'http://127.0.0.1:$port';
  });
  tearDownAll(() => srv?.kill());
  testWidgets('prescription cycle: upload, offer, claim, quote, customer detail, delivery', (t) async {
    HttpOverrides.global = null;
    t.view.physicalSize = const Size(900, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final seed = seedData;
    final rz = (await t.runAsync(() async => Zone.current))!;
    api.LaqinoApi mk() => api.LaqinoApi(base: url, client: RealZoneClient(rz));
    final cust = mk(), pa = mk(), pb = mk(), admin = mk();
    await t.runAsync(() async {
      await cust.login(seed['cust'][0], seed['cust'][1]);
      await pa.login(seed['a'][0], seed['a'][1]);
      await pb.login(seed['b'][0], seed['b'][1]);
      await admin.login(seed['admin'][0], seed['admin'][1]);
    });
    live.client = cust;
    live.currentRegion = Region(seed['region'], 'منطقة', level: 0);

    // 1) customer uploads through the real screen (1 image, kind rx, note)
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');
    final up = ValueNotifier<bool?>(null);
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (c) => Directionality(
                textDirection: TextDirection.rtl,
                child: Scaffold(
                    body: ElevatedButton(
                        key: const Key('open'),
                        onPressed: () async => up.value = await Navigator.push<bool>(
                            c, MaterialPageRoute(builder: (_) => Directionality(textDirection: TextDirection.rtl, child: RxUploadScreen(initialFiles: [XFile.fromData(png, name: 'a.png', mimeType: 'image/png')])))),
                        child: const Text('o')))))));
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('rx_note')), 'اختبار');
    await t.tap(find.byKey(const Key('rx_submit')));
    await wait(t, 1500);
    await wait(t, 1500);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(up.value, true, reason: 'upload screen should close after 201');
    final list = (await t.runAsync(() => cust.prescriptions()))!;
    expect(list.length, 1);
    final rxId = list.first.id;
    expect(list.first.imageIds.length, 1);

    // 2) auto mode: both enrolled pharmacies see an OPEN offer; pharmacy A accepts via the card
    final la = (await t.runAsync(() => pa.providerPrescriptions()))!.cast<Map>();
    final lb = (await t.runAsync(() => pb.providerPrescriptions()))!.cast<Map>();
    expect(la.first['offer_state'], 'open');
    expect(lb.first['offer_state'], 'open');
    await t.pumpWidget(app(ProviderHost(pa, rxId, key: UniqueKey())));
    await wait(t);
    expect(find.byKey(const Key('rx_offer_box')), findsOneWidget);
    await t.tap(find.byKey(Key('rx_accept_$rxId')));
    await wait(t, 1500);
    await until(t, find.byKey(const Key('rx_claim_box')));
    // نص صندوق الحجز الحالي جوه الصندوق نفسه (مع العدّاد). قبل كده كان
    // بيدوّر على نص الرسالة السريعة «تم الحجز لمدة …» اللي بتظهر لحظة القبول
    // وتختفي، فكان بيفشل بعد ما الصندوق اتغيّر لنص فيه عدّاد.
    await until(t, find.textContaining('تم الحجز لصيدليتك'));
    expect(find.textContaining('تم الحجز لصيدليتك'), findsWidgets);
    expect(find.byKey(const Key('rx_claim_box')), findsOneWidget);
    // B no longer sees it (taken)
    final lb2 = (await t.runAsync(() => pb.providerPrescriptions()))!.cast<Map>();
    expect(lb2.where((x) => x['id'] == rxId && x['offer_state'] == 'open'), isEmpty);

    // 3) A sends a FULL itemised quote through the form
    await t.enterText(find.byKey(Key('rx_q_name_${rxId}_0')), 'باراسيتامول');
    await t.enterText(find.byKey(Key('rx_q_qty_${rxId}_0')), '2');
    await t.enterText(find.byKey(Key('rx_q_price_${rxId}_0')), '20');
    await t.ensureVisible(find.byKey(Key('rx_q_full_$rxId')));
    await t.pump();
    await t.tap(find.byKey(Key('rx_q_full_$rxId')));
    await wait(t, 1500);
    expect(find.textContaining('تم إرسال الروشتة كاملة'), findsWidgets);
    expect(find.textContaining('الإجمالي 40'), findsWidgets);
    expect(find.byKey(const Key('rx_done_box')), findsOneWidget);

    // 4) customer detail screen: stage, quote card, detail, delivery request
    live.client = cust;
    await t.pumpWidget(app(RxDetailScreen(id: rxId)));
    await wait(t, 1500);
    await t.pump();
    expect(find.byKey(Key('rx_quote_${seed['a'][2]}')), findsOneWidget);
    expect(find.textContaining('صيدلية a'), findsWidgets);
    await t.tap(find.byKey(Key('rx_quote_${seed['a'][2]}')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('rx_quote_total')), findsOneWidget);
    expect(((t.widget(find.byKey(const Key('rx_quote_total'))) as dynamic).data), '40 ج');
    expect(find.byKey(const Key('rx_quote_delivery')), findsOneWidget);
    await t.tap(find.byKey(const Key('rx_quote_delivery')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('rx_delivery_address')), 'شارع التحرير 5');
    await t.tap(find.byKey(const Key('rx_delivery_send')));
    await wait(t, 1500);
    final dels = (await t.runAsync(() => pa.raw('GET', '/provider/deliveries'))) as List;
    expect(dels.length, 1, reason: 'delivery order created from the reply');
  });

  testWidgets('partial path: partial send_mode, decline, accept-partial, remaining, missing-search, children, close, delete image', (t) async {
    HttpOverrides.global = null;
    t.view.physicalSize = const Size(900, 3200);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final seed = seedData;
    final rz = (await t.runAsync(() async => Zone.current))!;
    api.LaqinoApi mk() => api.LaqinoApi(base: url, client: RealZoneClient(rz));
    final cust = mk(), pa = mk(), pb = mk();
    await t.runAsync(() async {
      await cust.login(seed['cust'][0], seed['cust'][1]);
      await pa.login(seed['a'][0], seed['a'][1]);
      await pb.login(seed['b'][0], seed['b'][1]);
    });
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');
    final rxId = (await t.runAsync(() async {
      final f = await cust.uploadFileBase64(base64Encode(png));
      return (await cust.createPrescription(fileIds: [f], regionId: seed['region'], note: 'جزئي'))['id'] as int;
    }))!;

    // pharmacy A: accept then send PARTIAL through the UI
    await t.pumpWidget(app(ProviderHost(pa, rxId, key: UniqueKey())));
    await wait(t);
    await t.tap(find.byKey(Key('rx_accept_$rxId')));
    await wait(t, 1500);
    await t.enterText(find.byKey(Key('rx_q_name_${rxId}_0')), 'دواء متاح');
    await t.enterText(find.byKey(Key('rx_q_qty_${rxId}_0')), '1');
    await t.enterText(find.byKey(Key('rx_q_price_${rxId}_0')), '30');
    await t.ensureVisible(find.byKey(Key('rx_q_partial_$rxId')));
    await t.pump();
    await t.tap(find.byKey(Key('rx_q_partial_$rxId')));
    await wait(t, 1500);
    await wait(t, 1500);
    expect(find.textContaining('تم إرسال المتاح'), findsWidgets);
    expect(find.textContaining('الإجمالي 30'), findsWidgets);

    // pharmacy B: decline through the UI (confirm dialog)
    final lb = (await t.runAsync(() => pb.providerPrescriptions()))!.cast<Map>().where((x) => x['id'] == rxId).toList();
    expect(lb, isNotEmpty, reason: 'B gets the offer again after A answered partially');
    expect(lb.first['offer_state'], 'open');
    await t.pumpWidget(app(ProviderHost(pb, rxId, key: UniqueKey())));
    await wait(t);
    await t.tap(find.byKey(Key('rx_decline_$rxId')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('rx_decline_ok')));
    await wait(t, 1500);
    expect(find.byKey(const Key('gone')), findsOneWidget, reason: 'declined: the request leaves the pharmacy list');
    expect((await t.runAsync(() => pb.providerPrescriptions()))!.cast<Map>().where((x) => x['id'] == rxId), isEmpty);

    // customer: search ended with a partial; accept it
    live.client = cust;
    await t.pumpWidget(app(RxDetailScreen(id: rxId)));
    await wait(t, 1500);
    expect(find.byKey(const Key('rx_accept_partial')), findsOneWidget, reason: 'best partial offer is shown with the accept button');
    expect(find.textContaining('أفضل عرض جزئي'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('rx_accept_partial')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_accept_partial')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('rx_confirm_ok')));
    await wait(t, 1800);
    expect(find.textContaining('قبلت هذا العرض'), findsOneWidget);
    final q = (await t.runAsync(() => cust.prescriptionQuotes(rxId)))!;
    expect(q['search_state'], 'partial_accepted');

    // missing-search by typed name through the dialog
    await t.ensureVisible(find.byKey(const Key('rx_missing')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_missing')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.enterText(find.byKey(const Key('rx_missing_name')), 'صنف ناقص');
    await t.enterText(find.byKey(const Key('rx_missing_qty')), '2');
    await t.tap(find.byKey(const Key('rx_missing_send')));
    await wait(t, 2000);
    final kids = (await t.runAsync(() => cust.raw('GET', '/medical/prescriptions/$rxId/children'))) as dynamic;
    expect((kids is Map ? kids['children'] ?? kids['items'] ?? [] : kids as List).length, 1, reason: 'child search created on the server');
    await wait(t, 1500);
    expect(find.textContaining('عمليات البحث السابقة عن النواقص'), findsOneWidget);

    // delete the (only) image: the server closes the prescription
    await t.ensureVisible(find.byKey(const Key('rx_close')));
    final img = (await t.runAsync(() => cust.prescriptions()))!.firstWhere((r) => r.id == rxId).imageIds.first;
    await t.ensureVisible(find.byKey(Key('rx_delimg_$img')));
    await t.pump();
    await t.tap(find.byKey(Key('rx_delimg_$img')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('rx_confirm_ok')));
    await wait(t, 1800);
    final after = (await t.runAsync(() => cust.prescriptions()))!.firstWhere((r) => r.id == rxId);
    expect(after.status, 'closed');
  });

  testWidgets('close button closes the prescription (server state)', (t) async {
    HttpOverrides.global = null;
    t.view.physicalSize = const Size(900, 3000);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
    final seed = seedData;
    final rz = (await t.runAsync(() async => Zone.current))!;
    final cust = api.LaqinoApi(base: url, client: RealZoneClient(rz));
    await t.runAsync(() => cust.login(seed['cust'][0], seed['cust'][1]));
    final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC');
    final rxId = (await t.runAsync(() async {
      final f = await cust.uploadFileBase64(base64Encode(png));
      return (await cust.createPrescription(fileIds: [f], regionId: seed['region'], kind: 'item'))['id'] as int;
    }))!;
    live.client = cust;
    await t.pumpWidget(app(RxDetailScreen(id: rxId)));
    await wait(t, 1500);
    expect(find.textContaining('صورة صنف #'), findsOneWidget, reason: 'kind=item is labelled like the web');
    await t.ensureVisible(find.byKey(const Key('rx_close')));
    await t.pump();
    await t.tap(find.byKey(const Key('rx_close')));
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('rx_confirm_ok')));
    await wait(t, 1800);
    expect((await t.runAsync(() => cust.prescriptions()))!.firstWhere((r) => r.id == rxId).status, 'closed');
  });
}
