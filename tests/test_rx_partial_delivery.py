import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""قراره 15:44 — توصيل الروشتة غير المكتملة (المفتاح rx_partial_delivery، مطفي افتراضيًا):
1) توصيل من صيدلية مقبول عرضها الجزئي 2) توصيل من صاحبة أفضل عرض جزئي بلا قبول 3) رد بحث النواقص يظهر في عروض الأب والتوصيل منه
4) نص قبول الجزئي يسمّي الزرار «ابحث عن صنف ناقص» 5) قايمة العميل تظهر search_ended بعد نهاية البحث بلا رد. والمشيتان المرجعيتان: رد كامل، وانتهاء حجز."""
import os, json, tempfile, threading, urllib.request, urllib.error, sqlite3, time
os.environ['LAQINO_DB'] = tempfile.mktemp(suffix='.db')
os.environ['LAQINO_UPLOADS'] = tempfile.mkdtemp()
import server, rx
from http.server import ThreadingHTTPServer
from imgutil import png
server.init('01000000000', 'AdminPass123')
# قرار المالك (7 ديسمبر 2026): الافتراضي بقى تلقائي (claim_mode=1 + distribution=auto).
# السيناريو ده بيبدأ من الوضع اليدوي القديم، فبيحدّد شرطه صراحةً — الفحوصات نفسها ما اتغيّرتش.
import sqlite3 as _sq3
_c = _sq3.connect(os.environ['LAQINO_DB'])
for _k, _v in (("rx_claim_mode", "0"), ("rx_distribution_mode", "manual")):
    _c.execute("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (_k, _v))
_c.commit(); _c.close()
_m = sqlite3.connect(os.environ['LAQINO_DB']); _m.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('rx_manual_review','1')"); _m.commit(); _m.close()
httpd = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=httpd.serve_forever, daemon=True).start()
BASE = 'http://127.0.0.1:%s' % httpd.server_address[1]; DB = os.environ['LAQINO_DB']

def call(method, path, data=None, token=None):
    headers = {'Content-Type': 'application/json'}
    if token: headers['Authorization'] = 'Bearer ' + token
    req = urllib.request.Request(BASE + '/api' + path, data=json.dumps(data).encode() if data is not None else None, headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=10) as r: return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        try: body = json.loads(e.read())
        except Exception: body = {}
        return e.code, body

def check(name, cond):
    print(('PASS ' if cond else 'FAIL ') + name)
    if not cond: raise SystemExit(1)

def sql(q, args=()):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    try:
        r = c.execute(q, args).fetchall(); c.commit(); return r
    finally: c.close()

def add_user(phone, name, role, region_id):
    c = server.boot_db(); salt = 'ab' * 16
    try:
        cur = c.execute('INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)', (phone, name, server.hp('password1', salt), salt, role, region_id, int(time.time())))
        uid = cur.lastrowid
        if role == 'medical_provider': c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,'عنوان الاختبار','approved',?,1)", (uid, name, region_id, int(time.time())))
        c.commit(); return uid
    finally: c.close()

def flag(v):
    c = server.boot_db(); c.execute("INSERT INTO settings(key,value) VALUES('rx_partial_delivery',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (str(v),)); c.commit(); c.close()

def set_dist(on, *pids):
    c = server.boot_db(); c.execute("UPDATE providers SET distribution_enabled=? WHERE user_id IN (%s)" % ",".join("?" * len(pids)), (on, *pids)); c.commit(); c.close()

def new_rx():
    fid = call('POST', '/files', {'data': png()}, cust)[1]['id']
    st, created = call('POST', '/medical/prescriptions', {'file_ids': [fid], 'region_id': rid, 'note': '', 'kind': 'rx'}, cust)
    assert st == 201, created
    return created['id']

def quote(rxid, tok, items, full=False):
    st, r = call('POST', f'/provider/prescriptions/{rxid}/quote', {'items': items, 'confirm_all': full}, tok)
    assert st == 200, r
    return r

def approve(rxid, pid):
    st, r = call('POST', f'/admin/rx/responses/{rxid}/{pid}/review', {'decision': 'approve'}, admin)
    assert st == 200, r

def deliver(rxid, pid):
    return call('POST', '/medical/delivery', {'source_type': 'prescription', 'source_id': rxid, 'provider_id': pid, 'dropoff_text': 'شارع البحر'}, cust)

PARTIAL = [{'name': 'دواء أ', 'qty': 1, 'unit_price': 10, 'item_status': 'available'}, {'name': 'دواء ب', 'qty': 1, 'item_status': 'unavailable'}]
FULL = [{'name': 'دواء أ', 'qty': 1, 'unit_price': 10, 'item_status': 'available'}, {'name': 'دواء ب', 'qty': 1, 'unit_price': 12, 'item_status': 'available'}]

try:
    admin = call('POST', '/login', {'phone': '01000000000', 'password': 'AdminPass123'})[1]['token']
    c = server.boot_db(); rid = int(c.execute("SELECT id FROM regions WHERE slug='eg-kfs-riyad'").fetchone()['id'])
    for k, v in [('rx_claim_mode', '1'), ('rx_routing_mode', 'automatic'), ('rx_distribution_regions', json.dumps([rid])), ('rx_claim_timeout_minutes', '10'), ('rx_total_timeout_minutes', '60'), ('rx_partial_delivery', '0')]:
        c.execute('INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value', (k, v))
    c.execute('INSERT INTO region_fees(region_id,fee) VALUES(?,20) ON CONFLICT(region_id) DO UPDATE SET fee=excluded.fee', (rid,)); c.commit(); c.close()
    cust_id = add_user('01012345678', 'عميل الاختبار', 'customer', rid)
    p1 = add_user('01011111111', 'صيدلية ألف', 'medical_provider', rid)
    p2 = add_user('01022222222', 'صيدلية باء', 'medical_provider', rid)
    cust = call('POST', '/login', {'phone': '01012345678', 'password': 'password1'})[1]['token']
    t1 = call('POST', '/login', {'phone': '01011111111', 'password': 'password1'})[1]['token']
    t2 = call('POST', '/login', {'phone': '01022222222', 'password': 'password1'})[1]['token']
    set_dist(0, p2)  # صيدلية واحدة مشاركة: بعد ردها الجزئي ينتهي البحث (ended_partial)

    # ---- مشية 1: قبول العرض الجزئي ثم طلب التوصيل
    rxA = new_rx(); quote(rxA, t1, PARTIAL); approve(rxA, p1)
    q = call('GET', f'/medical/prescriptions/{rxA}/quotes', None, cust)[1]
    check('A: search ends partial with one participating pharmacy', q['search_state'] == 'ended_partial' and q['best_partial_provider_id'] == p1)
    st, ap = call('POST', f'/medical/prescriptions/{rxA}/accept-partial', {'provider_id': p1}, cust)
    check('A: accept-partial works and its message names the missing-items button verbatim', st == 200 and 'ابحث عن صنف ناقص' in ap.get('message', ''))
    check('A: flag OFF the accept message does not promise delivery', 'توصيل' not in ap.get('message', ''))
    q0 = call('GET', f'/medical/prescriptions/{rxA}/quotes', None, cust)[1]
    check('A: quotes payload tells the client the flag is off', q0.get('partial_delivery_enabled') == False)
    st, r = deliver(rxA, p1)
    check('A: flag OFF keeps the old 409', st == 409 and 'مخوّلة' in r.get('error', ''))
    flag(1)
    st, r = deliver(rxA, p1)
    check('A: partial accepted then order: 201', st == 201 and r.get('status') == 'searching')
    check('A: access re-granted to the accepted pharmacy', len(sql('SELECT 1 FROM prescription_access WHERE prescription_id=? AND provider_id=?', (rxA, p1))) == 1)
    st, r = deliver(rxA, p1)
    check('A: second delivery for the same reply still 409', st == 409)
    rxA2 = new_rx(); quote(rxA2, t1, PARTIAL); approve(rxA2, p1)
    st, ap2 = call('POST', f'/medical/prescriptions/{rxA2}/accept-partial', {'provider_id': p1}, cust)
    check('A: flag ON the accept message promises later delivery', st == 200 and 'اطلب التوصيل لاحقًا' in ap2.get('message', ''))
    q1 = call('GET', f'/medical/prescriptions/{rxA2}/quotes', None, cust)[1]
    check('A: quotes payload tells the client the flag is on', q1.get('partial_delivery_enabled') == True)

    # ---- مشية 2: أفضل عرض جزئي بلا ضغطة قبول
    rxB = new_rx(); quote(rxB, t1, PARTIAL); approve(rxB, p1)
    st, r = deliver(rxB, p1)
    check('B: best partial then order without accepting: 201', st == 201)
    st, r = deliver(rxB, p2)
    check('B: pharmacy with no reply gets 404 not a pass', st == 404)

    # ---- مشية 3: رد بحث النواقص يظهر في عروض الأب والتوصيل منه
    rxC = new_rx(); quote(rxC, t1, PARTIAL); approve(rxC, p1)
    st, ch = call('POST', f'/medical/prescriptions/{rxC}/missing-search', {'items': [{'name': 'دواء ب', 'qty': 1}]}, cust)
    check('C: child missing-search created', st == 201 and ch.get('id'))
    child = ch['id']
    quote(child, t1, [{'name': 'دواء ب', 'qty': 1, 'unit_price': 12, 'item_status': 'available'}], full=True); approve(child, p1)
    q = call('GET', f'/medical/prescriptions/{rxC}/quotes', None, cust)[1]
    cq = [x for x in q['quotes'] if x.get('delivery_source_id') == child and x['provider_id'] == p1]
    check('C: child reply appears in the parent quotes carrying the child id', len(cq) == 1 and cq[0]['complete'])
    st, r = deliver(child, p1)  # ما يرسله العميل بعد إصلاح الواجهة: كارت رد الفرع يحمل delivery_source_id=id الفرع
    check('C: child round then order from the child reply: 201', st == 201)
    link = sql("SELECT source_id FROM medical_delivery_links WHERE order_id=(SELECT MAX(order_id) FROM medical_delivery_links WHERE provider_id=?)", (p1,))
    check('C: delivery link stored on the child id so the badge is right', link and link[0]['source_id'] == child)
    st, r = deliver(rxC, p1)
    check('C: app can still send the parent id and order from the parent reply: 201', st == 201)

    # ---- مشية 4: رد كامل ثم طلب (مرجعية — كانت شغالة)
    rxD = new_rx(); quote(rxD, t1, FULL, full=True); approve(rxD, p1)
    st, r = deliver(rxD, p1)
    check('D: full reply then order: 201', st == 201)

    # ---- بند 4: قايمة العميل بعد نهاية البحث بلا رد
    rxF = new_rx()
    call('GET', '/provider/prescriptions', None, t1)  # يفعّل عرض المطالبة على ص1
    st0 = next(x for x in call('GET', '/medical/prescriptions', None, cust)[1] if x['id'] == rxF)
    check('list keeps at_pharmacies while the search is live', st0['stage'] == 'at_pharmacies')
    # ص2 لسه مقفولة التوزيع → انتهاء حجز ص1 بلا رد ينهي البحث بلا صيدليات متبقية
    sql("UPDATE rx_claims SET expires_at=? WHERE prescription_id=? AND status='active'", (int(time.time()) - 1, rxF))
    call('GET', '/provider/prescriptions', None, t1)  # يشغّل refresh_claims
    st1 = next(x for x in call('GET', '/medical/prescriptions', None, cust)[1] if x['id'] == rxF)
    check('list shows search_ended after the search ends with no replies', st1['stage'] == 'search_ended')
    st, rr_ = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research restarts a dead search: 200 and searching again', st == 200 and rr_.get('search_state') == 'searching')
    check('research re-claims a pharmacy', len(sql("SELECT 1 FROM rx_claims WHERE prescription_id=? AND status='active'", (rxF,))) == 1)
    st2 = next(x for x in call('GET', '/medical/prescriptions', None, cust)[1] if x['id'] == rxF)
    check('list is back to at_pharmacies after research', st2['stage'] == 'at_pharmacies')
    st, _ = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research on a live search is refused: 409', st == 409)

    # ---- ناديا 4:08: حدود «ابحث تاني» — كولداون 10د + سقف 3 جولات، محفوظة في القاعدة
    # rxF استخدم جولة واحدة لحد الآن. ننهي الجولة الجديدة بسرعة (حجز منتهي) ونجرب الضغط جوه الكولداون
    sql("UPDATE rx_claims SET expires_at=? WHERE prescription_id=? AND status='active'", (int(time.time()) - 1, rxF))
    call('GET', '/provider/prescriptions', None, t1)
    st, r = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research inside the 10-minute cooldown: 429 with the wait message', st == 429 and 'استنى شوية قبل ما تبدأ بحث جديد' in r.get('error', ''))
    sql("UPDATE audit_log SET at=? WHERE action='rx.research' AND target=?", (int(time.time()) - 601, str(rxF)))
    st, r = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research after the cooldown passes: 200 (round 2)', st == 200)
    sql("UPDATE rx_claims SET expires_at=? WHERE prescription_id=? AND status='active'", (int(time.time()) - 1, rxF))
    call('GET', '/provider/prescriptions', None, t1)
    sql("UPDATE audit_log SET at=? WHERE action='rx.research' AND target=?", (int(time.time()) - 601, str(rxF)))
    st, r = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research round 3 (the last allowed): 200', st == 200)
    sql("UPDATE rx_claims SET expires_at=? WHERE prescription_id=? AND status='active'", (int(time.time()) - 1, rxF))
    call('GET', '/provider/prescriptions', None, t1)
    sql("UPDATE audit_log SET at=? WHERE action='rx.research' AND target=?", (int(time.time()) - 601, str(rxF)))
    st, r = call('POST', f'/medical/prescriptions/{rxF}/research', {}, cust)
    check('research round 4 hits the cap: 409 with the exhausted message', st == 409 and 'خلصت المحاولات' in r.get('error', ''))
    row = next(x for x in call('GET', '/medical/prescriptions', None, cust)[1] if x['id'] == rxF)
    check('list exposes research_left=0 so the client hides the button', row.get('research_left') == 0)
    check('the count is derived from the audit trail', sql("SELECT COUNT(*) n FROM audit_log WHERE action='rx.research' AND target=?", (str(rxF),))[0]['n'] == 3)

    # ---- مشية 5: انتهاء الحجز وانتقاله (مرجعية)
    set_dist(1, p2)
    add_user('01055555555', 'عميل المشية الخامسة', 'customer', rid)
    cust2 = call('POST', '/login', {'phone': '01055555555', 'password': 'password1'})[1]['token']
    def new_rx2():
        fid = call('POST', '/files', {'data': png()}, cust2)[1]['id']
        st, created = call('POST', '/medical/prescriptions', {'file_ids': [fid], 'region_id': rid, 'note': '', 'kind': 'rx'}, cust2)
        assert st == 201, created
        return created['id']
    def deliver2(rxid, pid):
        return call('POST', '/medical/delivery', {'source_type': 'prescription', 'source_id': rxid, 'provider_id': pid, 'dropoff_text': 'شارع البحر'}, cust2)
    rxE = new_rx2()
    sql("UPDATE rx_claims SET expires_at=? WHERE prescription_id=? AND status='active'", (int(time.time()) - 1, rxE))
    call('GET', '/provider/prescriptions', None, t1)  # refresh_claims: الحجز المنتهي ينتقل للتالية
    check('E: expired claim hands off to the next pharmacy', sql("SELECT provider_id FROM rx_claims WHERE prescription_id=? AND status='active'", (rxE,))[0]['provider_id'] == p2)
    quote(rxE, t2, FULL, full=True); approve(rxE, p2)
    st, r = deliver2(rxE, p2)
    check('E: after claim expiry the completing pharmacy delivers: 201', st == 201)
    st, r = deliver2(rxE, p1)
    check('E: the expired-claim pharmacy with no reply gets 404', st == 404)

    # ---- مشية 6: حارس الفلوس — رد داخل طلب سلة حي ممنوع يتطلب توصيل منفصل
    sql("""CREATE TABLE IF NOT EXISTS cart_orders(id INTEGER PRIMARY KEY, status TEXT NOT NULL DEFAULT 'searching')""")
    sql("""CREATE TABLE IF NOT EXISTS cart_rx_stops(id INTEGER PRIMARY KEY, cart_order_id INTEGER NOT NULL, provider_id INTEGER NOT NULL, prescription_id INTEGER NOT NULL, parent_prescription_id INTEGER, stop_status TEXT NOT NULL DEFAULT 'new')""")
    add_user('01066666666', 'عميل السلة', 'customer', rid)
    cust3 = call('POST', '/login', {'phone': '01066666666', 'password': 'password1'})[1]['token']
    def new_rx3():
        fid = call('POST', '/files', {'data': png()}, cust3)[1]['id']
        st, created = call('POST', '/medical/prescriptions', {'file_ids': [fid], 'region_id': rid, 'note': '', 'kind': 'rx'}, cust3)
        assert st == 201, created
        return created['id']
    def deliver3(rxid, pid):
        return call('POST', '/medical/delivery', {'source_type': 'prescription', 'source_id': rxid, 'provider_id': pid, 'dropoff_text': 'شارع البحر'}, cust3)
    def cart_stop(rxid, pid, order_status='searching', stop_status='new', parent_id=None):
        cols = [r['name'] for r in sql("PRAGMA table_info(cart_orders)")]
        if 'customer_id' in cols:
            now = int(time.time())
            sql("INSERT INTO cart_orders(customer_id,region_id,dropoff_text,delivery_code,search_started_at,created_at,updated_at,status) VALUES(?,?,?,?,?,?,?,?)", (cust3, rid, 'عنوان اختبار', '000000', now, now, now, order_status))
        else:
            sql("INSERT INTO cart_orders(status) VALUES(?)", (order_status,))
        oid = sql("SELECT MAX(id) id FROM cart_orders")[0]['id']
        cols2 = [r['name'] for r in sql("PRAGMA table_info(cart_rx_stops)")]
        if 'seq' in cols2:
            now2 = int(time.time())
            sql("INSERT INTO cart_rx_stops(cart_order_id,seq,provider_id,prescription_id,parent_prescription_id,items_json,items_total,created_at,stop_status) VALUES(?,?,?,?,?,'[]',0,?,?)", (oid, 1, pid, rxid, parent_id, now2, stop_status))
        else:
            sql("INSERT INTO cart_rx_stops(cart_order_id,provider_id,prescription_id,parent_prescription_id,stop_status) VALUES(?,?,?,?,?)", (oid, pid, rxid, parent_id, stop_status))
    flag(1)
    rxG = new_rx3(); quote(rxG, t1, FULL, full=True); approve(rxG, p1)
    cart_stop(rxG, p1)
    st, r = deliver3(rxG, p1)
    check('F: reply in a live cart order gets a clear 409', st == 409 and 'سلة' in r.get('error', ''))
    rxH = new_rx3(); quote(rxH, t1, FULL, full=True); approve(rxH, p1)
    cart_stop(rxH, p1)
    flag(0)
    st, r = deliver3(rxH, p1)
    check('F: money guard stays on with the flag OFF (no two couriers ever)', st == 409)
    flag(1)
    rxI = new_rx3(); quote(rxI, t1, FULL, full=True); approve(rxI, p1)
    cart_stop(rxI, p1, order_status='cancelled')
    st, r = deliver3(rxI, p1)
    check('F: cancelled cart order does not block: 201', st == 201)
    rxJ = new_rx3(); quote(rxJ, t1, FULL, full=True); approve(rxJ, p1)
    cart_stop(rxJ, p1, stop_status='rejected')
    st, r = deliver3(rxJ, p1)
    check('F: rejected cart stop does not block: 201', st == 201)
    rxK = new_rx3(); quote(rxK, t1, FULL, full=True); approve(rxK, p1)
    cart_stop(999999, p1, parent_id=rxK)  # وقفة لرد فرعي مربوطة بالأصل
    st, r = deliver3(rxK, p1)
    check('F: child reply in a live cart order blocks ordering the parent too: 409', st == 409)

    print('ALL RX PARTIAL DELIVERY WALKS PASSED')
finally:
    httpd.shutdown()
