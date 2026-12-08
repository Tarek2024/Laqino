import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# /api/courier/available يعرض بس الطلبات اللي في تغطية المندوب الحالية (منطقته + آباؤها + أبناؤها) أو توسّع للمجاورة.
# مندوب اتنقل من منطقة 3 لـ23 كان فضل شايف عرض منطقة 3 والقبول بيرجّع 409 «لم يعد متاحًا».
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_TEST_PRESENCE"] = "1"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8882), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8882"; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 5}, at)
# سلاج مش تجريبي (8 ديسمبر): المناطق اللي سلاجها zzqa/qa-/test- بتتعامل كمنطقة تجربة و/me/region بيرفضها
q("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(1,'governorate','avail-region-23','منطقة الأفيلاب 23',1)")
R23 = q("SELECT id FROM regions WHERE slug='avail-region-23'")[0][0]
def mk(ph, region):
    t = user(ph); i = call("GET", "/me", None, t)[1]["id"]; apply_docs(call, t)
    call("POST", f"/admin/couriers/{i}/review", {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 100, "transfer_ref": "R" + ph}, t)
    call("POST", f"/admin/topups/{[x for x in call('GET', '/admin/topups', None, at)[1] if x['transfer_ref'] == 'R' + ph][0]['id']}/review", {"status": "approved"}, at)
    q("UPDATE couriers SET region_id=? WHERE user_id=?", region, i)
    call("POST", "/courier/heartbeat", {"resume": True}, t); return t, i
cust = user("01077777777")
A, ai = mk("01011111111", 3)
oid3 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]
ids = lambda t: [x["id"] for x in call("GET", "/courier/available", None, t)[1]]
ok("1. مندوب في منطقة 3: عرض الطلب في منطقة 3 ظاهر", oid3 in ids(A))
q("UPDATE couriers SET region_id=? WHERE user_id=?", R23, ai)  # اتنقل لمنطقة تانية
got = ids(A)
ok("2. بعد الانتقال لـ23: عرض منطقة 3 مش ظاهر في القايمة", oid3 not in got)
code, body = call("POST", f"/courier/orders/{oid3}/accept", {}, A)
ok("2b. القبول لسه بيرفض بـ409 (السلوك المحفوظ)", code == 409 and body["error"] == "الطلب لم يعد متاحًا")
# تحديث العقد (8 ديسمبر): الطلب لازم يكون في منطقة العميل، فبننقل حساب العميل للمنطقة الجديدة الأول.
ok_region = call("POST", "/me/region", {"region_id": R23}, cust)[0] in (200, 201)
oid23 = call("POST", "/delivery/orders", {"region_id": R23, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]
got = ids(A)
ok("3. طلب في المنطقة الجديدة 23 ظاهر، والقديم لسه مخفي", oid23 in got and oid3 not in got)
ok("3b. كل صف راجع في القايمة منطقته في تغطية المندوب", all(q("SELECT region_id FROM delivery_orders WHERE id=?", i)[0][0] == R23 for i in got))
q("UPDATE couriers SET region_id=3 WHERE user_id=?", ai)  # رجع لمنطقته
got = ids(A)
ok("4. رجع لمنطقة 3: عرضه القديم رجع يظهر تاني (ما اتلغاش من قاعدة البيانات)", oid3 in got and oid23 not in got)
code, body = call("POST", f"/courier/orders/{oid3}/accept", {}, A)
ok("4b. والقبول بقى 200", code == 200 and q("SELECT courier_id FROM delivery_orders WHERE id=?", oid3)[0][0] == ai)
ok("5. مفيش صف «اتأخد» من منطقة خارج التغطية", all(x.get("taken") != 1 for x in call("GET", "/courier/available", None, A)[1]))
print("ALL OK")
