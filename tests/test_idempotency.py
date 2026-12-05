import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""idempotency: نفس المفتاح = نفس الرد بلا صف جديد؛ مفتاح مختلف أو غياب المفتاح = السلوك القديم؛
حجز شغال = 409، وحجز قديم (فشل قبل الحفظ) بيتحرر. المسارات: /api/courier/topups و/api/delivery/orders."""
import json, os, tempfile, threading, time, urllib.error, urllib.request
DB = tempfile.mktemp(suffix='.db'); UP = tempfile.mkdtemp(prefix='idem-')
os.environ['LAQINO_DB'] = DB; os.environ['LAQINO_UPLOADS'] = UP
import server, idempotency
from http.server import ThreadingHTTPServer
server.init('01000000000', 'AdminPass123')
srv = ThreadingHTTPServer(('127.0.0.1', 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
base = 'http://127.0.0.1:%d' % srv.server_address[1]


def call(m, p, data=None, tok=None, headers=None):
    hd = {'Content-Type': 'application/json'}; hd.update(headers or {})
    if tok: hd['Authorization'] = 'Bearer ' + tok
    r = urllib.request.Request(base + p, json.dumps(data).encode() if data is not None else None, hd, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x:
            return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except ValueError: return e.code, None


def mkuser(phone, name, role, region=None):
    c = server.db(); salt = 'b' * 32
    uid = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                    (phone, name, server.hp('password1', salt), salt, role, region, int(time.time()))).lastrowid
    if role == 'courier':
        c.execute("INSERT INTO couriers(user_id,status,is_available,vehicle_type,region_id,created_at) VALUES(?, 'approved',1,'motorcycle',?,?)", (uid, region, int(time.time())))
    c.commit(); c.close(); return uid


def login(phone, pw):
    return call('POST', '/api/login', {'phone': phone, 'password': pw})[1]['token']


c = server.db()
rid = (c.execute("SELECT id FROM regions WHERE is_active=1 AND level='markaz' ORDER BY id LIMIT 1").fetchone()
       or c.execute("SELECT id FROM regions WHERE is_active=1 ORDER BY id LIMIT 1").fetchone())['id']
c.close()
cust_uid = mkuser('01000000022', 'عميل', 'customer', rid); cust = login('01000000022', 'password1')
cour_uid = mkuser('01000000033', 'مندوب', 'courier', rid); cour = login('01000000033', 'password1')
cour2_uid = mkuser('01000000044', 'مندوب٢', 'courier', rid); cour2 = login('01000000044', 'password1')


def count(sql, args=()):
    c = server.db(); n = c.execute(sql, args).fetchone()[0]; c.close(); return n


# ---- 1) طلب شحن: نفس الهيدر مرتين = صف واحد ونفس الرد ----
H = {'Idempotency-Key': 'topup-key-0001'}
st1, r1 = call('POST', '/api/courier/topups', {'amount': 100, 'transfer_ref': 'REF-1001'}, tok=cour, headers=H)
assert st1 == 201 and r1['id'], (st1, r1)
st2, r2 = call('POST', '/api/courier/topups', {'amount': 100, 'transfer_ref': 'REF-1001'}, tok=cour, headers=H)
assert st2 == 201 and r2 == r1, (st2, r2, r1)
assert count("SELECT COUNT(*) FROM topup_requests") == 1, "نفس المفتاح عمل أكتر من طلب"

# ---- 2) نفس المفتاح لمستخدم تاني = طلب مستقل ----
st3, r3 = call('POST', '/api/courier/topups', {'amount': 100, 'transfer_ref': 'REF-1002'}, tok=cour2, headers=H)
assert st3 == 201 and r3['id'] != r1['id'], (st3, r3)
assert count("SELECT COUNT(*) FROM topup_requests") == 2

# ---- 3) غياب المفتاح = السلوك القديم (طلبين) ----
call('POST', '/api/courier/topups', {'amount': 50, 'transfer_ref': 'REF-2001'}, tok=cour)
call('POST', '/api/courier/topups', {'amount': 50, 'transfer_ref': 'REF-2002'}, tok=cour)
assert count("SELECT COUNT(*) FROM topup_requests") == 4, count("SELECT COUNT(*) FROM topup_requests")

# ---- 4) حجز شغال حديث = 409؛ وحجز قديم = يتحرر ويعدي ----
c = server.db(); c.execute("UPDATE topup_requests SET status='approved' WHERE courier_id=?", (cour_uid,)); c.commit(); c.close()  # فك حد الطلبات المعلقة قبل الاختبار
c = server.db()
c.execute("INSERT INTO idempotency_keys(user_id,path,key,status,body,created_at) VALUES(?,?,?,0,'',?)",
          (cour_uid, '/api/courier/topups', 'topup-busy-1', int(time.time()))); c.commit(); c.close()
st4, r4 = call('POST', '/api/courier/topups', {'amount': 70, 'transfer_ref': 'REF-3001'}, tok=cour, headers={'Idempotency-Key': 'topup-busy-1'})
assert st4 == 409, (st4, r4)
c = server.db(); c.execute("UPDATE idempotency_keys SET created_at=? WHERE key='topup-busy-1'", (int(time.time()) - 120,)); c.commit(); c.close()
st5, r5 = call('POST', '/api/courier/topups', {'amount': 70, 'transfer_ref': 'REF-3001'}, tok=cour, headers={'Idempotency-Key': 'topup-busy-1'})
assert st5 == 201, (st5, r5)

# ---- 5) طلب توصيل: نفس الهيدر مرتين = طلب واحد ----
D = {'pickup_text': 'شارع الجمهورية 5', 'dropoff_text': 'شارع النيل 12', 'region_id': rid, 'vehicle_type': 'motorcycle'}
H2 = {'Idempotency-Key': 'order-key-0001'}
st6, o1 = call('POST', '/api/delivery/orders', D, tok=cust, headers=H2)
assert st6 == 201 and o1['id'], (st6, o1)
st7, o2 = call('POST', '/api/delivery/orders', D, tok=cust, headers=H2)
assert st7 == 200 and o2.get('duplicate') is True and o2['id'] == o1['id'], (st7, o2)
assert count("SELECT COUNT(*) FROM delivery_orders") == 1
# بلا هيدر = طلب تاني زي الأول (توافق خلفي)
st8, o3 = call('POST', '/api/delivery/orders', D, tok=cust)
assert st8 == 201 and o3['id'] != o1['id'], (st8, o3)

# ---- 6) رفض بعد begin يحرر الحجز فورًا (مش 409 مضللة) ----
cour3_uid = mkuser('01000000055', 'مندوب٣', 'courier', rid); cour3 = login('01000000055', 'password1')
HK = {'Idempotency-Key': 'topup-release-1'}
st9, r9 = call('POST', '/api/courier/topups', {'amount': 100, 'transfer_ref': 'ab'}, tok=cour3, headers=HK)  # مرجع قصير → 400
assert st9 == 400, (st9, r9)
st10, r10 = call('POST', '/api/courier/topups', {'amount': 100, 'transfer_ref': 'REF-9001'}, tok=cour3, headers=HK)
assert st10 == 201, ("الحجز ما اتحررش بعد الرفض", st10, r10)
assert count("SELECT COUNT(*) FROM topup_requests WHERE courier_id=?", (cour3_uid,)) == 1

# ---- 7) نفس المفتاح بجسم مختلف = 422 (مش رد قديم) ----
st11, r11 = call('POST', '/api/courier/topups', {'amount': 999, 'transfer_ref': 'REF-9001'}, tok=cour3, headers=HK)
assert st11 == 422, (st11, r11)
assert count("SELECT COUNT(*) FROM topup_requests WHERE courier_id=?", (cour3_uid,)) == 1

# ---- 8) مفتاح أقصر من 8 حروف = 400 على الأسطح الجديدة ----
st12, r12 = call('POST', '/api/courier/topups', {'amount': 10, 'transfer_ref': 'REF-9002'}, tok=cour3, headers={'Idempotency-Key': 'short'})
assert st12 == 400, (st12, r12)
st13, r13 = call('POST', '/api/delivery/orders', {'pickup_text': 'شارع أ 1', 'dropoff_text': 'شارع ب 2', 'region_id': rid}, tok=cust, headers={'Idempotency-Key': 'tiny'})
assert st13 == 400, (st13, r13)

# ---- 9) روشتة: نفس المفتاح = روشتة واحدة، ونفس المفتاح بجسم مختلف = 422 ----
def mkfile(owner_id, name, mime, data):
    open(os.path.join(UP, name), 'wb').write(data)
    c = server.db(); fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                                     (owner_id, name, mime, len(data), int(time.time()))).lastrowid
    c.commit(); c.close(); return fid


f1 = mkfile(cust_uid, 'rx1.png', 'image/png', b'\x89PNG\r\n\x1a\n' + b'1' * 100)
f2 = mkfile(cust_uid, 'rx2.png', 'image/png', b'\x89PNG\r\n\x1a\n' + b'2' * 100)
RX = {'file_ids': [f1], 'region_id': rid, 'note': 'روشتة اختبار'}
HR = {'Idempotency-Key': 'rx-key-0001'}
st14, r14 = call('POST', '/api/medical/prescriptions', RX, tok=cust, headers=HR)
assert st14 == 201 and r14['id'], (st14, r14)
st15, r15 = call('POST', '/api/medical/prescriptions', RX, tok=cust, headers=HR)
assert st15 == 201 and r15 == r14, ("الروشتة اتكررت", st15, r15, r14)
assert count("SELECT COUNT(*) FROM prescriptions") == 1
st16, r16 = call('POST', '/api/medical/prescriptions', {'file_ids': [f2], 'region_id': rid, 'note': 'تاني'}, tok=cust, headers=HR)
assert st16 == 422, (st16, r16)
assert count("SELECT COUNT(*) FROM prescriptions") == 1

print("ALL IDEMPOTENCY TESTS PASSED")
