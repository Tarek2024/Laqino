import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# حاجز الرصيد على طلبات السلة (قرار المالك: عيب لازم يتصلح — عكس القرار القديم «بلا فحص رصيد للسلة»).
# نفس منطق الطلب العادي: القبول 402 لو wallet_free < عمولة الطلب، اقتراح/رفع الأجرة يُقاس على عمولة الأجرة المقترحة،
# الظهور في القائمة وإيقاظ الأجهزة يستبعد اللي رصيده ما يغطيش، وعمولة الطلب المقبول محجوزة لحد التسليم (زي delivery_orders).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, cart
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8999; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01093000003")
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st, uid1 = user("01093000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الرصيد", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", f"/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/%d/open" % sid, {}, st)
item = call("POST", f"/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)
_n = [0]
def courier(balance):
    _n[0] += 1; ph = "01094%06d" % _n[0]
    t, u = user(ph); apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at)
    if balance: sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", u, "topup", balance, "test", _n[0], int(time.time()))
    call("POST", "/courier/online", {"online": True}, t)
    return t, u
def new_order(rk):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st_, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st_ == 201, co
    return co["id"], co["delivery_code"]
avail = lambda t: call("GET", "/cart/courier/available", None, t)[1]
OPEN = []
def close_all():  # حد أقصى 5 طلبات سلة مفتوحة للعميل: نقفل اللي خلصنا منه
    for i in OPEN: call("POST", f"/cart/orders/{i}/cancel", {}, cust)
    OPEN.clear()
bal = lambda u: sql("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?", u)[0][0]

# ================= أ) القبول: 0 / أقل / بالضبط / أكثر (عمولة ثابتة 4) =================
for amount, expect in ((0, 402), (3, 402), (4, 200), (300, 200)):
    t, u = courier(amount); oid, _ = new_order("rk-bal-%d" % amount); OPEN.append(oid)
    seen = [o["id"] for o in avail(t)]
    ok("balance %s: %s in the available list" % (amount, "shown" if expect == 200 else "hidden"), (oid in seen) == (expect == 200))
    s, r = call("POST", f"/cart/courier/{oid}/accept", None, t)
    ok("balance %s: accept = %d" % (amount, expect), s == expect and (expect == 200 or "رصيدك" in r.get("error", "")))
    if s == 200:
        ok("balance %s: commission held (wallet_free = balance - 4)" % amount, server.wallet_free(server.db(), u)[1] == amount - 4)
        call("POST", f"/cart/courier/{oid}/release", None, t)
close_all()

# ================= ب) إيقاظ الأجهزة (push_targets) يستبعد غير المغطّى =================
poor, upoor = courier(3); rich, urich = courier(300)
oid, _ = new_order("rk-targets"); OPEN.append(oid)
c = server.db()
try: targets = set(cart._courier_targets(c, oid))
finally: c.close()
ok("push targets: funded courier only", urich in targets and upoor not in targets)
close_all()

# ================= ج) الأجرة: عمولة نسبية 20% — 8/8 يعدي، 9/8 يترفض =================
call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 20}, at)
t8, u8 = courier(8)
oid, _ = new_order("rk-fare-8"); OPEN.append(oid)
ok("percent: accept passes (commission on the region fee <= 8)", call("POST", f"/cart/courier/{oid}/accept", None, t8)[0] == 200)
s, r = call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, t8)
ok("fare whose commission equals the balance (20% of 40 = 8) is accepted", s == 200 and sql("SELECT commission FROM cart_orders WHERE id=?", oid)[0][0] == 8)
s, r = call("POST", f"/cart/courier/{oid}/fare", {"fee": 45}, t8)
ok("raise whose commission (9) exceeds the balance is refused 402", s == 402 and "رصيدك" in r.get("error", ""))
ok("refused raise keeps the previous fare and commission", sql("SELECT fee,commission,fare_status FROM cart_orders WHERE id=?", oid)[0] == (40, 8, "proposed"))
ok("a lower fare is allowed again", call("POST", f"/cart/courier/{oid}/fare", {"fee": 35}, t8)[0] == 200)
close_all()

