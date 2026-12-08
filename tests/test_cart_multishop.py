import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# السلة متعددة المحلات (cart.py): فلاج مطفي، مندوب واحد لعدة محطات، أجرة واحدة، عمولة بنفس الإعداد، كود تسليم، عزل عن delivery_orders.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8993; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
mk = lambda ph: user(ph)
cust, cid = user("01090000003"); cust2, cid2 = user("01090000004"); c1, u1 = user("01090000005"); c2, u2 = user("01090000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}
A = mkshop("01090000001", 1, "مطعم الأمل"); B = mkshop("01090000002", 2, "سوبر النور"); C = mkshop("01090000008", 3, "حلويات الهنا"); D = mkshop("01090000009", 3, "محل رابع")
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def add(t, s, qty=1): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, t)
GOODAD = {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-1"}
def notifs(t):
    r = call("GET", "/notifications", None, t)[1]; return r["items"] if isinstance(r, dict) and "items" in r else (r.get("notifications") if isinstance(r, dict) else r)

# ---- 1) الفلاج مطفي افتراضيًا
ok("settings.cart_enabled=0 no longer closes the cart while shops are on (owner decision)", call("GET", "/cart", None, cust)[0] == 200)
ok("admin settings default off, max 3, 30 min", call("GET", "/admin/cart", None, at)[1] == {"enabled": False, "max_stops": 3, "stop_reply_minutes": 30, "shops_enabled": True})
ok("customer cannot read/write admin settings", call("GET", "/admin/cart", None, cust)[0] == 403 and call("POST", "/admin/cart", {"enabled": True}, cust)[0] == 403 and call("GET", "/admin/cart")[0] == 401)
for bad in ({"enabled": "yes"}, {"max_stops": 0}, {"max_stops": 21}, {"stop_reply_minutes": "x"}): ok("invalid admin cart settings %s rejected" % bad, call("POST", "/admin/cart", bad, at)[0] == 400)
ok("admin enables the cart", call("POST", "/admin/cart", {"enabled": True}, at)[1]["enabled"] is True)

# ---- 2) السلة: إضافة، حد المحلات، المنطقة، مسح
ok("anonymous gets 401", call("GET", "/cart")[0] == 401)
ok("add items from 3 shops", all(add(cust, s)[0] == 200 for s in (A, B, C)))
r = call("GET", "/cart", None, cust)[1]
ok("cart groups by shop, live prices, reference fee", len(r["shops"]) == 3 and r["items_total"] == 60 and r["reference_fee"] == 25 and r["max_stops"] == 3)
ok("4th shop refused at default limit 3", add(cust, D)[0] == 409)
ok("raising the limit via the setting allows it", call("POST", "/admin/cart", {"max_stops": 4}, at)[0] == 200 and add(cust, D)[0] == 200)
ok("qty 0 removes the line", add(cust, D, 0)[0] == 200 and len(call("GET", "/cart", None, cust)[1]["shops"]) == 3)
ok("bad qty / ids rejected", call("POST", "/cart/items", {"shop_id": A["sid"], "item_id": A["item"], "qty": 999}, cust)[0] == 400 and call("POST", "/cart/items", {"shop_id": A["sid"], "item_id": B["item"], "qty": 1}, cust)[0] == 400)
ok("owner cannot order from own shop", add(A["t"], A)[0] == 403)
ok("clear empties", call("POST", "/cart/clear", {}, cust2)[0] == 200 and call("GET", "/cart", None, cust2)[1]["shops"] == [])
ok("checkout with empty cart refused", call("POST", "/cart/checkout", GOODAD, cust2)[0] == 400)
ok("checkout needs an address", call("POST", "/cart/checkout", {"request_key": "x"}, cust)[0] == 400)

# ---- 3) checkout: كل المحلات تُنبَّه فورًا + بحث مندوب يبدأ + تكرار request_key
ok("lower limit after items exist cannot be bypassed at checkout", call("POST", "/admin/cart", {"max_stops": 2}, at)[0] == 200 and call("POST", "/cart/checkout", GOODAD, cust)[0] == 409)
call("POST", "/admin/cart", {"max_stops": 3}, at)
st, co = call("POST", "/cart/checkout", GOODAD, cust)
ok("checkout creates one searching order with 3 stops and a 6-digit code", st == 201 and co["status"] == "searching" and co["stops"] == 3 and len(co["delivery_code"]) == 6 and co["items_total"] == 60)
OID = co["id"]; CODE = co["delivery_code"]
ok("every shop owner was notified in the same checkout", all(any(n.get("kind") == "cart.stop_new" for n in notifs(s["t"])) for s in (A, B, C)))
ok("cart emptied after checkout", call("GET", "/cart", None, cust)[1]["shops"] == [])
st2, dup = call("POST", "/cart/checkout", GOODAD, cust)
ok("duplicate request_key returns the same order, no second order", st2 == 200 and dup["id"] == OID and dup["duplicate"] is True and sqlv("SELECT COUNT(*) FROM cart_orders")[0][0] == 1)
ok("isolation: nothing was written to delivery_orders and old courier list stays empty", sqlv("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0 and call("GET", "/courier/orders", None, c1)[1] == [])

# ---- 4) شاشة المندوب: المحطات ظاهرة، بدون بيانات العميل قبل الموافقة
av = call("GET", "/cart/courier/available", None, c1)[1]
ok("courier sees the pickup places of the trip", len(av) == 1 and [s["shop_name"] for s in av[0]["stops"]] == ["مطعم الأمل", "سوبر النور", "حلويات الهنا"] and av[0]["dropoff_text"] is None)
ok("non-courier gets 403", call("GET", "/cart/courier/available", None, cust2)[0] == 403)
ok("customer cannot accept own order", call("POST", f"/cart/courier/{OID}/accept", {}, cust)[0] == 403)
ok("courier 1 accepts", call("POST", f"/cart/courier/{OID}/accept", {}, c1)[1]["fare_status"] == "draft")
ok("second courier cannot take it", call("POST", f"/cart/courier/{OID}/accept", {}, c2)[0] == 409)
ok("pickup refused before fare approval", call("POST", f"/cart/courier/{OID}/stops/{sqlv('SELECT id FROM cart_stops WHERE seq=1')[0][0]}/picked", {}, c1)[0] == 409)

# ---- 5) الأجرة: اقتراح، رفض، مندوب تاني، إعادة موافقة
ok("bad fares rejected", all(call("POST", f"/cart/courier/{OID}/fare", {"fee": f}, c1)[0] == 400 for f in (0, -5, "x", 100001)))
ok("courier proposes ONE fare for the whole trip", call("POST", f"/cart/courier/{OID}/fare", {"fee": 40}, c1)[1] == {"fee": 40.0, "fare_status": "proposed"})
ok("customer sees the proposal and the commission is stored from the same setting (fixed 4)", call("GET", f"/cart/orders/{OID}", None, cust)[1]["fee"] == 40 and sqlv("SELECT commission FROM cart_orders")[0][0] == 4)
ok("approve with a stale fee is refused", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 35}, cust)[0] == 409)
ok("another customer cannot answer the fare", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 40}, cust2)[0] == 404)
ok("customer rejects: order back to searching, courier 1 excluded", call("POST", f"/cart/orders/{OID}/fare/reject", {}, cust)[1]["status"] == "searching" and call("GET", "/cart/courier/available", None, c1)[1] == [] and call("POST", f"/cart/courier/{OID}/accept", {}, c1)[0] == 409)
ok("courier 2 gets it, proposes a different fare", call("POST", f"/cart/courier/{OID}/accept", {}, c2)[0] == 200 and call("POST", f"/cart/courier/{OID}/fare", {"fee": 45}, c2)[0] == 200)
ok("courier changes the fare again before the answer (re-propose allowed)", call("POST", f"/cart/courier/{OID}/fare", {"fee": 50}, c2)[1]["fee"] == 50 and sqlv("SELECT commission FROM cart_orders")[0][0] == 4)
ok("customer approves the exact fare", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 50}, cust)[1] == {"fare_status": "approved", "fee": 50.0})
ok("fare cannot be changed after approval", call("POST", f"/cart/courier/{OID}/fare", {"fee": 10}, c2)[0] == 409)
mine = call("GET", "/cart/courier/mine", None, c2)[1]
ok("after approval the courier sees the address and the customer", len(mine) == 1 and mine[0]["dropoff_text"] == "عمارة 5 شقة 3" and mine[0]["customer"]["phone"])

