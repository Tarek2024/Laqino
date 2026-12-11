import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ٢٠ من المتوسط (11 ديسمبر 2026): قاومة الأجرة المعلّقة كانت بتفضل مفتوحة لما المندوب يتخلى عن
الطلب، فالفهرس الفريد (قاومة pending واحدة لكل طلب) كان بيرفض قاومة العميل مع المندوب اللي بعده
بـ409 «لديك قاومة مفتوحة على هذا الطلب بالفعل»، ومفيش مخرج غير الانتظار لحد المهلة.
التست بيثبت: القديم = 409 على قاومة جديدة بعد التخلي، الجديد = 201 والقاومة القديمة اتقفلت.
حساب الأجرة نفسه ما بيتغيرش في التست ده ولا في الإصلاح."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": 3}, t)
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; R1 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/region-fees", {"region_id": R1, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01092000001"); c1, u1 = user("01092000002"); c2, u2 = user("01092000003")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", "/admin/couriers/%d/review" % u, {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]:
    call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
call("POST", "/admin/cart", {"enabled": True}, at)
st, own_id = user("01092000004")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم التخلي", "address": "شارع النصر", "phone": "01012345678", "region_id": R1}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]

# طلب سلة بأجرة مقترحة من المندوب الأول
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
s, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-rel-1"}, cust)
assert s == 201, co
OID = co["id"]
ok("المندوب الأول قبل الطلب", call("POST", "/cart/courier/%d/accept" % OID, None, c1)[0] == 200)
ok("المندوب الأول اقترح أجرة 40", call("POST", "/cart/courier/%d/fare" % OID, {"fee": 40}, c1)[0] == 200)
ok("العميل قاوم بـ30 — قاومة معلّقة", call("POST", "/cart/orders/%d/fare/counter" % OID, {"amount": 30}, cust)[0] == 201)
ok("القاومة مسجّلة pending", sql("SELECT status FROM fare_counters WHERE kind='cart' AND order_id=?", OID)[0][0] == "pending")

# المندوب بيتخلى عن الطلب والقاومة لسه معلّقة
ok("المندوب تخلى عن الطلب", call("POST", "/cart/courier/%d/release" % OID, None, c1)[0] == 200)
ok("الطلب رجع searching بلا مندوب", sql("SELECT status,courier_id,fare_status FROM cart_orders WHERE id=?", OID)[0][:2] == ("searching", None))
ok("القاومة القديمة اتقفلت مع التخلي (مش pending)", sql("SELECT COUNT(*) FROM fare_counters WHERE kind='cart' AND order_id=? AND status='pending'", OID)[0][0] == 0)

# مندوب تاني ياخد الطلب ويقترح، والعميل لازم يقدر يقاوم تاني بدل 409
ok("المندوب التاني قبل الطلب", call("POST", "/cart/courier/%d/accept" % OID, None, c2)[0] == 200)
ok("المندوب التاني اقترح أجرة 45", call("POST", "/cart/courier/%d/fare" % OID, {"fee": 45}, c2)[0] == 200)
s, r = call("POST", "/cart/orders/%d/fare/counter" % OID, {"amount": 33}, cust)
ok("العميل يقدر يقاوم مع المندوب الجديد بعد التخلي (كان 409 «لديك قاومة مفتوحة»)", s == 201)
ok("القاومة الجديدة معلّقة بالمبلغ الجديد", sql("SELECT status,amount,courier_id FROM fare_counters WHERE kind='cart' AND order_id=? ORDER BY id DESC LIMIT 1", OID)[0][:2] == ("pending", 33))
v = call("GET", "/cart/orders/%d" % OID, None, cust)[1]
ok("شاشة العميل بتعرض القاومة الجديدة", v.get("counter", {}).get("amount") == 33 and v["fare_status"] == "proposed")
ok("الأجرة المقترحة الأصلية لسه زي ما هي (حساب الأجرة ما اتلمسش)", v["fee"] == 45)
print("كل اختبارات القاومة بعد تخلي المندوب نجحت")
