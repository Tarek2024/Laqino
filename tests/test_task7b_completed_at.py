import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# المهمة 7 (تكملة): عمود product_orders.completed_at يُضاف فقط (ALTER ADD COLUMN)، يُختم عند تسليم التوصيل، ويظهر في قائمة طلبات الصيدلية
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, provider_delivery
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
BASE = "http://127.0.0.1:8848"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8848), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones(); Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z1 = Z["فرج الكبرى / الكوم"]
pt, pid = user("01044440001"); call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": Z1, "address": "شارع البحر"}, pt)
call("POST", f"/admin/providers/{pid}/review", {"status": "approved"}, at)
ct, cid = user("01044440002")
now = int(time.time())
# العمود موجود بعد الترقية، وقابل للإضافة على قاعدة قديمة (قيمته NULL افتراضيًا)
cols = [r[1] for r in sql("PRAGMA table_info(product_orders)")]
ok("completed_at added by additive migration", "completed_at" in cols)
sql("INSERT INTO product_orders(customer_id,provider_id,items_json,items_total,note,dropoff_text,status,created_at,updated_at) VALUES(?,?,'[]',20,'','بيت','ready',?,?)", cid, pid, now, now)
poid = sql("SELECT id FROM product_orders WHERE customer_id=? ORDER BY id DESC LIMIT 1", cid)[0][0]
sql("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,status,origin_type) VALUES(?,?,'صيدلية','بيت',20,2,?,?,?,'completed','product_order')", cid, Z1, now, now, now)
doid = sql("SELECT id FROM delivery_orders ORDER BY id DESC LIMIT 1")[0][0]
sql("UPDATE product_orders SET order_id=? WHERE id=?", doid, poid)
ok("a fresh product order has no completion time", sql("SELECT completed_at FROM product_orders WHERE id=?", poid)[0][0] is None)
c = server.db()
try:
    out = provider_delivery.on_completed(c, doid, now + 5); c.commit()
finally: c.close()
ok("completion stamps completed_at exactly once", sql("SELECT completed_at FROM product_orders WHERE id=?", poid)[0][0] == now + 5)
c = server.db()
try:
    provider_delivery.on_completed(c, doid, now + 999); c.commit()
finally: c.close()
ok("a second completion does not overwrite the first time", sql("SELECT completed_at FROM product_orders WHERE id=?", poid)[0][0] == now + 5)
resp = call("GET", "/provider/product-orders", None, pt); print("LIST:", str(resp)[:200]); rows = resp[1] if isinstance(resp[1], list) else (resp[1].get("orders") or resp[1].get("items") or [])
row = [r for r in rows if r["id"] == poid][0]
ok("pharmacy list exposes delivered + completed_at", row["delivered"] is True and row["completed_at"] == now + 5)
ok("pharmacy list keeps delivery_status", row["delivery_status"] == "completed")
print("ALL COMPLETED_AT TESTS PASSED")
