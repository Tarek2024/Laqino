import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# عيب مؤكد بالدليل (7 ديسمبر 2026): GET /api/cart/shop/<id>/stops كان بيرجّع محطة
# تابعة لطلب سلة ملغي بحالة stop_status=new مع order_status=cancelled، فالتطبيق
# يرسم «New» وزرار «Accept stop» لمحل يقدر «يقبل» طلب ملغي.
# السبب الجذري: مسارات الإلغاء بتغيّر حالة الطلب بس، والمحطة تفضل new؛ وقايمة
# المحل مش بتستبعد الطلبات الملغية زي قايمة الصيدلية (cart_rx.py / cart_products.py).
# الإصلاح: (1) الإلغاء يقفل المحطات الحية (حالة متسقة في القاعدة)،
#          (2) قايمة المحل متعرضش محطات طلب ملغي (حماية للبيانات القديمة ولأي مسار إلغاء جديد).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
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
FAILS = []
def ok(n, c, why=""):
    """مش بنخرج على أول فشل: عايزين نشوف كل الحالات اللي كسرت في نفس التشغيل (قبل/بعد)."""
    print(("PASS " if c else "FAIL ") + n + ("" if c or not why else " -- " + str(why)))
    if not c: FAILS.append(n)
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def notifs(t):
    r = call("GET", "/notifications", None, t)[1]; return r["items"] if isinstance(r, dict) and "items" in r else (r.get("notifications") if isinstance(r, dict) else r)

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at); call("POST", "/admin/cart", {"enabled": True}, at)

def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}

A = mkshop("01090000001", 1, "مطعم الإلغاء")
cust, cid = user("01090000003")
GOODAD = {"dropoff_text": "عمارة 5 شقة 3"}
def new_order(key):
    call("POST", "/cart/items", {"shop_id": A["sid"], "item_id": A["item"], "qty": 1}, cust)
    st, co = call("POST", "/cart/checkout", {**GOODAD, "request_key": key}, cust)
    assert st == 201, (st, co)
    return co["id"]
def shop_stops():
    r = call("GET", "/cart/shop/%d/stops" % A["sid"], None, A["t"])
    assert r[0] == 200, r
    return r[1]
def stop_for(oid):
    return [s for s in shop_stops() if s["order_id"] == oid]

# ---- 1) قبل الإلغاء: المحطة ظاهرة للمحل كطلب جديد (السلوك الصح)
o1 = new_order("rk-cancel-1")
s1 = stop_for(o1)
ok("live order: the shop sees its stop as new", len(s1) == 1 and s1[0]["status"] == "new" and s1[0]["order_status"] == "searching")
print("  GET /cart/shop/%d/stops before cancel: %s" % (A["sid"], json.dumps(stop_for(o1), ensure_ascii=False)))

# ---- 2) إلغاء العميل: المحطة متبقاش قابلة للقبول ولا ظاهرة كطلب جديد
st, body = call("POST", "/cart/orders/%d/cancel" % o1, {}, cust)
ok("customer cancel succeeds", st == 200 and body.get("status") == "cancelled")
ok("customer cancel still notifies the shop owner", any(n.get("kind") == "cart.cancelled" for n in notifs(A["t"])))
print("  GET /cart/shop/%d/stops after cancel: %s" % (A["sid"], json.dumps(stop_for(o1), ensure_ascii=False)))
ok("cancelled order: the shop list no longer shows the stop (no ghost 'New' + Accept)",
   stop_for(o1) == [], "returned %s" % stop_for(o1))