# ---- 6) المحلات: قبول/جاهز/رفض في وسط الرحلة، الأجرة تثبت والعميل يتنبه
ST = {r[0]: r[1] for r in sqlv("SELECT seq,id FROM cart_stops ORDER BY seq")}
ok("shop A accepts then marks ready", call("POST", f"/cart/shop/{A['sid']}/stops/{ST[1]}/accept", {}, A["t"])[1]["stop_status"] == "accepted" and call("POST", f"/cart/shop/{A['sid']}/stops/{ST[1]}/ready", {}, A["t"])[1]["stop_status"] == "ready")
ok("a shop cannot touch another shop's stop", call("POST", f"/cart/shop/{B['sid']}/stops/{ST[1]}/accept", {}, B["t"])[0] == 404 and call("POST", f"/cart/shop/{A['sid']}/stops/{ST[2]}/accept", {}, A["t"])[0] == 404)
ok("shop list shows its stop", [x["stop_id"] for x in call("GET", f"/cart/shop/{A['sid']}/stops", None, A["t"])[1]] == [ST[1]])
n0 = len(notifs(cust))
ok("shop B rejects mid-trip: fare stays 50, total drops, customer notified", call("POST", f"/cart/shop/{B['sid']}/stops/{ST[2]}/reject", {"reason": "خلص"}, B["t"])[1]["stop_status"] == "rejected" and sqlv("SELECT fee,fare_status,items_total,status FROM cart_orders")[0] == (50.0, "approved", 40.0, "assigned") and len(notifs(cust)) > n0)
ok("a rejected stop cannot be picked", call("POST", f"/cart/courier/{OID}/stops/{ST[2]}/picked", {}, c2)[0] == 409)
ok("courier cannot head to the customer before collecting", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c2)[0] == 409)
ok("pickup 1 moves the trip to collecting", call("POST", f"/cart/courier/{OID}/stops/{ST[1]}/picked", {}, c2)[1]["stop_status"] == "picked" and sqlv("SELECT status FROM cart_orders")[0][0] == "collecting")
ok("cannot head to customer with a stop still open", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c2)[0] == 409)
ok("customer cannot cancel after a pickup", call("POST", f"/cart/orders/{OID}/cancel", {}, cust)[0] == 409)
ok("courier cannot release after a pickup", call("POST", f"/cart/courier/{OID}/release", {}, c2)[0] == 409)
ok("shop cannot reject after pickup", call("POST", f"/cart/shop/{A['sid']}/stops/{ST[1]}/reject", {}, A["t"])[0] == 409)
ok("pickup 3 (shop never replied: allowed in person)", call("POST", f"/cart/courier/{OID}/stops/{ST[3]}/picked", {}, c2)[0] == 200)
ok("double pickup refused", call("POST", f"/cart/courier/{OID}/stops/{ST[3]}/picked", {}, c2)[0] == 409)

