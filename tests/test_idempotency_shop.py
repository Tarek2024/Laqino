import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""هيدر Idempotency-Key على طلب العميل من المحل (shop_delivery): نفس الهيدر = طلب واحد،
وهيدر أقصر من 8 حروف = 400. الحماية الأصلية بالـrequest_key والـunique index، والهيدر بقى مصدر تاني للمفتاح."""
import json, os, tempfile, threading, time, urllib.error, urllib.request
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))


def call(m, p, d=None, t=None, hd=None):
    headers = {"Content-Type": "application/json"}; headers.update(hd or {})
    if t: headers["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None, headers, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except ValueError: return e.code, None


def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    # قرار 8 ديسمبر 2026: الطلب من محل بقى عليه حارس منطقة — الفيكستشر لازم منطقة (3)، والمحل في Z2 تحتها.
    import sqlite3 as _sq; _c = _sq.connect(os.environ["LAQINO_DB"]); _c.execute("UPDATE users SET region_id=3 WHERE id=?", (uid,)); _c.commit(); _c.close()
    return t, uid


def sql(q, *a):
    c = server.db(); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
zones = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
Z2 = zones["المجد 55"]
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
call("POST", "/admin/shop-delivery", {"enabled": True}, at)  # الطلب من المحل مفعّل
own, _ = user("01090000001"); cust, _ = user("01090000003")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الاختبار", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, own)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
call("POST", "/owner/shops/%d/open" % sid, {}, own)
iid = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "كشري", "price": 35.5}, own)[1]["id"]
GOOD = {"items": [{"item_id": iid, "qty": 2}], "dropoff_text": "عمارة 5 شقة 3"}

# 1) نفس الهيدر مرتين = طلب واحد
H = {"Idempotency-Key": "shop-order-key-1"}
st1, r1 = call("POST", "/shops/%d/order" % sid, GOOD, cust, H)
ok("shop order created", st1 == 201 and r1.get("id"))
st2, r2 = call("POST", "/shops/%d/order" % sid, GOOD, cust, H)
ok("same header returns the same order (duplicate flag)", st2 in (200, 201) and r2.get("id") == r1["id"] and (r2.get("duplicate") is True or r2 == r1))
ok("only one delivery order row", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 1)

# 2) هيدر قصير = 400 (من غير ما يتعمل طلب)
st3, r3 = call("POST", "/shops/%d/order" % sid, GOOD, cust, {"Idempotency-Key": "short"})
ok("short header rejected with 400", st3 == 400)
ok("still one order row", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 1)

# 3) بلا هيدر = طلب جديد (توافق خلفي)
st4, r4 = call("POST", "/shops/%d/order" % sid, GOOD, cust)
ok("no header = a new order (old behavior)", st4 == 201 and r4.get("id") != r1["id"] and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 2)

print("ALL SHOP ORDER IDEMPOTENCY TESTS PASSED")
