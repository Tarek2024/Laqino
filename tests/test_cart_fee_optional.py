import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""أجرة المنطقة في checkout السلة بقت اختيارية (قرار المالك 6 ديسمبر 2026): المندوب هو اللي يقترح الأجرة والعميل
يوافق أو يقاوم أو يرفض. فمنطقة مفعّلة بلا صف في region_fees ما بتمنعش الطلب — الطلب يتعمل بأجرة مرجعية 0
والعمولة تتحسب على 0 (الثابتة زي ما هي، النسبة = 0). الحالتان الحقيقيتان لسه بيمنعوا: مفيش منطقة متحددة
(REGION_UNRESOLVED) ومنطقة مش مفعّلة (REGION_INACTIVE). ولما صف الأجرة موجود، الحساب زي ما هو."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)

# عميل + مندوب (رصيده صفر) + محل وصنف
ct = user("01090000003")
c1 = user("01090000005"); u1 = call("GET", "/me", None, c1)[1]["id"]
apply_docs(call, c1); call("POST", "/admin/couriers/%d/review" % u1, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 100, "transfer_ref": "FEEOPT"}, c1)
call("POST", "/admin/topups/%d/review" % [x for x in call("GET", "/admin/topups", None, at)[1] if x["transfer_ref"] == "FEEOPT"][0]["id"], {"status": "approved"}, at)
call("POST", "/courier/heartbeat", {"resume": True}, c1)
st = user("01090000001")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأجرة", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف الأجرة", "price": 20}, st)[1]["id"]

def fill():
    call("POST", "/cart/clear", {}, ct)
    return call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, ct)[0] == 200

# ---- 1) منطقة مفعّلة بلا صف أجرة (ولا في الأب): الطلب يتعمل، fee=0، والعمولة الثابتة بتتحسب على 0
sql("DELETE FROM region_fees WHERE region_id IN (?, 3)", Z2)
ok("السلة اتملت", fill())
s, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-a1"}, ct)
ok("1. طلب اتعمل 201 بلا صف أجرة (%s %s)" % (s, r), s == 201 and (r or {}).get("id"))
oid = (r or {}).get("id")
ok("1b. fee=0 و reference_fee فاضي", sql("SELECT fee FROM cart_orders WHERE id=?", oid)[0][0] == 0 and r.get("reference_fee") is None)
ok("1c. العمولة الثابتة 4 محسوبة على الأجرة 0", sql("SELECT commission,comm_type FROM cart_orders WHERE id=?", oid)[0] == (4, "fixed"))
ok("1d. الطلب ظاهر للمندوب", oid in [x["id"] for x in call("GET", "/cart/courier/available", None, c1)[1]])
ok("1e. المندوب قبل الطلب", call("POST", "/cart/courier/%d/accept" % oid, {}, c1)[0] == 200)
s2, r2 = call("POST", "/cart/courier/%d/fare" % oid, {"fee": 30}, c1)
ok("1f. المندوب يقترح أجرة 30 (%s %s)" % (s2, r2), s2 == 200 and (r2 or {}).get("fare_status") == "proposed")
ok("1g. العميل يوافق على الأجرة", call("POST", "/cart/orders/%d/fare/approve" % oid, {"fee": 30}, ct)[0] == 200)

# ---- 2) صف الأجرة موجود: الحساب زي ما هو
ok("2. تحديد أجرة المنطقة 25", call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)[0] in (200, 201))
ok("السلة اتملت تاني", fill())
s3, r3 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-a2"}, ct)
ok("2b. الطلب اتعمل بأجرة 25 ومرجعية 25 (%s %s)" % (s3, r3), s3 == 201 and r3.get("reference_fee") == 25 and sql("SELECT fee FROM cart_orders WHERE id=?", r3["id"])[0][0] == 25)
ok("2c. العمولة الثابتة 4 زي ما هي", sql("SELECT commission FROM cart_orders WHERE id=?", r3["id"])[0][0] == 4)

# ---- 3) منطقة مش مفعّلة: لسه بترفض (REGION_INACTIVE)
# تحديث (8 ديسمبر): الإضافة للسلة بقت مرفوضة لو منطقة العميل مقفولة، فبنملأ السلة وهي مفعّلة
# وبعدين نقفلها — اللي بنختبره هو رفض الـcheckout بكود REGION_INACTIVE زي ما هو.
ok("السلة اتملت تالت", fill())
sql("UPDATE regions SET is_active=0 WHERE id=?", Z2)
s4, r4 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-a3"}, ct)
ok("3. منطقة مش مفعّلة → 400 REGION_INACTIVE (%s %s)" % (s4, (r4 or {}).get("code")), s4 == 400 and (r4 or {}).get("code") == "REGION_INACTIVE")
sql("UPDATE regions SET is_active=1 WHERE id=?", Z2)

# ---- 4) مفيش منطقة متحددة خالص: لسه بترفض (REGION_UNRESOLVED) — الحالة دي بتحصل لما محطة في السلة
#         (رد صيدلية/منتج صيدلية) تكون منطقتها NULL، فبنثبت إن الحاجز موجود في الكود وبيرجع نفس الكود.
src = open("cart.py", encoding="utf-8").read()
ok("4. حاجز REGION_UNRESOLVED لسه موجود في checkout السلة", '"code": "REGION_UNRESOLVED"' in src and 'if region is None:' in src)

# ---- 5) عمولة نسبية على طلب بلا أجرة = 0
call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 10}, at)
sql("DELETE FROM region_fees WHERE region_id IN (?, 3)", Z2)
ok("السلة اتملت خامس", fill())
s6, r6 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-a5"}, ct)
ok("5. نسبة 10%% وأجرة 0 → الطلب اتعمل وعمولته 0 (%s %s)" % (s6, r6), s6 == 201 and sql("SELECT commission FROM cart_orders WHERE id=?", r6["id"])[0][0] == 0)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