# ---- 7) التسليم بالكود + العمولة مرة واحدة بنفس الإعداد
ok("cannot hand over before arriving", call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c2)[0] == 409)
ok("heading_customer then arrived in order", call("POST", f"/cart/courier/{OID}/advance", {"to": "arrived"}, c2)[0] == 409 and call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c2)[0] == 200 and call("POST", f"/cart/courier/{OID}/advance", {"to": "arrived"}, c2)[0] == 200)
ok("customer tracking shows full cycle with the code", (lambda v: v["status"] == "arrived" and v["delivery_code"] == CODE and [s["stop_status"] for s in v["stops"]] == ["picked", "rejected", "picked"] and len(v["events"]) >= 8 and v["courier"]["phone"])(call("GET", f"/cart/orders/{OID}", None, cust)[1]))
ok("the code is never shown to the courier or in the available list", CODE not in json.dumps(call("GET", "/cart/courier/mine", None, c2)[1]))
bal0 = sqlv("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?", u2)[0][0]
ok("wrong code refused, nothing charged", call("POST", f"/cart/courier/{OID}/handover", {"code": "000000" if CODE != "000000" else "111111"}, c2)[0] == 403 and sqlv("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='cart_order'")[0][0] == 0)
ok("other courier cannot hand over", call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c1)[0] == 404)
ok("right code completes", call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c2)[1]["status"] == "completed")
ok("commission 4 charged once with ref_type cart_order, same ledger", sqlv("SELECT kind,amount,ref_id FROM wallet_entries WHERE ref_type='cart_order'") == [("commission", -4.0, OID)] and sqlv("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?", u2)[0][0] == bal0 - 4)
ok("replaying the handover does not double-charge", call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c2)[0] == 409 and sqlv("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='cart_order'")[0][0] == 1)
ok("existing order-commission lookups don't see it (isolation)", sqlv("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='order'")[0][0] == 0)
ok("reverse-commission is admin only and needs a reason", call("POST", f"/admin/cart/orders/{OID}/reverse-commission", {"reason": "نزاع"}, c2)[0] == 403 and call("POST", f"/admin/cart/orders/{OID}/reverse-commission", {}, at)[0] == 400)
ok("admin reverses once", call("POST", f"/admin/cart/orders/{OID}/reverse-commission", {"reason": "نزاع"}, at)[1] == {"reversed": 4.0} and call("POST", f"/admin/cart/orders/{OID}/reverse-commission", {"reason": "نزاع"}, at)[0] == 409)
ok("commission follows the CURRENT setting at checkout (percent 10 of the fare)", call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 10}, at)[0] == 200)