ok("cancelled order: the stop row is closed in the DB, not left 'new'",
   [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", o1)] == ["rejected"])
stid = sqlv("SELECT id FROM cart_stops WHERE cart_order_id=?", o1)[0][0]
ok("cancelled order: accepting the stop is refused by the server", call("POST", "/cart/shop/%d/stops/%d/accept" % (A["sid"], stid), {}, A["t"])[0] == 409)
ok("cancelled order: the shop cannot mark it ready either", call("POST", "/cart/shop/%d/stops/%d/ready" % (A["sid"], stid), {}, A["t"])[0] == 409)

# ---- 3) إلغاء الإدارة: نفس الحالة المتسقة
o2 = new_order("rk-cancel-2")
ok("admin-cancel target starts live", len(stop_for(o2)) == 1 and stop_for(o2)[0]["status"] == "new")
st, body = call("POST", "/admin/cart/orders/%d/cancel" % o2, {"reason": "طلب تجريبي ملغي من الإدارة"}, at)
ok("admin cancel succeeds", st == 200 and body.get("status") == "cancelled")
ok("admin cancel: the shop list no longer shows the stop", stop_for(o2) == [], "returned %s" % stop_for(o2))
ok("admin cancel: the stop row is closed in the DB", [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", o2)] == ["rejected"])

# ---- 4) طلب حي جنب الملغي: ما يتأثرش (الإصلاح مش بيلغي الطلبات الشغالة)
o3 = new_order("rk-cancel-3")
live = stop_for(o3)
ok("a live order next to a cancelled one is still listed and acceptable",
   len(live) == 1 and live[0]["status"] == "new" and live[0]["order_status"] == "searching")
ok("the live stop accepts normally", call("POST", "/cart/shop/%d/stops/%d/accept" % (A["sid"], live[0]["stop_id"]), {}, A["t"])[0] == 200)
ok("accepted stop shows accepted for the shop", [s["status"] for s in stop_for(o3)] == ["accepted"])

# ---- 5) بيانات قديمة (زي أوردرات 4 و5 على الإنتاج): محطة new على طلب ملغي متظهرش
#     بنكتب الصف القديم مباشرة (قبل الإصلاح كان الإلغاء بيسيبه new)
c = sqlite3.connect(DB); c.execute("UPDATE cart_orders SET status='cancelled' WHERE id=?", (o3,)); c.commit(); c.close()
ok("legacy inconsistent row (cancelled order + new stop) is hidden from the shop list",
   stop_for(o3) == [], "returned %s" % stop_for(o3))

# ---- 6) ثقب محاسبي (مراجعة 8 ديسمبر 2026): الأدمن يقدر يلغي طلب في collecting،
#     والمحطة اللي استلمها المندوب (picked) كانت تختفي من قايمة المحل = المحل يخسر
#     سجل بضاعة خرجت. القرار: المحطة تفضل ظاهرة بعلامة «ملغي».
o5 = new_order("rk-cancel-5")
stid5 = stop_for(o5)[0]["stop_id"]
c = sqlite3.connect(DB)
c.execute("UPDATE cart_stops SET stop_status='picked' WHERE cart_order_id=?", (o5,))
c.execute("UPDATE cart_orders SET status='collecting' WHERE id=?", (o5,))
c.commit(); c.close()
ok("picked stop is visible to the shop while the order is collecting",
   [s["status"] for s in stop_for(o5)] == ["picked"], "returned %s" % stop_for(o5))
st, body = call("POST", "/admin/cart/orders/%d/cancel" % o5, {"reason": "إلغاء إداري بعد ما المندوب استلم"}, at)
ok("admin can still cancel a collecting order", st == 200 and body.get("status") == "cancelled", (st, body))
rows5 = stop_for(o5)
ok("picked stop stays visible on the cancelled order (accounting record kept)",
   len(rows5) == 1 and rows5[0]["status"] == "picked" and rows5[0]["order_status"] == "cancelled",
   "returned %s" % rows5)
print("  GET /cart/shop/%d/stops after admin cancel of a collecting order: %s" % (A["sid"], json.dumps(rows5, ensure_ascii=False)))
ok("picked stop keeps picked in the DB (cancel does not overwrite the record)",
   [r[0] for r in sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", o5)] == ["picked"])
ok("the shop cannot accept a stop on a cancelled order",
   call("POST", "/cart/shop/%d/stops/%d/accept" % (A["sid"], stid5), {}, A["t"])[0] == 409)
ok("admin cancel notifies the shop owner (same shape as customer cancel)",
   any(n.get("kind") == "cart.cancelled" and "الإدارة" in str(n.get("title") or "") for n in notifs(A["t"])),
   [n.get("title") for n in notifs(A["t"])])

if FAILS:
    print("FAILED: %d حالة" % len(FAILS)); exit(1)
print("ALL PASSED")
