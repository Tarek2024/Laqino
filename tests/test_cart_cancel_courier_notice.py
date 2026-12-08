import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# إشعار إلغاء طلب السلة للمناديب (cart.py): لازم يوصل للمندوب المسند، وكمان للمناديب
# اللي الطلب كان معروض عليهم وقت الإلغاء ولسه مش مسند لمندوب (courier_id = NULL).
# قبل كده الإشعار كان بيتنده بـcourier_id بس، فلما يكون NULL محدش بياخده والطلب يفضل
# في قايمة المناديب من غير ما حد يقولهم إنه اتلغى.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8971; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
cust, cuid = user("01093000003")
c1, u1 = user("01093000005"); c2, u2 = user("01093000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
tA, uidA = user("01093000001"); SID = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, tA)[1]["id"]
call("POST", "/admin/shops/%d/review" % SID, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % SID, {}, tA)
ITEM = call("POST", "/owner/shops/%d/items" % SID, {"name_ar": "صنف تجريبي", "price": 20}, tA)[1]["id"]

def notifs(t):
    r = call("GET", "/notifications", None, t)[1]
    return r["items"] if isinstance(r, dict) and "items" in r else r
def cancel_notices(t, title=None):
    return [n for n in notifs(t) if n.get("kind") == "cart.cancelled" and (title is None or n.get("title") == title)]
def mkorder(rk):
    ok("checkout %s added item" % rk, call("POST", "/cart/items", {"shop_id": SID, "item_id": ITEM, "qty": 1}, cust)[0] == 200)
    st, o = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 7 شقة 2", "request_key": rk}, cust)
    ok("checkout %s is 201" % rk, st == 201)
    return o["id"]
def order_status(oid): return sql("SELECT status,courier_id FROM cart_orders WHERE id=?", oid)[0]
def stop_id(oid): return sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)[0][0]

# ---- (أ) العميل بيلغي والطلب لسه مش مسند لمندوب: كل المناديب اللي الطلب كان معروض عليهم يعرفوا
O1 = mkorder("rk-cancel-a")
ok("(a) the order is searching with no courier", order_status(O1) == ("searching", None))
ok("(a) both couriers see it as available", len(call("GET", "/cart/courier/available", None, c1)[1]) == 1 and len(call("GET", "/cart/courier/available", None, c2)[1]) == 1)
ok("(a) customer cancels", call("POST", f"/cart/orders/{O1}/cancel", {}, cust)[1] == {"status": "cancelled"})
ok("(a) courier 1 got the cancellation notice", len(cancel_notices(c1, "العميل لغى رحلة السلة")) == 1)
ok("(a) courier 2 got it too (order was on both lists, nobody was assigned)", len(cancel_notices(c2, "العميل لغى رحلة السلة")) == 1)
ok("(a) the notice is written on a real courier account, not an empty user_id", sql("SELECT COUNT(*) FROM notifications WHERE kind='cart.cancelled' AND link='courier' AND user_id IN (?,?)", u1, u2)[0][0] == 2 and sql("SELECT COUNT(*) FROM notifications WHERE kind='cart.cancelled' AND link='courier' AND user_id NOT IN (?,?)", u1, u2)[0][0] == 0)
ok("(a) the cancelled order left both courier lists", call("GET", "/cart/courier/available", None, c1)[1] == [] and call("GET", "/cart/courier/available", None, c2)[1] == [])

# ---- (ب) إلغاء بسبب مهلة/اعتذار المحل والطلب مش مسند: نفس الإشعار
O2 = mkorder("rk-cancel-b")
ok("(b) the shop rejects the only stop", call("POST", f"/cart/shop/{SID}/stops/{stop_id(O2)}/reject", {"reason": "خلص"}, tA)[0] == 200)
ok("(b) the order is cancelled by the shop timeout path", order_status(O2)[0] == "cancelled")
ok("(b) both couriers were told the trip was cancelled", len(cancel_notices(c1, "اتلغت رحلة السلة")) == 1 and len(cancel_notices(c2, "اتلغت رحلة السلة")) == 1)

# ---- (ج) مندوب رفض الطلب قبل الإلغاء مايتشالش: مش معروض عليه أصلًا
O3 = mkorder("rk-cancel-c")
ok("(c) courier 1 rejects the order", call("POST", f"/cart/courier/{O3}/reject", {}, c1)[0] == 200)
n1, n2 = len(cancel_notices(c1)), len(cancel_notices(c2))
ok("(c) customer cancels while still searching", call("POST", f"/cart/orders/{O3}/cancel", {}, cust)[0] == 200)
ok("(c) the courier who rejected it is not notified again", len(cancel_notices(c1)) == n1)
ok("(c) the courier still seeing it is notified", len(cancel_notices(c2)) == n2 + 1)

# ---- (د) طلب مسند لمندوب: الإشعار للمسند بس (مرة واحدة)
O4 = mkorder("rk-cancel-d")
ok("(d) courier 1 accepts the order", call("POST", f"/cart/courier/{O4}/accept", {}, c1)[0] == 200)
n1, n2 = len(cancel_notices(c1)), len(cancel_notices(c2))
ok("(d) customer cancels an assigned order", call("POST", f"/cart/orders/{O4}/cancel", {}, cust)[0] == 200)
ok("(d) the assigned courier is told exactly once", len(cancel_notices(c1)) == n1 + 1 and cancel_notices(c1, "العميل لغى رحلة السلة")[-1]["body"] is None)
ok("(d) a courier who was never offered the assigned order gets nothing", len(cancel_notices(c2)) == n2)
ok("(d) no duplicate notice rows for the same order", sql("SELECT COUNT(*) FROM notifications WHERE kind='cart.cancelled' AND ref_type='cart_order' AND ref_id=? AND user_id=?", O4, u1)[0][0] == 1)

print("ALL CART CANCEL COURIER NOTICE TESTS PASSED")
