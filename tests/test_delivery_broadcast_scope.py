import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# نطاق بث طلب التوصيل: الطلب يوصل بس للمناديب المعتمدين المستلمين في المنطقة (وبالمركبة والرصيد)،
# ومستحيل يوصل لحساب عادي (customer) أو لمنطقة تانية أو لمندوب قافل الاستقبال. واختبار انحدار على ده.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8871), server.H).serve_forever, daemon=True).start()
HITS = []
class P(BaseHTTPRequestHandler):
    def do_POST(self):
        HITS.append(self.path); self.rfile.read(int(self.headers.get("Content-Length", 0))); self.send_response(201); self.end_headers()
    def log_message(self, *a): pass
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8872), P).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8871"; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 5}, at)
def user(ph, nm="u"):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def courier(ph, ep, region=3, available=True):
    t, i = user(ph, "c" + ph[-3:]); apply_docs(call, t)
    call("POST", f"/admin/couriers/{i}/review", {"status": "approved"}, at); q("UPDATE couriers SET region_id=? WHERE user_id=?", region, i)
    call("POST", "/courier/topups", {"amount": 200, "transfer_ref": "R" + ph}, t)
    tp = [x for x in call("GET", "/admin/topups", None, at)[1] if x["transfer_ref"] == "R" + ph][0]["id"]
    call("POST", f"/admin/topups/{tp}/review", {"status": "approved"}, at)
    call("POST", "/courier/push/subscribe", {"endpoint": f"http://127.0.0.1:8872/{ep}"}, t)
    if not available: call("POST", "/courier/online", {"online": False}, t)
    return t, i
def targets(oid):
    c = server.db(); r = server.push_targets(c, oid); c.close(); return r
# مندوب معتمد مستلم في منطقة الطلب، ومندوب في منطقة تانية، ومندوب قافل الاستقبال، وحسابين عاديين في نفس المنطقة
def unrelated_region(r):
    """منطقة مالهاش أي علاقة أب/ابن بالمنطقة r — عشان اختبار «منطقة تانية» يبقى حقيقي."""
    desc, stack = set(), [r]
    while stack:
        n = stack.pop()
        for (ch,) in q("SELECT id FROM regions WHERE parent_id=?", n): desc.add(ch); stack.append(ch)
    for (x,) in q("SELECT id FROM regions WHERE id!=?", r):
        cur, anc = x, set()
        while cur:
            pr = q("SELECT parent_id FROM regions WHERE id=?", cur); cur = pr[0][0] if pr and pr[0][0] else None
            if cur: anc.add(cur)
        if r in anc or x in desc: continue
        dx, stack2 = set(), [x]
        while stack2:
            n = stack2.pop()
            for (ch,) in q("SELECT id FROM regions WHERE parent_id=?", n): dx.add(ch); stack2.append(ch)
        if r in dx: continue
        return x
    return None
FAR = unrelated_region(3)
good, gid = courier("01011111111", "good", region=3)
far, fid = courier("01022222222", "far", region=FAR)
off, oid_ = courier("01033333333", "off", region=3, available=False)
cust, cid = user("01077777777", "عميل عادي")
cust2, cid2 = user("01077777778", "عميل تاني")
for t, i in ((cust, cid), (cust2, cid2)): call("POST", "/push/subscribe", {"endpoint": f"http://127.0.0.1:8872/cust{i}"}, t)
# الحساب العادي بيحاول ينضم مندوب (يبقى pending) — مايجوزش يستلم قبل الاعتماد
call("POST", "/couriers/apply", {"region_id": 3, "vehicle_type": "motorcycle", "id_front_file_id": 0, "id_back_file_id": 0}, cust2)
st, o = call("POST", "/delivery/orders", {"pickup_text": "من هنا", "dropoff_text": "لهنا", "region_id": 3, "request_type": "delivery"}, cust)
ok("الطلب اتعمل searching", st == 201 and o["status"] == "searching"); oid = o["id"]
T = targets(oid)
ok("البث للمندوب المعتمد المستلم في المنطقة بس", T == [gid])
ok("المندوب في منطقة تانية ما اتستهدفش", fid not in T)
ok("المندوب القافل استقباله ما اتستهدفش", oid_ not in T)
ok("الحساب العادي (صاحب الطلب) ما اتستهدفش", cid not in T)
ok("حساب عادي تاني في نفس المنطقة ما اتستهدفش حتى لو مقدم طلب مندوب", cid2 not in T)
time.sleep(1.0)  # push_new_order بيبعت في خيط منفصل
ok("الدفع الخارجي راح لتوكن المندوب المعتمد بس", HITS and all("/good" in h for h in HITS))
ok("مفيش إشعار داخل التطبيق لأي حساب عادي", q("SELECT COUNT(*) FROM notifications WHERE user_id IN (?,?)", cid, cid2)[0][0] == 0)
st_c = call("POST", "/push/state", {"endpoint": f"http://127.0.0.1:8872/cust{cid}"})[1]
ok("حالة الدفع للحساب العادي = صفر وعلم المندوب false", st_c.get("pending") == 0 and st_c.get("courier") is False)
st_g = call("POST", "/push/state", {"endpoint": "http://127.0.0.1:8872/good"})[1]
ok("نفس النداء للمندوب المعتمد: pending=1 وعلم المندوب true", st_g.get("pending") == 1 and st_g.get("courier") is True)
ok("الحساب العادي ما يقدرش يفتح قائمة المناديب", call("GET", "/courier/available", None, cust)[0] == 403)
ok("الحساب العادي ما يقدرش يقبل الطلب", call("POST", f"/courier/orders/{oid}/accept", {}, cust)[0] == 403)
ok("المندوب المعتمد هو الوحيد اللي يقدر يقبل", call("POST", f"/courier/orders/{oid}/accept", {}, good)[0] == 200)
ok("بعد القبول مفيش استهداف جديد", targets(oid) == [])
print("ALL DELIVERY BROADCAST SCOPE TESTS PASSED")