# ---- 8) طلب تاني: كل المحلات تعتذر ← يتلغى، ومهلة رد المحل، وإلغاء العميل
add(cust, A); add(cust, B); st, o2 = call("POST", "/cart/checkout", {"dropoff_text": "شارع المدرسة", "request_key": "rk-2"}, cust); O2 = o2["id"]
ok("percent commission snapshot at creation", sqlv("SELECT comm_type,comm_value FROM cart_orders WHERE id=?", O2)[0] == ("percent", 10.0))
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
ok("changing the setting later does not change an existing order", call("POST", f"/cart/courier/{O2}/accept", {}, c1)[0] == 200 and call("POST", f"/cart/courier/{O2}/fare", {"fee": 30}, c1)[0] == 200 and sqlv("SELECT commission FROM cart_orders WHERE id=?", O2)[0][0] == 3.0)
S2 = {r[0]: r[1] for r in sqlv("SELECT seq,id FROM cart_stops WHERE cart_order_id=?", O2)}
call("POST", f"/cart/shop/{A['sid']}/stops/{S2[1]}/reject", {}, A["t"]); call("POST", f"/cart/shop/{B['sid']}/stops/{S2[2]}/reject", {}, B["t"])
ok("all stops rejected: order cancelled, courier and customer told", sqlv("SELECT status FROM cart_orders WHERE id=?", O2)[0][0] == "cancelled" and any(n.get("kind") == "cart.cancelled" for n in notifs(cust)) and any(n.get("kind") == "cart.cancelled" for n in notifs(c1)))
ok("a cancelled order can no longer be accepted or answered", call("POST", f"/cart/courier/{O2}/accept", {}, c2)[0] == 409 and call("POST", f"/cart/orders/{O2}/fare/approve", {"fee": 30}, cust)[0] == 409)
add(cust, A); add(cust, C); st, o3 = call("POST", "/cart/checkout", {"dropoff_text": "شارع الجامع", "request_key": "rk-3"}, cust); O3 = o3["id"]
call("POST", "/admin/cart", {"stop_reply_minutes": 1}, at); sqlv("UPDATE cart_stops SET created_at=created_at-3600 WHERE cart_order_id=? AND seq=1", O3)
call("POST", f"/cart/shop/{C['sid']}/stops/{sqlv('SELECT id FROM cart_stops WHERE cart_order_id=? AND seq=2', O3)[0][0]}/accept", {}, C["t"])
ok("shop reply timeout auto-rejects only the silent stop", (call("GET", "/cart", None, cust), [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=? ORDER BY seq", O3)])[1] == ["rejected", "accepted"])
ok("customer can cancel before any pickup", call("POST", f"/cart/orders/{O3}/cancel", {}, cust)[1]["status"] == "cancelled" and call("POST", f"/cart/orders/{O3}/cancel", {}, cust)[0] == 409)
ok("courier release returns the trip to the pool", (lambda: (add(cust, A), call("POST", "/cart/checkout", {"dropoff_text": "شارع النيل", "request_key": "rk-4"}, cust))[1])()[0] == 201)
O4 = sqlv("SELECT MAX(id) FROM cart_orders")[0][0]
ok("accept then release then another courier accepts", call("POST", f"/cart/courier/{O4}/accept", {}, c1)[0] == 200 and call("POST", f"/cart/courier/{O4}/release", {}, c1)[1]["status"] == "searching" and call("POST", f"/cart/courier/{O4}/accept", {}, c2)[0] == 200)

# ---- 9) 10 محلات في طلب واحد (الحد من الإعدادات): كلهم يتنبهوا ومندوب واحد
call("POST", "/admin/cart", {"max_stops": 10, "stop_reply_minutes": 30}, at)
extra = [mkshop("010900001%02d" % i, 1, "محل %d" % i) for i in range(10)]
ok("ten shops fit when the limit is 10", all(add(cust2, s)[0] == 200 for s in extra) and len(call("GET", "/cart", None, cust2)[1]["shops"]) == 10)
st, o10 = call("POST", "/cart/checkout", {"dropoff_text": "حي الزهور", "request_key": "rk-10"}, cust2)
ok("ten stops, all ten owners notified at once, ONE trip", st == 201 and o10["stops"] == 10 and all(any(n.get("kind") == "cart.stop_new" for n in notifs(s["t"])) for s in extra) and sqlv("SELECT COUNT(*) FROM cart_orders WHERE id=?", o10["id"])[0][0] == 1 and len(call("GET", "/cart/courier/available", None, c1)[1][0]["stops"]) == 10)
ok("cart flag off again: the cart stays live and nothing is deleted", call("POST", "/admin/cart", {"enabled": False}, at)[0] == 200 and call("GET", "/cart/orders", None, cust)[0] == 200 and sqlv("SELECT COUNT(*) FROM cart_orders")[0][0] >= 5)
ok("turning shops off closes the cart (404) without deleting data", call("POST", "/admin/shops-settings", {"enabled": False}, at)[0] == 200 and call("GET", "/cart/orders", None, cust)[0] == 404 and sqlv("SELECT COUNT(*) FROM cart_orders")[0][0] >= 5)
print("ALL CART TESTS PASSED")
