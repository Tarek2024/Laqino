import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بندان من المتوسط (11 ديسمبر 2026):
٢٢) السلة كانت بتقول «قابل للطلب» وفيه سطر صنفه مش متاح — العميل يكتشف بـ409 عند الدفع.
٢١) «توصيل من المحل» كان بيقفل الطلب completed والمحطة تفضل new، فلوحة المحل ترسم «قبلت الطلب»
    وترجع 409 على طلب خلص."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": 3}, t); return t

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; R1 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": R1, "fee": 25}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
cust = user("01090000601"); own = user("01090000602")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم السلة", "address": "شارع النصر 12", "phone": "01012345678", "region_id": R1}, own)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, own)
iid = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف", "price": 20}, own)[1]["id"]
call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 2}, cust)

g = call("GET", "/cart", None, cust)[1]
ok("السلة قابلة للطلب والصنف متاح", g["shops"][0]["orderable"] is True)
sqlv("UPDATE shop_items SET is_available=0 WHERE id=?", iid)
g = call("GET", "/cart", None, cust)[1]
ok("بعد ما الصنف بقى غير متاح: orderable=False (مش True)", g["shops"][0]["orderable"] is False)
ok("السطر لسه ظاهر ومعلّم غير متاح", g["shops"][0]["lines"][0].get("unavailable") is True)
sqlv("UPDATE shop_items SET is_available=1 WHERE id=?", iid)
ok("رجع متاح: orderable=True تاني", call("GET", "/cart", None, cust)[1]["shops"][0]["orderable"] is True)

st, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-21"}, cust)
ok("الدفع اتعمل والطلب searching", st in (200, 201) and sqlv("SELECT status FROM cart_orders ORDER BY id DESC LIMIT 1")[0][0] in ("searching", "assigned"))
oid = sqlv("SELECT id FROM cart_orders ORDER BY id DESC LIMIT 1")[0][0]
ok("المحطة لسه new قبل التسليم من المحل", sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", oid)[0][0] == "new")
st, body = call("POST", "/admin/cart/orders/%d/shop-delivery" % oid, {"reason": "المحل وصّل بنفسه"}, at)
ok("«توصيل من المحل» اتعمل", st == 200 and body.get("shop_delivery") is True)
ok("الطلب بقى completed", sqlv("SELECT status FROM cart_orders WHERE id=?", oid)[0][0] == "completed")
ok("المحطة ما فضلتش new (مفيش زرار «قبلت الطلب» على طلب خلص)",
   sqlv("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", oid)[0][0] != "new")
print("كل اختبارات السلة (٢١ و٢٢) نجحت")
