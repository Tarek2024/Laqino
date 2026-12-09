import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# طلبات السلة: (1) حاجز الظهور في /cart/courier/available = المندوب المعتمد + «استقبال الطلبات» مفعّل (is_available).
# قرار المالك 7 ديسمبر 2026: النبضة/آخر ظهور (last_seen) اتشالت من البوابة — بقت مؤشر للوحة الإدارة بس، فطلب السلة بيظهر
# للمندوب حتى لو التطبيق ما بعتش نبضة، لكن ما يظهرش لو هو قافل استقبال الطلبات بنفسه.
# و(2) عمولة غير مغطاة عند التسليم تتسجّل دينًا صريحًا (خصم كامل + حدث + إشعار + debt في الرد) — لا رفض تسليم ولا رصيد سالب في صمت.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"  # اختبار نبض حقيقي: is_online يتنفذ زي الإنتاج
os.environ["LAQINO_WA_VERIFY"] = "0"  # سيرفر الاختبار بلا تحقق واتساب (زي باقي اختبارات السلة)
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8998; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
cust, cid = user("01092000003"); c1, u1 = user("01092000005"); c3, u3 = user("01092000007")
for t, u in ((c1, u1), (c3, u3)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u1).zfill(4)}, c1)  # مندوب 1 له رصيد، مندوب 3 بلا رصيد (0)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c3): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st, uid1 = user("01092000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم النصر", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", f"/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/%d/open" % sid, {}, st)
item = call("POST", f"/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)
def new_order(rk):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, co
    return co["id"], co["delivery_code"]
avail = lambda t, why=False: call("GET", "/cart/courier/available" + ("?why=1" if why else ""), None, t)
bal = lambda u: sql("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?", u)[0][0]

# ---- 1) الظهور: متصل ومستلم = يظهر الطلب
OID, CODE = new_order("rk-g1")
ok("online+receiving courier sees the cart order", [o["id"] for o in avail(c1)[1]] == [OID])
ok("courier with zero balance does not see it (balance gate, owner reversed the old decision)", avail(c3)[1] == [])

# ---- 2) استقبال مقفول: مفيش طلبات سلة تظهر (اختيار المندوب الدائم — قرار المالك 1 ديسمبر، باقٍ بعد قرار 7 ديسمبر)
call("POST", "/courier/online", {"online": False}, c1)
ok("receiving off: available is empty", avail(c1)[1] == [])
s, r = avail(c1, why=True)
ok("receiving off: ?why=1 names the reason", s == 200 and r.get("reason") == "receiving_off" and r.get("items") == [] and r.get("message"))
ok("receiving off: accept is refused", call("POST", f"/cart/courier/{OID}/accept", None, c1)[0] == 403)

# ---- 3) إشارة اتصال قديمة (نبض متوقف) = الطلب يظهر ويتقبل — قرار المالك 7 ديسمبر: النبضة مؤشر للإدارة مش بوابة
call("POST", "/courier/online", {"online": True}, c1)
sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 600, u1)
ok("stale heartbeat: the cart order is still listed (owner decision 7 Dec)", [o["id"] for o in avail(c1)[1]] == [OID])
ok("stale heartbeat: the online indicator still reports the courier as offline (admin display only)", call("GET", "/courier/status", None, c1)[1]["online"] is False)
ok("zero-balance courier still sees nothing (balance gate unchanged)", avail(c3)[1] == [])
call("POST", "/courier/heartbeat", {}, c1)
ok("heartbeat refreshes the indicator", call("GET", "/courier/status", None, c1)[1]["online"] is True)

# ---- 4) العمولة غير مغطاة عند التسليم (شبكة أمان): الرصيد كان مغطي عند القبول واتصرف قبل التسليم ← دين صريح والطلب يكتمل
ok("zero-balance courier cannot accept (balance gate)", call("POST", f"/cart/courier/{OID}/accept", None, c3)[0] == 402)
sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", u3, "topup", 4, "test", 2, int(time.time()))
ok("courier funded with exactly the commission accepts", call("POST", f"/cart/courier/{OID}/accept", None, c3)[0] == 200)
ok("proposes fare 40", call("POST", f"/cart/courier/{OID}/fare", {"fee": 40}, c3)[0] == 200)
ok("customer approves the fare", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 40}, cust)[0] == 200)
ST = sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", OID)[0][0]
ok("picks the only stop", call("POST", f"/cart/courier/{OID}/stops/{ST}/picked", {}, c3)[0] == 200)
ok("heading to customer then arrived", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c3)[0] == 200 and call("POST", f"/cart/courier/{OID}/advance", {"to": "arrived"}, c3)[0] == 200)
sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", u3, "reversal", -4, "test", 3, int(time.time()))  # الرصيد اتصرف بعد القبول
ok("balance drained before delivery", bal(u3) == 0)
s, r = call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c3)
ok("delivery completes (not refused) and reports the debt", s == 200 and r.get("status") == "completed" and r.get("debt") == 4)
ok("full commission charged once, wallet now -4", bal(u3) == -4 and sql("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='cart_order' AND ref_id=?", OID)[0][0] == 1)
ok("explicit debt event recorded", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND event='commission_debt'", OID)[0][0] == 1)
ok("courier told in-app", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='cart.commission_debt'", u3)[0][0] == 1)
ok("audit row for the debt", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.commission_debt' AND target=?", str(OID))[0][0] == 1)
ok("order is completed", sql("SELECT status FROM cart_orders WHERE id=?", OID)[0][0] == "completed")

# ---- 5) العمولة المغطاة: بلا دين وبلا إشعار دين
OID2, CODE2 = new_order("rk-g2")
ok("funded courier accepts", call("POST", f"/cart/courier/{OID2}/accept", None, c1)[0] == 200)
ok("proposes fare 40", call("POST", f"/cart/courier/{OID2}/fare", {"fee": 40}, c1)[0] == 200)
ok("customer approves", call("POST", f"/cart/orders/{OID2}/fare/approve", {"fee": 40}, cust)[0] == 200)
ST2 = sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", OID2)[0][0]
ok("picks stop", call("POST", f"/cart/courier/{OID2}/stops/{ST2}/picked", {}, c1)[0] == 200)
ok("advance to heading then arrived", call("POST", f"/cart/courier/{OID2}/advance", {"to": "heading_customer"}, c1)[0] == 200 and call("POST", f"/cart/courier/{OID2}/advance", {"to": "arrived"}, c1)[0] == 200)
s, r = call("POST", f"/cart/courier/{OID2}/handover", {"code": CODE2}, c1)
ok("covered commission: completes with debt 0", s == 200 and r.get("debt") == 0)
ok("no debt event and wallet debited by 4 only", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND event='commission_debt'", OID2)[0][0] == 0 and bal(u1) == 296)

print("ALL CART COURIER GATE + DEBT TESTS PASSED")
