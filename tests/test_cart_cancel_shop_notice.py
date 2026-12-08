import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# إشعار المحل لما العميل يلغي طلب السلة (cart.py): قبل كده الإلغاء كان بيبلّغ المندوب بس،
# فالمحل يفضل مستني طلب العميل لغاه. لازم المحل (والصيدلية في محطة منتجات) ياخدوا إشعار
# بنفس نمط cart.stop_new بتاع الإنشاء: المحل link=shoporders، الصيدلية link=pharmacy.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8972; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def setting(k, v): sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)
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
cust, cuid = user("01094000003"); call("POST", "/me/region", {"region_id": Z2}, cust)
c1, u1 = user("01094000005")
apply_docs(call, c1); call("POST", f"/admin/couriers/{u1}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF0001"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, c1)
def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}
A = mkshop("01094000001", 1, "مطعم الأمل"); B = mkshop("01094000002", 2, "سوبر النور")
def mkpharm(ph, nm):
    t, uid = user(ph); call("POST", "/providers/apply", {"name_ar": nm, "region_id": Z2, "address": "شارع " + nm}, t); call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at); return {"t": t, "uid": uid, "name": nm}
P1 = mkpharm("01094000011", "صيدلية الشفاء")
setting("products_enabled", "1")
call("POST", "/admin/products/seed-categories", {}, at)
CAT = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
OFF = call("POST", "/provider/products", {"title": "كريم مرطب", "category_id": CAT, "price": 120}, P1["t"])[1]["id"]
call("POST", f"/admin/products/{OFF}/review", {"status": "approved"}, at)

def notifs(t):
    r = call("GET", "/notifications", None, t)[1]
    return r["items"] if isinstance(r, dict) and "items" in r else r
def cancel_notices(t, link=None):
    return [n for n in notifs(t) if n.get("kind") == "cart.cancelled" and (link is None or n.get("link") == link)]
def addshop(s, qty=1): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, cust)
def addpharm(qty=1): return call("POST", "/cart/pharmacy-items", {"provider_id": P1["uid"], "offer_id": OFF, "qty": qty}, cust)
def checkout(key): return call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": key}, cust)
def cancel(oid): return call("POST", f"/cart/orders/{oid}/cancel", {}, cust)
def stop_id(oid): return sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)[0][0]

# ---- (أ) طلب من محلين: إلغاء العميل يبلّغ المحلين
ok("(a) two shops in the cart", addshop(A)[0] == 200 and addshop(B)[0] == 200)
st, o = checkout("rk-shop-a"); O1 = o["id"]
ok("(a) checkout is 201 with 2 stops", st == 201 and o["stops"] == 2)
na, nb = len(cancel_notices(A["t"])), len(cancel_notices(B["t"]))
ok("(a) customer cancels", cancel(O1)[1] == {"status": "cancelled"})
ok("(a) shop A was told", len(cancel_notices(A["t"])) == na + 1)
ok("(a) shop B was told", len(cancel_notices(B["t"])) == nb + 1)
last = cancel_notices(A["t"], "shoporders")[-1]
ok("(a) the notice says which order and opens the shop orders screen", last["title"] == "العميل لغى طلب السلة" and last["body"] == "طلب رقم %d" % O1 and last["link"] == "shoporders")

# ---- (ب) طلب مسند لمندوب: المحل ياخد إشعار كمان (الإلغاء مش بس للمندوب)
addshop(A)
st, o = checkout("rk-shop-b"); O2 = o["id"]
ok("(b) courier accepts the order", call("POST", f"/cart/courier/{O2}/accept", {}, c1)[0] == 200)
na = len(cancel_notices(A["t"]))
ok("(b) customer cancels an assigned order", cancel(O2)[0] == 200)
ok("(b) the shop is notified even when a courier was assigned", len(cancel_notices(A["t"])) == na + 1)
ok("(b) the courier is notified too", len([n for n in notifs(c1) if n.get("kind") == "cart.cancelled"]) >= 1)

# ---- (ج) سلة مختلطة: محل + منتجات صيدلية — كل واحد بياخد الإشعار باللينك الصح
ok("(c) mixed cart: shop + pharmacy product", addshop(B)[0] == 200 and addpharm()[0] == 200)
st, o = checkout("rk-shop-c"); O3 = o["id"]
ok("(c) checkout is 201", st == 201)
nb, np_ = len(cancel_notices(B["t"])), len(cancel_notices(P1["t"]))
ok("(c) customer cancels the mixed order", cancel(O3)[0] == 200)
ok("(c) the shop gets the shop-orders link", len(cancel_notices(B["t"], "shoporders")) == nb + 1)
ok("(c) the pharmacy gets the pharmacy link", len(cancel_notices(P1["t"], "pharmacy")) == np_ + 1)

# ---- (د) إلغاء بسبب اعتذار المحلات: المحل مش بياخد إشعار إلغاء من مسار المحل
addshop(B)
st, o = checkout("rk-shop-d"); O4 = o["id"]
nb = len(cancel_notices(B["t"]))
ok("(d) the shop rejects its only stop", call("POST", f"/cart/shop/{B['sid']}/stops/{stop_id(O4)}/reject", {"reason": "خلص"}, B["t"])[0] == 200)
ok("(d) the order is cancelled", sql("SELECT status FROM cart_orders WHERE id=?", O4)[0][0] == "cancelled")
ok("(d) the shop that rejected it gets no extra cancellation notice", len(cancel_notices(B["t"])) == nb)

print("ALL CART CANCEL SHOP NOTICE TESTS PASSED")
