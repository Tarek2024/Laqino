import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
_o.environ.setdefault("LAQINO_WA_VERIFY", "0")  # تشغيل الملف لوحده ما يحتاجش تحقق هاتف
# تقارير السلة في لوحة الإدارة (/api/admin/reports): عدد الطلبات، الحالات، الملغية، متوسط القيمة، وأي بلاغات/مشاكل
# مسجّلة على السلة (إلغاء بسبب، اعتذار محل، قاومة أجرة، تقييم منخفض) — كلها من الجداول نفسها، ولا رقم مخترع.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8994; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
rep = lambda: call("GET", "/admin/reports", None, at)[1]

# ---- 1) قاعدة فاضية: مفاتيح السلة موجودة وأصفار، مفيش بيانات مخترعة
r = rep()
ok("empty DB: cart keys exist and are zeros/empty", r["cart_total"] == 0 and r["cart_cancelled"] == 0 and r["cart_orders_by_status"] == []
   and r["cart_avg_value"] == 0 and r["cart_avg_completed_value"] == 0 and r["cart_fees_collected"] == 0 and r["cart_commission_collected"] == 0
   and r["cart_completed_by_region"] == [] and r["cart_cancel_reasons"] == [] and r["cart_stop_rejections"] == [] and r["cart_fare_counters"] == [] and r["cart_low_ratings"] == 0)
ok("cart report is admin-only", call("GET", "/admin/reports", None, user("01090000077")[0])[0] == 403)

# ---- 2) تجهيز: مناطق + أجور + عمولة + محلات + مندوب
seed_zones()
Z = {x["name_ar"]: x["id"] for x in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def mkshop(ph, tid, nm):
    t, uid = user(ph); sid = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/{sid}/open", {}, t)
    it = call("POST", f"/owner/shops/{sid}/items", {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "sid": sid, "item": it}
A = mkshop("01090000011", 1, "مطعم الأمل"); B = mkshop("01090000012", 2, "سوبر النور")
cust, cid = user("01090000013")
ct, cuid = user("01090000014")
apply_docs(call, ct); call("POST", f"/admin/couriers/{cuid}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFCR1"}, ct)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, ct)
def add(t, s, qty=1): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, t)

# ---- 3) طلب 1: مكتمل بالتسليم بالكود (أجرة 40، عمولة 4)
add(cust, A); st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-1"}, cust)
O1, CODE = co["id"], co["delivery_code"]
ok("order 1 created searching with items_total 20", st == 201 and co["items_total"] == 20)
call("POST", f"/cart/courier/{O1}/accept", {}, ct); call("POST", f"/cart/courier/{O1}/fare", {"fee": 40}, ct)
call("POST", f"/cart/orders/{O1}/fare/approve", {"fee": 40}, cust)
S1 = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", O1)[0][0]
call("POST", f"/cart/courier/{O1}/stops/{S1}/picked", {}, ct)
call("POST", f"/cart/courier/{O1}/advance", {"to": "heading_customer"}, ct); call("POST", f"/cart/courier/{O1}/advance", {"to": "arrived"}, ct)
ok("order 1 completed", call("POST", f"/cart/courier/{O1}/handover", {"code": CODE}, ct)[1]["status"] == "completed")

# ---- 4) طلب 2: ألغته الإدارة بسبب مكتوب
add(cust, A); st, co2 = call("POST", "/cart/checkout", {"dropoff_text": "شارع المدرسة", "request_key": "rk-2"}, cust); O2 = co2["id"]
ok("admin cancels order 2 with a reason", call("POST", f"/admin/cart/orders/{O2}/cancel", {"reason": "عنوان غلط"}, at)[0] == 200)

# ---- 5) طلب 3: محل اعتذر عن محطته، والطلب لسه بيدوّر على مندوب
add(cust, A); add(cust, B); st, co3 = call("POST", "/cart/checkout", {"dropoff_text": "شارع الجامع", "request_key": "rk-3"}, cust); O3 = co3["id"]
ok("order 3 has 2 stops, items_total 40", co3["stops"] == 2 and co3["items_total"] == 40)
SB = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=? AND shop_id=?", O3, B["sid"])[0][0]
ok("shop B rejects its stop", call("POST", f"/cart/shop/{B['sid']}/stops/{SB}/reject", {"reason": "خلص"}, B["t"])[1]["stop_status"] == "rejected")

# ---- 6) تقييم منخفض على الطلب المكتمل
ok("customer rates the completed order 1 star", call("POST", f"/cart/orders/{O1}/rate", {"stars": 1}, cust)[0] == 201)

# ---- 7) التقرير يعكس الحقيقة من الجداول
r = rep()
ok("cart_total counts every cart order", r["cart_total"] == 3)
ok("cart_cancelled counts the cancelled one", r["cart_cancelled"] == 1)
bs = {x["status"]: x["n"] for x in r["cart_orders_by_status"]}
ok("status breakdown matches the three orders", bs == {"completed": 1, "cancelled": 1, "searching": 1})
ok("avg value ignores cancelled orders (20 = mean of 20 and 20)", r["cart_avg_value"] == 20)
ok("avg completed value is the completed order's 20", r["cart_avg_completed_value"] == 20)
ok("fees collected = the completed order's 40", r["cart_fees_collected"] == 40)
ok("commission collected = 4 from the cart ledger only", r["cart_commission_collected"] == 4 and sqlv("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='cart_order'")[0][0] == 1)
ok("completed cart orders grouped by region", r["cart_completed_by_region"] == [{"region": "المجد 55", "n": 1}])
ok("cancel reasons come from cart_events (admin cancel)", r["cart_cancel_reasons"] == [{"reason": "الإدارة ألغت", "n": 1}])
ok("shop rejections come from the rejection event, not from stops closed by an order cancel", r["cart_stop_rejections"] == [{"reason": "محل: خلص", "n": 1}])
ok("no fare counters used in this run", r["cart_fare_counters"] == [])
ok("low ratings counted (1 star)", r["cart_low_ratings"] == 1 and r["cart_ratings_by_stars"] == [{"stars": 1, "n": 1}])
ok("delivery report keys untouched by the cart work", r["orders_by_status"] == [] and r["completed_fees"] == 0)
print("ALL PASSED")

import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