# ================= د) أول أجرة مرفوضة للرصيد: الطلب يتحرر ويرجع للبحث =================
t6, u6 = courier(6)
oid, _ = new_order("rk-fare-6"); OPEN.append(oid)
c0 = sql("SELECT commission FROM cart_orders WHERE id=?", oid)[0][0]
ok("accept passes for the region-fee commission", call("POST", f"/cart/courier/{oid}/accept", None, t6)[0] == 200)
s, r = call("POST", f"/cart/courier/{oid}/fare", {"fee": 100}, t6)  # عمولة 20 > 6
ok("first fare refused for balance: 402 + released", s == 402 and "تم تحرير الطلب" in r.get("error", ""))
row = sql("SELECT status,courier_id,fare_status FROM cart_orders WHERE id=?", oid)[0]
ok("order back to searching with no courier and no fare", row[0] == "searching" and row[1] is None and row[2] == "none")
# 10 ديسمبر 2026: الفشل سببه الرصيد مش رفض المندوب — مفيش صف rejected (كان بيقفل الطلب عليه للأبد)،
# وهو لسه مش متقفل عليه: أول ما يشحن يرجع مؤهل. التفاصيل في tests/test_cart_balance_release.py.
ok("balance refusal writes no rejected row (not a courier refusal)", sql("SELECT COUNT(*) FROM cart_offers WHERE cart_order_id=? AND courier_id=? AND status='rejected'", oid, u6)[0][0] == 0)
ok("and the courier can see it again (not locked out)", oid in [o["id"] for o in avail(t6)])
ok("the released order is visible again to a funded courier", oid in [o["id"] for o in avail(t8)])
close_all()

# ================= هـ) عمولة الطلب المقبول محجوزة: طلب تاني ممنوع =================
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
t4, u4 = courier(4)
a1, _ = new_order("rk-held-1"); a2, _ = new_order("rk-held-2"); OPEN += [a1, a2]
ok("exactly-covered courier accepts the first order", call("POST", f"/cart/courier/{a1}/accept", None, t4)[0] == 200)
ok("wallet_free drops to zero after the hold", server.wallet_free(server.db(), u4)[1] == 0)
ok("second order is hidden from him", a2 not in [o["id"] for o in avail(t4)])
ok("second order accept refused 402", call("POST", f"/cart/courier/{a2}/accept", None, t4)[0] == 402)
close_all()

# ================= و) مندوب مغطّى: الدورة كاملة بلا تأثر، وبلا دين =================
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
tf, uf = courier(300)
oid, code = new_order("rk-funded"); OPEN.append(oid)
ok("funded courier accepts", call("POST", f"/cart/courier/{oid}/accept", None, tf)[0] == 200)
ok("funded courier proposes", call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, tf)[0] == 200)
ok("customer approves", call("POST", f"/cart/orders/{oid}/fare/approve", {"fee": 40}, cust)[0] == 200)
ST = sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)[0][0]
ok("picks the stop", call("POST", f"/cart/courier/{oid}/stops/{ST}/picked", {}, tf)[0] == 200)
ok("heading then arrived", call("POST", f"/cart/courier/{oid}/advance", {"to": "heading_customer"}, tf)[0] == 200 and call("POST", f"/cart/courier/{oid}/advance", {"to": "arrived"}, tf)[0] == 200)
s, r = call("POST", f"/cart/courier/{oid}/handover", {"code": code}, tf)
ok("delivery completes with debt 0 and one charge", s == 200 and r.get("debt") == 0 and bal(uf) == 296)
ok("no debt event for a covered commission", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND event='commission_debt'", oid)[0][0] == 0)

print("ALL CART BALANCE GATE TESTS PASSED")
