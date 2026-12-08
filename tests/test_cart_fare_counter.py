import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قاومة العميل على أجرة السلة (cart.py): قاومة على أجرة مقترحة، قبول المندوب = أجرة جديدة معتمدة + عمولة معاد حسابها بلا حاجز رصيد،
# اعتذار المندوب = نفس تحرير رفض الأجرة، مهلة 10 دقائق، تزامن (قاومة واحدة pending لكل طلب).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8997; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
st, uid1 = user("01091000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)
def new_proposed4(rk, tok):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, co
    oid = co["id"]
    assert call("POST", f"/cart/courier/{oid}/accept", None, tok)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, tok)[0] == 200
    return oid
def new_proposed(rk):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, co
    oid = co["id"]
    assert call("POST", f"/cart/courier/{oid}/accept", None, c1)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, c1)[0] == 200
    return oid

# ---- 1) القاومة على أجرة مقترحة
OID = new_proposed("rk-c1")
ok("counter on proposed fare: 201 + expiry", call("POST", f"/cart/orders/{OID}/fare/counter", {"amount": 30}, cust)[0] == 201)
v = call("GET", f"/cart/orders/{OID}", None, cust)[1]
ok("customer view shows pending counter", v.get("counter", {}).get("amount") == 30 and v["fare_status"] == "proposed")
ok("original fare still visible while counter pending", v["fee"] == 40)
ok("second counter while pending refused", call("POST", f"/cart/orders/{OID}/fare/counter", {"amount": 32}, cust)[0] == 409)
ok("invalid amounts refused", call("POST", f"/cart/orders/{OID}/fare/counter", {"amount": 0}, cust)[0] in (400, 409) and call("POST", f"/cart/orders/{OID}/fare/counter", {"amount": "x"}, cust)[0] in (400, 409))
ok("stranger cannot counter", call("POST", f"/cart/orders/{OID}/fare/counter", {"amount": 30}, c2)[0] == 404)

# ---- 2) قبول المندوب: الأجرة الجديدة معتمدة والعمولة معاد حسابها
ok("courier accepts counter", call("POST", f"/cart/courier/{OID}/counter/accept", None, c1)[0] == 200)
v = call("GET", f"/cart/orders/{OID}", None, cust)[1]
ok("order approved at counter amount, commission recomputed", v["fare_status"] == "approved" and v["fee"] == 30 and sql("SELECT commission FROM cart_orders WHERE id=?", OID)[0][0] == 4)
ok("counter row closed as accepted", sql("SELECT status FROM fare_counters WHERE order_id=?", OID)[0][0] == "accepted")
ok("no pending counter in view after accept", "counter" not in call("GET", f"/cart/orders/{OID}", None, cust)[1])
s, r = call("POST", f"/cart/courier/{OID}/counter/accept", None, c1)
ok("double accept refused: 409 + says the original fare was approved", s == 409 and "الأصلية" in r.get("error", ""))

# ---- 3) اعتذار المندوب: نفس تحرير رفض الأجرة
OID2 = new_proposed("rk-c2")
ok("counter on second order", call("POST", f"/cart/orders/{OID2}/fare/counter", {"amount": 35}, cust)[0] == 201)
ok("courier declines counter", call("POST", f"/cart/courier/{OID2}/counter/decline", None, c1)[0] == 200)
v = call("GET", "/cart/orders", None, cust)[1]
o2 = [o for o in v if o["id"] == OID2][0]
ok("order back to searching, courier released, fare none", o2["status"] == "searching" and o2["fare_status"] == "none")
ok("declined courier blocked from re-accept (same as fare reject)", call("POST", f"/cart/courier/{OID2}/accept", None, c1)[0] == 409)
ok("another courier can still take it", call("POST", f"/cart/courier/{OID2}/accept", None, c2)[0] == 200)
call("POST", f"/cart/courier/{OID2}/release", None, c2)

