import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# دورة كاملة حقيقية (HTTP على السيرفر نفسه، قاعدة مؤقتة): طلب منتجات من صيدلية
# ← قبول الصيدلية ← تحويل لطلب توصيل ← مندوب ← أجرة ← موافقة العميل ← استلام
# ← في الطريق ← تسليم بكود ← تقييم، مع تأكيد إن الطلب ظاهر للمندوب في كل مرحلة.

import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
ROOT = _R
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
PORT = 8991
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(.4)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")

fails = []
def ok(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + (("  " + str(extra)) if not cond and extra else ""))
    if not cond: fails.append(name)

def user(ph, nm=None):
    call("POST", "/register", {"phone": ph, "name": nm or "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/products/seed-categories", {}, at)
cat = sqlite3.connect(os.environ["LAQINO_DB"]).execute(
    "SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id").fetchone()[0]
call("POST", "/admin/features", {"products": True}, at)

cust, cid = user("01550000001", "عميل الدورة"); call("POST", "/me/region", {"region_id": 3}, cust)  # شرط جديد: العميل له منطقة داخل علاقة منطقة الصيدلية
ph, phid = user("01550000002", "صيدلية الدورة")
cr, crid = user("01550000003", "مندوب الدورة")

call("POST", "/providers/apply", {"name_ar": "صيدلية الدورة", "region_id": 3, "address": "شارع البحر"}, ph)
call("POST", "/admin/providers/%d/review" % phid, {"status": "approved"}, at)
apply_docs(call, cr)
call("POST", "/admin/couriers/%d/review" % crid, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF-CYCLE-1"}, cr)
for tp in call("GET", "/admin/topups", None, at)[1]:
    call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, cr)

# منتج معتمد عند الصيدلية
p = call("POST", "/provider/products", {"title": "كريم مرطب", "category_id": cat, "price": 120}, ph)[1]
call("POST", "/admin/products/%d/review" % p["id"], {"status": "approved"}, at)

# 1) العميل يطلب من الصيدلية
st, po = call("POST", "/medical/pharmacies/%d/order" % phid,
              {"items": [{"offer_id": p["id"], "qty": 2}], "dropoff_text": "عمارة 5 شقة 3", "request_key": "cycle-1"}, cust)
ok("customer creates a product order", st == 201 and po.get("status") == "new", (st, po))
poid = po["id"]

# 2) الصيدلية تشوفه وتقبله → يتحول لطلب توصيل
mine = [o for o in call("GET", "/provider/product-orders", None, ph)[1] if o["id"] == poid][0]
ok("pharmacy sees the new order with accept", mine["can_accept"] is True, mine)
st, acc = call("POST", "/provider/product-orders/%d/accept" % poid, {}, ph)
ok("pharmacy accepts -> delivery order created", st == 200 and acc.get("order_id"), (st, acc))
oid = acc["order_id"]

def courier_sees():
    return [o for o in call("GET", "/courier/orders", None, cr)[1] if o["id"] == oid]

def customer_sees():
    return [o for o in call("GET", "/delivery/orders", None, cust)[1] if o["id"] == oid]

# 3) الطلب يظهر للمندوب (بحث) ويقبله
avail = [o for o in call("GET", "/courier/available", None, cr)[1] if o["id"] == oid]
ok("order is offered to the courier (in /courier/available before accept)", len(avail) == 1, avail)
st, _ = call("POST", "/courier/orders/%d/accept" % oid, {}, cr)
ok("courier accepts", st == 200, st)
ok("courier still sees it after accept", len(courier_sees()) == 1 and courier_sees()[0]["status"] == "assigned", courier_sees())
ok("customer sees it in طلباتي as a delivery order", len(customer_sees()) == 1 and customer_sees()[0]["status"] == "assigned", customer_sees())

# 4) الأجرة: المندوب يقترح ← العميل يوافق
st, fare = call("POST", "/courier/orders/%d/fare" % oid, {"fee": 35}, cr)
ok("courier proposes the fare", st == 200 and fare.get("fare_status") == "proposed", (st, fare))
ok("order still visible to the courier with the fare", len(courier_sees()) == 1 and courier_sees()[0]["fee"] == 35, courier_sees())
st, _ = call("POST", "/delivery/orders/%d/fare/approve" % oid, {"fee": 35}, cust)
ok("customer approves the fare", st == 200, st)

# 5) الدورة: استلام ← في الطريق ← وصل ← بانتظار التأكيد
for frm, to in (("assigned", "heading_pickup"), ("heading_pickup", "picked_up"),
                ("picked_up", "heading_customer"), ("heading_customer", "arrived")):
    st, r = call("POST", "/courier/orders/%d/status" % oid, {"to": to}, cr)
    seen = courier_sees()
    ok("courier advances %s -> %s and still sees the order" % (frm, to),
       st == 200 and len(seen) == 1 and seen[0]["status"] == to, (st, r, seen))

st, r = call("POST", "/courier/orders/%d/status" % oid, {"to": "awaiting_confirmation"}, cr)
ok("order reaches awaiting_confirmation", st == 200, (st, r))
code = [o for o in customer_sees() if o["id"] == oid][0].get("delivery_code")
ok("customer sees the delivery code", bool(code), code)
ph_after = [o for o in call("GET", "/provider/product-orders", None, ph)[1] if o["id"] == poid][0]
ok("pharmacy sees the courier and delivery status", ph_after.get("courier_name") and ph_after.get("delivery_status") == "awaiting_confirmation", ph_after)

# 6) التسليم بكود ثم التقييم
st, r = call("POST", "/courier/orders/%d/handover" % oid, {"code": "000000"}, cr)
ok("wrong code is rejected", st == 403, st)
st, r = call("POST", "/courier/orders/%d/handover" % oid, {"code": code}, cr)
ok("delivery with the right code completes the order", st == 200 and r.get("status") == "completed", (st, r))
ok("courier sees the finished order", len(courier_sees()) == 1 and courier_sees()[0]["status"] == "completed", courier_sees())
st, _ = call("POST", "/delivery/orders/%d/rate" % oid, {"stars": 5, "comment": "سريع"}, cust)
ok("customer rates the courier", st in (200, 201), st)
prof = call("GET", "/couriers/%d/profile" % crid, None, cust)
ok("courier profile has the rating (photo/name/rating card data)", prof[0] == 200 and prof[1].get("rating_count") == 1 and prof[1].get("rating_avg") == 5, prof)

print("\nRESULT: %d failed" % len(fails))
sys.exit(1 if fails else 0)
