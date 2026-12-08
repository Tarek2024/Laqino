import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قرار المالك (7 ديسمبر 2026): موافقة المحل إشعار مش بوابة — مندوب قبل = الطلب ماشي لحد التسليم،
# والمحل ممكن ما يفتحش التطبيق خالص. ورقم المحل/الصيدلية لازم يظهر للمندوب عشان يرن.
# السيناريو هنا: المحل مالمسش التطبيق ولا مرة → الطلب بيتسلّم كامل بالمندوب.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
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
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01090000003"); c1, u1 = user("01090000005"); c2, u2 = user("01090000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
tA, uidA = user("01090000001"); SID = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, tA)[1]["id"]
call("POST", "/admin/shops/%d/review" % SID, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % SID, {}, tA)
ITEM = call("POST", "/owner/shops/%d/items" % SID, {"name_ar": "صنف تجريبي", "price": 20}, tA)[1]["id"]

def mkorder(tok, rk):
    """طلب سلة من محل واحد (محطة واحدة new) ويرجع رقمه."""
    ok("checkout %s created" % rk, call("POST", "/cart/items", {"shop_id": SID, "item_id": ITEM, "qty": 1}, tok)[0] == 200)
    st, o = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 7 شقة 2", "request_key": rk}, tok)
    ok("checkout %s is 201" % rk, st == 201)
    return o["id"]
def age_stop(oid):
    """يرجّع created_at بتاع المحطة ساعة للخلف = المهلة (دقيقة) عدت."""
    sqlv("UPDATE cart_stops SET created_at=created_at-3600 WHERE cart_order_id=?", oid)
def sweep():
    """أي نداء سلة بينفّذ _sweep قبل المعالجة."""
    call("GET", "/cart/orders", None, cust)
def order_row(oid):
    return sqlv("SELECT status,fare_status,items_total,courier_id FROM cart_orders WHERE id=?", oid)[0]
def stop_states(oid):
    return [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)]

call("POST", "/admin/cart", {"stop_reply_minutes": 1}, at)

# ============ المحل ما فتحش التطبيق خالص: مندوب قبل → الطلب اكتمل وتسلّم
O = mkorder(cust, "rk-noshop-a")
ok("courier accepts", call("POST", f"/cart/courier/{O}/accept", {}, c1)[1]["fare_status"] == "draft")
ok("courier proposes the fare", call("POST", f"/cart/courier/{O}/fare", {"fee": 40}, c1)[1]["fare_status"] == "proposed")
ok("customer approves the fare", call("POST", f"/cart/orders/{O}/fare/approve", {"fee": 40}, cust)[1]["fare_status"] == "approved")
age_stop(O); sweep()  # المحل سكت لحد ما مهلة الرد عدّت
ok("the shop stop is still new (shop never opened the app)", stop_states(O) == ["new"])
ok("order is not cancelled after the timeout", order_row(O)[0] == "assigned")

# رقم المحل بيظهر للمندوب في طلباته
mine = call("GET", "/cart/courier/mine", None, c1)[1]
mo = [x for x in mine if x.get("id") == O][0]
ok("courier sees the shop phone on the stop", mo["stops"][0].get("shop_phone") == "01012345678")
ok("customer view does NOT expose the shop phone", "shop_phone" not in call("GET", f"/cart/orders/{O}", None, cust)[1]["stops"][0])

# الطلب يكمّل من غير أي موافقة من المحل
ST = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=?", O)[0][0]
ok("courier picks the stop although the shop never accepted", call("POST", f"/cart/courier/{O}/stops/{ST}/picked", {}, c1)[1]["stop_status"] == "picked")
ok("order moves to collecting", order_row(O)[0] == "collecting")
ok("courier heads to the customer", call("POST", f"/cart/courier/{O}/advance", {"to": "heading_customer"}, c1)[1]["status"] == "heading_customer")
ok("courier arrives", call("POST", f"/cart/courier/{O}/advance", {"to": "arrived"}, c1)[1]["status"] == "arrived")
code = call("GET", f"/cart/orders/{O}", None, cust)[1]["delivery_code"]
ok("handover completes the order", call("POST", f"/cart/courier/{O}/handover", {"code": code}, c1)[1]["status"] == "completed")
ok("the shop stop ended as 'picked' without ever being 'accepted' — no shop approval was required",
   sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", O)[0][0] == "picked")
print("ALL CART NO-SHOP-APPROVAL TESTS PASSED")