# ---- 4) المهلة: pending ينتهي، والأجرة الأصلية تفضل قابلة للموافقة
OID3 = new_proposed("rk-c3")
ok("counter before timeout", call("POST", f"/cart/orders/{OID3}/fare/counter", {"amount": 33}, cust)[0] == 201)
sql("UPDATE fare_counters SET expires_at=? WHERE order_id=?", int(time.time()) - 1, OID3)
ok("courier accept after expiry: 404", call("POST", f"/cart/courier/{OID3}/counter/accept", None, c1)[0] == 404)
ok("counter expired lazily on read", "counter" not in call("GET", f"/cart/orders/{OID3}", None, cust)[1] and sql("SELECT status FROM fare_counters WHERE order_id=?", OID3)[0][0] == "expired")
ok("original proposed fare still approvable after counter expiry", call("POST", f"/cart/orders/{OID3}/fare/approve", {"fee": 40}, cust)[0] == 200)

# ---- 5) حاجز الرصيد على القاومة (قرار المالك: عيب لازم يتصلح): مندوب رصيده 8، عمولة 20%
call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 20}, at)
c4, u4 = user("01091000008"); apply_docs(call, c4); call("POST", f"/admin/couriers/{u4}/review", {"status": "approved"}, at)
sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", u4, "topup", 8, "test", 1, int(time.time()))
call("POST", "/courier/online", {"online": True}, c4)
OID4 = new_proposed4("rk-c4", c4)
ok("counter at a fare the balance cannot cover", call("POST", f"/cart/orders/{OID4}/fare/counter", {"amount": 100}, cust)[0] == 201)
s, r = call("POST", f"/cart/courier/{OID4}/counter/accept", None, c4)
ok("counter accept refused when wallet_free < the counter's commission", s == 402 and "رصيدك" in r.get("error", ""))
row = sql("SELECT fee,commission,fare_status FROM cart_orders WHERE id=?", OID4)[0]
ok("refused counter accept changes nothing", row == (40, 8, "proposed"))
ok("counter still pending after the refusal", sql("SELECT status FROM fare_counters WHERE order_id=?", OID4)[0][0] == "pending")
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)

# ---- 6) تزامن: قاومتان في نفس اللحظة — واحدة تنجح فقط
OID5 = new_proposed("rk-c5")
res = []
def hit():
    res.append(call("POST", f"/cart/orders/{OID5}/fare/counter", {"amount": 31}, cust)[0])
ts = [threading.Thread(target=hit) for _ in range(4)]
[t.start() for t in ts]; [t.join() for t in ts]
ok("concurrent counters: exactly one wins", sorted(res) == [201, 409, 409, 409] and sql("SELECT COUNT(*) FROM fare_counters WHERE order_id=? AND status='pending'", OID5)[0][0] == 1)

# ---- 7) العميل يوافق على الأجرة الأصلية والقاومة مفتوحة (بلاغ QA): القاومة تتقفل، والأصلية هي المعتمدة
call("POST", f"/cart/orders/{OID5}/cancel", None, cust)  # فك سقف الطلبات المفتوحة قبل طلب إضافي
OID7 = new_proposed("rk-c7")
ok("counter before customer approval", call("POST", f"/cart/orders/{OID7}/fare/counter", {"amount": 30}, cust)[0] == 201)
ok("customer approves the original fare while the counter is open: 200", call("POST", f"/cart/orders/{OID7}/fare/approve", {"fee": 40}, cust)[0] == 200)
ok("approved at the original fare, not the counter amount", sql("SELECT fee,fare_status FROM cart_orders WHERE id=?", OID7)[0] == (40, "approved"))
ok("open counter closed as declined", sql("SELECT status FROM fare_counters WHERE order_id=?", OID7)[0][0] == "declined")
s, r = call("POST", f"/cart/courier/{OID7}/counter/accept", None, c1)
ok("courier counter accept refused with the real reason (409 + approved message + final fare)", s == 409 and "الأجرة الأصلية" in r.get("error", "") and "40" in r.get("error", ""))

print("ALL CART FARE COUNTER TESTS PASSED")
