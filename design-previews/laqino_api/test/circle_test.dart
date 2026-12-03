// Circle API test against a LOCAL seeded backend (never the test/prod server):
//   API_URL=http://127.0.0.1:8099 CIRCLE_DB=/tmp/lb/t.db dart test test/circle_test.dart
import 'dart:convert';
import 'dart:io';
import 'package:laqino_api/laqino_api.dart';
import 'package:test/test.dart';

String _seed(List<String> a) {
  final r = Process.runSync('python3', ['test/circle_seed.py', ...a]);
  if (r.exitCode != 0) throw StateError('seed failed: ${r.stderr}');
  return '${r.stdout}';
}

void main() {
  final url = Platform.environment['API_URL'];
  final db = Platform.environment['CIRCLE_DB'];
  final skip = (url == null || db == null) ? 'set API_URL and CIRCLE_DB to a local test instance' : null;
  late LaqinoApi a, b;
  late List codes;
  late int reqId;
  final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;

  Future<LaqinoApi> mk(String phone) async {
    final c = LaqinoApi(base: url);
    await c.register(phone, 'مستخدم', 'password1');
    await c.login(phone, 'password1');
    return c;
  }

  setUpAll(() async {
    if (skip != null) return;
    codes = (jsonDecode(_seed(['setup', db!, url!])) as Map)['codes'] as List;
    a = await mk('0111${(stamp + 1).toString().padLeft(7, '0')}');
    b = await mk('0112${(stamp + 2).toString().padLeft(7, '0')}');
  });

  test('community status (public) is on', () async {
    expect(await LaqinoApi(base: url).communityEnabledOnServer(), isTrue);
  }, skip: skip);

  test('circleMe before join -> 403 with Arabic message', () async {
    try { await a.circleMe(); fail('should throw'); } on ApiError catch (e) { expect(e.status, 403); expect(e.message, contains('تنضم')); }
  }, skip: skip);

  test('circleJoin bad code -> error; good codes join both', () async {
    try { await a.circleJoin('BADCODE', 'جار أ'); fail('x'); } on ApiError catch (e) { expect(e.status, anyOf(400, 404)); }
    await a.circleJoin('${codes[0]}', 'جار أ$stamp', gender: 'm');
    await b.circleJoin('${codes[1]}', 'جار ب$stamp', gender: 'm');
    final me = await a.circleMe();
    expect(me['nickname'], 'جار أ$stamp');
    expect(me['stage'], 'basic');
  }, skip: skip);

  test('circleAreas + circleTemplates', () async {
    expect((await a.circleAreas()), isNotEmpty);
    final t = (await a.circleTemplates()).cast<Map>();
    expect(t, isNotEmpty);
    expect(t.first['fields'], isA<List>());
  }, skip: skip);

  test('circleCreateRequest (+idempotent key) and circleRequests/circleRequest', () async {
    final t = (await a.circleTemplates()).cast<Map>().firstWhere((x) => x['women_only'] != true);
    final data = {for (final f in (t['fields'] as List).cast<Map>()) f['key']: f['type'] == 'number' ? '5' : (f['type'] == 'select' ? (f['options'] as List).first : 'تفاصيل تجريبية')};
    final r = await a.circleCreateRequest({'template_id': t['id'], 'data': data, 'budget': 30, 'request_key': 'k$stamp'});
    reqId = r['id'] as int;
    final again = await a.circleCreateRequest({'template_id': t['id'], 'data': data, 'budget': 30, 'request_key': 'k$stamp'});
    expect(again['id'], reqId);
    expect((await a.circleRequests(mine: true)).any((x) => (x as Map)['id'] == reqId), isTrue);
    final one = await a.circleRequest(reqId);
    expect(one['is_mine'], isTrue);
    expect(one['status'], 'open');
  }, skip: skip);

  test('circleAsk (b) / circleReply (a) show up in messages', () async {
    await b.circleAsk(reqId, 'ممكن توضح؟');
    await a.circleReply(reqId, 'أكيد');
    final msgs = ((await a.circleRequest(reqId))['messages'] as List).cast<Map>();
    expect(msgs.map((m) => m['kind']), containsAll(['ask', 'reply']));
  }, skip: skip);

  test('circleAccept before ID approval -> 403; after -> ok; owner cannot accept own', () async {
    try { await b.circleAccept(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 403); }
    _seed(['activate', db!, 'جار ب$stamp']);
    try { await a.circleAccept(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 403); }
    await b.circleAccept(reqId);
    expect((await a.circleRequest(reqId))['status'], 'accepted');
    try { await a.circleCancel(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 409); }
  }, skip: skip);

  test('circleCode (owner only, shown once), circleRegenCode', () async {
    try { await b.circleCode(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 403); }
    final c1 = (await a.circleCode(reqId))['code'];
    expect('$c1', matches(RegExp(r'^\d{4}$')));
    try { await a.circleCode(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 409); }
    final c2 = (await a.circleRegenCode(reqId))['code'];
    expect('$c2', matches(RegExp(r'^\d{4}$')));
    // wrong code is rejected, then right code delivers
    try { await b.circleDeliver(reqId, c2 == '0000' ? '1111' : '0000'); fail('x'); } on ApiError catch (e) { expect(e.status, anyOf(400, 403, 423)); }
    final r = await b.circleDeliver(reqId, '$c2');
    expect(r['status'], 'delivered');
  }, skip: skip);

  test('circleConfirm (owner) -> confirmed; trust events appear', () async {
    try { await b.circleConfirm(reqId); fail('x'); } on ApiError catch (e) { expect(e.status, 403); }
    expect((await a.circleConfirm(reqId))['status'], 'confirmed');
    final tr = await a.circleTrust();
    expect(tr['total'], isA<num>());
    expect(tr['events'], isA<List>());
  }, skip: skip);

  test('circleReport + circleReports', () async {
    await b.circleReport(reqId, 'other', 'اختبار بلاغ');
    expect((await b.circleReports()), isNotEmpty);
  }, skip: skip);

  test('circlePenalties / circleAppeals (empty lists for clean member)', () async {
    expect(await a.circlePenalties(), isEmpty);
    expect(await a.circleAppeals(), isEmpty);
  }, skip: skip);

  test('circleInvites + circleCreateInvite', () async {
    final before = ((await b.circleMe())['invites_left'] as num).toInt();
    final inv = await b.circleCreateInvite();
    expect('${inv['code']}', isNotEmpty);
    expect((await b.circleInvites()).cast<Map>().any((x) => x['code'] == inv['code']), isTrue);
    expect(((await b.circleMe())['invites_left'] as num).toInt(), before - 1);
  }, skip: skip);

  test('circleUploadIdImage + circleSubmitIdDocs (3 images) -> pending', () async {
    // tiny valid PNG
    const png = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';
    final t = <String>[];
    for (var i = 0; i < 3; i++) {
      // distinct bytes per image: append different trailing text is not valid; use 3 uploads (server issues distinct tokens)
      t.add(await a.circleUploadIdImage(png));
    }
    final r = await a.circleSubmitIdDocs(t[0], t[1], t[2]);
    expect(r['id_status'], 'pending');
    expect((await a.circleMe())['id_status'], 'pending');
  }, skip: skip);
  test('members list shows area neighbours (nickname/title only)', () async {
    final m = await a.circleMembers();
    expect(m, isNotEmpty);
    expect((m.first as Map).keys.toSet(), {'nickname', 'title', 'joined_at'});
  }, skip: skip);
}
