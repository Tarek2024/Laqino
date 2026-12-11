import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ١٦ من المتوسط (11 ديسمبر 2026): طلب سلة فاضل «searching» بلا مندوب ما بينتهيش، وكان
بيتحسب على سقف الـ5 طلبات مفتوحة للأبد فالعميل يتقفل بـ429. التست بيثبت إن الطلبات الميتة
(أقدم من STALE_SEARCH وبلا مندوب) ما بتمنعش طلب جديد، والحديثة لسه بتمنعه."""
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
cust = user("01090000701"); own = user("01090000702")
cid = call("GET", "/me", None, cust)[1]["id"]
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم السقف", "address": "شارع النصر 12", "phone": "01012345678", "region_id": R1}, own)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, own)
iid = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف", "price": 20}, own)[1]["id"]

def stale_orders(n, age):
    now = int(time.time())
    c = sqlite3.connect(DB)
    for i in range(n):
        c.execute("INSERT INTO cart_orders(customer_id,region_id,status,items_total,created_at,updated_at,delivery_code,request_key,dropoff_text,search_started_at) "
                  "VALUES(?,3,'searching',20,?,?,?,?,?,?)", (cid, now - age, now - age, "%06d" % (i + 100), "stale-%d-%d" % (age, i), "عنوان", now - age))
    c.commit(); c.close()

stale_orders(5, 7 * 3600)
call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 1}, cust)
st, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-stale"}, cust)
ok("٥ طلبات ميتة (بلا مندوب وأقدم من STALE_SEARCH) ما بتمنعش طلب جديد", st in (200, 201))

stale_orders(5, 60)
call("POST", "/cart/items", {"shop_id": sid, "item_id": iid, "qty": 1}, cust)
st, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-fresh"}, cust)
ok("٥ طلبات حديثة (دقيقة) لسه بتمنع بـ429", st == 429)
print("كل اختبارات سقف الطلبات المفتوحة نجحت")
