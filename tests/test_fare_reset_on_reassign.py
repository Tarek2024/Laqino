import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# قرار المالك 8 ديسمبر 2026 (الأجرة عند التبديل/الإرجاع للبحث):
#  - أجرة اقترحها المندوب ووافق عليها العميل → تتصفّر (fare_status='none' وfee=0 وcommission=0) والمندوب الجديد يقترح.
#  - أجرة كتبها العميل في «اطلب دليفري» (offer_fee) → تفضل زي ما هي.
import os, sys, json, threading, time, tempfile, sqlite3, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=8) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, rid=None):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if rid: call("POST", "/me/region", {"region_id": rid}, t)
    return t, uid

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
s, r = call("POST", "/admin/regions", {"parent_id": ROOT, "level": "governorate", "slug": "fare-reset-r", "name_ar": "محافظة الأجرة", "is_active": True}, at)
R = r["id"]
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/region-fees", {"region_id": R, "fee": 20}, at)

cust, cuid = user("01177000101", R)
tC, uC = user("01177000102", R)
apply_docs(call, tC)
call("POST", "/admin/couriers/%d/review" % uC, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "TOP1"}, tC)
for tp in call("GET", "/admin/topups", None, at)[1]:
    if tp.get("status") != "approved": call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, tC)
sql("UPDATE couriers SET region_id=? WHERE user_id=?", R, uC)

def new_order(**kw):
    return call("POST", "/delivery/orders", {"region_id": R, "pickup_text": "مخبز", "dropoff_text": "بيت", **kw}, cust)

# ---- 1) أجرة المندوب: يقترح 30 والعميل يوافق، وبعد التبديل تتصفّر
s, o1 = new_order(); oid = o1["id"]
ok("الطلب اتعمل (%s)" % s, s == 201)
ok("المندوب قبل الطلب", call("POST", "/courier/orders/%d/accept" % oid, {}, tC)[0] == 200)
ok("المندوب اقترح 30", call("POST", "/courier/orders/%d/fare" % oid, {"fee": 30}, tC)[0] == 200)
ok("العميل وافق على 30", call("POST", "/delivery/orders/%d/fare/approve" % oid, {"fee": 30}, cust)[0] == 200)
row = sql("SELECT fee,commission,fare_status FROM delivery_orders WHERE id=?", oid)[0]
ok("قبل التبديل: fee=30 وapproved (%s)" % (tuple(row),), row["fee"] == 30 and row["fare_status"] == "approved")
ok("الأدمن أعاد تعيين الطلب", call("POST", "/admin/orders/%d/reassign" % oid, {"reason": "تبديل مندوب"}, at)[0] == 200)
row = sql("SELECT fee,commission,fare_status,courier_id FROM delivery_orders WHERE id=?", oid)[0]
ok("بعد التبديل: الأجرة اتفصّرت (fee=0, commission=0, fare_status=none) (%s)" % (tuple(row),),
   row["fee"] == 0 and row["commission"] == 0 and row["fare_status"] == "none" and row["courier_id"] is None)

# ---- 2) أجرة العميل: بتفضل زي ما هي بعد التبديل
s, o2 = new_order(offer_fee=40); oid2 = o2["id"]
ok("طلب بأجرة العميل 40 (%s)" % s, s == 201)
row = sql("SELECT fee,offer_fee,fare_status FROM delivery_orders WHERE id=?", oid2)[0]
ok("أجرة العميل محفوظة قبل التبديل (%s)" % (tuple(row),), row["fee"] == 40 and row["offer_fee"] == 40)
ok("المندوب قبل الطلب", call("POST", "/courier/orders/%d/accept" % oid2, {}, tC)[0] == 200)
ok("الأدمن أعاد تعيينه", call("POST", "/admin/orders/%d/reassign" % oid2, {"reason": "تبديل"}, at)[0] == 200)
row = sql("SELECT fee,offer_fee,fare_status FROM delivery_orders WHERE id=?", oid2)[0]
ok("بعد التبديل: أجرة العميل زي ما هي (fee=40, approved) (%s)" % (tuple(row),), row["fee"] == 40 and row["fare_status"] == "approved")

print(("ALL FARE RESET TESTS PASSED" if not F else "FAILS: %r" % (F,)))
sys.exit(1 if F else 0)
