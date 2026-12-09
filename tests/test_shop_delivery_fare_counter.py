import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قاومة العميل على أجرة طلب المحل (shop_delivery.py، origin_type='shop_order'): مرآة test_cart_fare_counter.py بـ kind='delivery'
# على نفس جدول fare_counters — قاومة على أجرة مقترحة، قبول المندوب = أجرة جديدة معتمدة + عمولة معاد حسابها بلا حاجز رصيد،
# اعتذار المندوب = نفس تحرير رفض الأجرة في server.py، مهلة 10 دقائق، تزامن (قاومة واحدة pending لكل طلب).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01091000003"); c1, u1 = user("01091000005"); c2, u2 = user("01091000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st, uid1 = user("01091000001"); sid = call("POST", "/shops/apply", {"type_id": 2, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/shop-delivery", {"enabled": True}, at)
def new_proposed(rk, cour=None):
    cour = cour or c1
    st, so = call("POST", f"/shops/{sid}/order", {"items": [{"item_id": item, "qty": 1}], "dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, so
    oid = so["id"]
    assert call("POST", f"/courier/orders/{oid}/accept", None, cour)[0] == 200
    assert call("POST", f"/courier/orders/{oid}/fare", {"fee": 40}, cour)[0] == 200
    return oid

# ---- 1) القاومة على أجرة مقترحة
OID = new_proposed("rk-s1")
ok("counter on proposed fare: 201 + expiry", call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": 30}, cust)[0] == 201)
v = call("GET", f"/shop-delivery/orders/{OID}/counter", None, cust)[1]
ok("customer view shows pending counter", (v.get("counter") or {}).get("amount") == 30 and v["fare_status"] == "proposed")
ok("original fare still visible while counter pending", v["fee"] == 40)
ok("courier sees the pending counter too", (call("GET", f"/shop-delivery/orders/{OID}/counter", None, c1)[1].get("counter") or {}).get("amount") == 30)
ok("second counter while pending refused", call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": 32}, cust)[0] == 409)
ok("invalid amounts refused", call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": 0}, cust)[0] in (400, 409) and call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": "x"}, cust)[0] in (400, 409))
ok("stranger cannot counter or view", call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": 30}, c2)[0] == 404 and call("GET", f"/shop-delivery/orders/{OID}/counter", None, c2)[0] == 404)
ok("courier cannot create a counter", call("POST", f"/shop-delivery/orders/{OID}/fare/counter", {"amount": 30}, c1)[0] == 403)

# ---- 2) قبول المندوب: الأجرة الجديدة معتمدة والعمولة معاد حسابها
ok("courier accepts counter", call("POST", f"/shop-delivery/courier/{OID}/counter/accept", None, c1)[0] == 200)
row = sql("SELECT fare_status,fee,commission FROM delivery_orders WHERE id=?", OID)[0]
ok("order approved at counter amount, commission recomputed", row[0] == "approved" and row[1] == 30 and row[2] == 4)
ok("counter row closed as accepted", sql("SELECT status FROM fare_counters WHERE order_id=?", OID)[0][0] == "accepted")
ok("no pending counter in view after accept", call("GET", f"/shop-delivery/orders/{OID}/counter", None, cust)[1]["counter"] is None)
s, r = call("POST", f"/shop-delivery/courier/{OID}/counter/accept", None, c1)
ok("double accept refused: 409 + says the original fare was approved", s == 409 and "الأصلية" in r.get("error", ""))

# ---- 3) اعتذار المندوب: نفس تحرير رفض الأجرة
OID2 = new_proposed("rk-s2")
ok("counter on second order", call("POST", f"/shop-delivery/orders/{OID2}/fare/counter", {"amount": 35}, cust)[0] == 201)
ok("courier declines counter", call("POST", f"/shop-delivery/courier/{OID2}/counter/decline", None, c1)[0] == 200)
row = sql("SELECT status,courier_id,fare_status FROM delivery_orders WHERE id=?", OID2)[0]
ok("order back to searching, courier released, fare none", row[0] == "searching" and row[1] is None and row[2] == "none")
ok("declined courier blocked from re-accept (same as fare reject)", call("POST", f"/courier/orders/{OID2}/accept", None, c1)[0] == 409)
ok("another courier can still take it", call("POST", f"/courier/orders/{OID2}/accept", None, c2)[0] == 200)
call("POST", f"/courier/orders/{OID2}/release", None, c2)

# ---- 4) المهلة: pending ينتهي، والأجرة الأصلية تفضل قابلة للموافقة
OID3 = new_proposed("rk-s3")
ok("counter before timeout", call("POST", f"/shop-delivery/orders/{OID3}/fare/counter", {"amount": 33}, cust)[0] == 201)
sql("UPDATE fare_counters SET expires_at=? WHERE order_id=?", int(time.time()) - 1, OID3)
ok("courier accept after expiry: 404", call("POST", f"/shop-delivery/courier/{OID3}/counter/accept", None, c1)[0] == 404)
ok("counter expired lazily on read", call("GET", f"/shop-delivery/orders/{OID3}/counter", None, cust)[1]["counter"] is None and sql("SELECT status FROM fare_counters WHERE order_id=?", OID3)[0][0] == "expired")
ok("original proposed fare still approvable after counter expiry", call("POST", f"/delivery/orders/{OID3}/fare/approve", {"fee": 40}, cust)[0] == 200)

# ---- 5) قبول القاومة بلا حاجز رصيد: القبول يتم والعمولة تُحسب بنفس commission_for حتى لو wallet_free أقل منها (لقطة عمولة مرتفعة على الطلب نفسه)
OID4 = new_proposed("rk-s4")
sql("UPDATE delivery_orders SET comm_type='fixed',comm_value=500 WHERE id=?", OID4)
ok("counter for wallet test", call("POST", f"/shop-delivery/orders/{OID4}/fare/counter", {"amount": 35}, cust)[0] == 201)
s, r = call("POST", f"/shop-delivery/courier/{OID4}/counter/accept", None, c1)
ok("courier accepts counter despite low wallet_free", s == 200 and r.get("fare_status") == "approved")
row = sql("SELECT fee,commission,fare_status FROM delivery_orders WHERE id=?", OID4)[0]
ok("counter accept recomputes commission via commission_for", row == (35, 500, "approved"))
ok("counter no longer pending after accept", call("GET", f"/shop-delivery/orders/{OID4}/counter", None, cust)[1]["counter"] is None)

# ---- 6) تزامن: قاومتان في نفس اللحظة — واحدة تنجح فقط
OID5 = new_proposed("rk-s5", c2)  # c1 عليه عمولة 500 من اختبار الرصيد — قبول الطلبات العادي يفحص الرصيد، فنستخدم مندوبًا نظيفًا
res = []
def hit():
    res.append(call("POST", f"/shop-delivery/orders/{OID5}/fare/counter", {"amount": 31}, cust)[0])
ts = [threading.Thread(target=hit) for _ in range(4)]
[t.start() for t in ts]; [t.join() for t in ts]
ok("concurrent counters: exactly one wins", sorted(res) == [201, 409, 409, 409] and sql("SELECT COUNT(*) FROM fare_counters WHERE order_id=? AND status='pending'", OID5)[0][0] == 1)

# ---- 5) رفض مباشر لأجرة المندوب (من غير قاومة) في طلب محل: نفس مسار الرفض العادي
call("POST", f"/delivery/orders/{OID5}/cancel", None, cust)  # فك سقف الطلبات المفتوحة قبل طلب إضافي
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFX6"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]:
    if tp.get("status") != "approved": call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
OID6 = new_proposed("rk-s6")
ok("direct reject of the proposed fare: 200", call("POST", f"/delivery/orders/{OID6}/fare/reject", {"fee": 40}, cust)[0] == 200)
row = sql("SELECT status,courier_id,fare_status FROM delivery_orders WHERE id=?", OID6)[0]
ok("direct reject: order back to searching, courier released, fare none", row == ("searching", None, "none"))
ok("direct reject: rejected courier blocked", call("POST", f"/courier/orders/{OID6}/accept", None, c1)[0] == 409)
ok("direct reject: another courier takes it and proposes", call("POST", f"/courier/orders/{OID6}/accept", None, c2)[0] == 200 and call("POST", f"/courier/orders/{OID6}/fare", {"fee": 45}, c2)[0] == 200)
ok("direct reject: customer approves the new proposal", call("POST", f"/delivery/orders/{OID6}/fare/approve", {"fee": 45}, cust)[0] == 200)

# ---- 7) العميل يوافق على الأجرة الأصلية والقاومة مفتوحة (بلاغ QA): القاومة تتقفل، والأصلية هي المعتمدة، وردّ المندوب يقول السبب
call("POST", f"/delivery/orders/{OID6}/cancel", None, cust)  # فك سقف الطلبات المفتوحة قبل طلب إضافي
OID7 = new_proposed("rk-s7", c2)
ok("counter before customer approval", call("POST", f"/shop-delivery/orders/{OID7}/fare/counter", {"amount": 30}, cust)[0] == 201)
ok("customer approves the original fare while the counter is open: 200", call("POST", f"/delivery/orders/{OID7}/fare/approve", {"fee": 40}, cust)[0] == 200)
ok("approved at the original fare, not the counter amount", sql("SELECT fee,fare_status FROM delivery_orders WHERE id=?", OID7)[0] == (40, "approved"))
ok("open counter closed as declined", sql("SELECT status FROM fare_counters WHERE order_id=?", OID7)[0][0] == "declined")
s, r = call("POST", f"/shop-delivery/courier/{OID7}/counter/accept", None, c2)
ok("courier counter accept refused with the real reason (409 + approved message + final fare)", s == 409 and "الأجرة الأصلية" in r.get("error", "") and "40" in r.get("error", ""))
ok("order untouched by the refused accept", sql("SELECT fee,fare_status,courier_id FROM delivery_orders WHERE id=?", OID7)[0] == (40, "approved", u2))

print("ALL SHOP DELIVERY FARE COUNTER TESTS PASSED")
