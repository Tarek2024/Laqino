import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# مهلة رد المحل (cart_stop_reply_minutes): تقف أول ما مندوب يقبل الطلب أو يقترح أجرة — قرار المالك 6 ديسمبر 2026.
# الطلب اللي عليه مندوب ما يتلغيش بالمهلة، والعميل يقدر يوافق على الأجرة بعد ما المهلة تعدي، والتوست لما الأجرة موجودة ما يقولش «لا توجد أجرة».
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

call("POST", "/admin/cart", {"stop_reply_minutes": 1}, at)  # مهلة دقيقة واحدة عشان الاختبار يعديها بسرعة

# ---- (أ) محطة new من غير مندوب: تتلغي بعد المهلة زي الأول
O1 = mkorder(cust, "rk-guard-a")
age_stop(O1); sweep()
ok("(a) silent stop with no courier is auto-rejected after the timeout", stop_states(O1) == ["rejected"])
ok("(a) the order is cancelled and zeroed like before", order_row(O1)[0] == "cancelled" and order_row(O1)[2] == 0)

# ---- (ب) محطة عليها مندوب قبل (أجرة draft): المهلة تقف
O2 = mkorder(cust, "rk-guard-b1")
ok("(b1) courier accepts the order (fare still draft)", call("POST", f"/cart/courier/{O2}/accept", {}, c1)[1]["fare_status"] == "draft")
age_stop(O2); sweep()
ok("(b1) accepted courier freezes the shop timeout: the stop stays new", stop_states(O2) == ["new"])
ok("(b1) the order stays assigned with its total (not cancelled, not zeroed)", order_row(O2)[:3] == ("assigned", "draft", 20.0) and order_row(O2)[3] == u1)

# ---- (ب) محطة عليها أجرة مقترحة: المهلة تقف كمان
O3 = mkorder(cust, "rk-guard-b2")
call("POST", f"/cart/courier/{O3}/accept", {}, c2)
ok("(b2) courier proposes a fare", call("POST", f"/cart/courier/{O3}/fare", {"fee": 40}, c2)[1] == {"fee": 40.0, "fare_status": "proposed"})
age_stop(O3); sweep()
ok("(b2) proposed fare also freezes the timeout: the stop stays new", stop_states(O3) == ["new"])
ok("(b2) the proposal is still waiting for the customer", order_row(O3)[:3] == ("assigned", "proposed", 20.0))

# ---- (ج) العميل يوافق بعد ما المهلة عدت، والرحلة تكمل
ok("(c) customer approves the fare after the timeout passed", call("POST", f"/cart/orders/{O3}/fare/approve", {"fee": 40}, cust)[1] == {"fare_status": "approved", "fee": 40.0})
ST3 = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=?", O3)[0][0]
ok("(c) the trip continues: courier picks the stop and the order is collecting", call("POST", f"/cart/courier/{O3}/stops/{ST3}/picked", {}, c2)[1]["stop_status"] == "picked" and order_row(O3)[0] == "collecting")

# ---- (د) التوست المضلل: أجرة مقترحة فعلًا لكن الطلب اتلغى (إلغاء العميل) — الرسالة ما تقولش «لا توجد أجرة»
O4 = mkorder(cust, "rk-guard-d")
call("POST", f"/cart/courier/{O4}/accept", {}, c1); call("POST", f"/cart/courier/{O4}/fare", {"fee": 35}, c1)
ok("(d) customer cancels while a fare is proposed", call("POST", f"/cart/orders/{O4}/cancel", {}, cust)[1]["status"] == "cancelled")
code, body = call("POST", f"/cart/orders/{O4}/fare/approve", {"fee": 35}, cust)
ok("(d) approve on a cancelled order says it was cancelled, not 'no proposed fare waiting'", code == 409 and "اتلغى" in body.get("error", "") and "لا توجد أجرة" not in body.get("error", ""))
code, body = call("POST", f"/cart/orders/{O4}/fare/reject", {}, cust)
ok("(d) reject on the same cancelled order gives the same honest message", code == 409 and "اتلغى" in body.get("error", ""))
O5 = mkorder(cust, "rk-guard-e")
code, body = call("POST", f"/cart/orders/{O5}/fare/approve", {"fee": 20}, cust)
ok("(d) an order with no fare at all keeps the original message", code == 409 and body.get("error") == "لا توجد أجرة مقترحة بانتظار ردّك")
print("ALL CART TIMEOUT GUARD TESTS PASSED")
