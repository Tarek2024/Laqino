import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# مراجعة 8 ديسمبر 2026 — ثقب محاسبي في قايمة الصيدلية:
# الأدمن يقدر يلغي طلب في collecting، والمحطة اللي استلمها المندوب (stop_status='picked')
# كانت تختفي من قايمة الصيدلية (فلتر o.status!='cancelled') = الصيدلية تخسر سجل بضاعة خرجت.
# القرار: المحطات picked تفضل ظاهرة على الطلب الملغي بعلامة «ملغي»، زي المحل بالظبط.
# الحالات: محطة روشتة (GET /cart/provider/stops) + محطة منتجات (GET /cart/pharmacy/stops).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8972; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
FAILS = []
def ok(n, c, why=""):
    print(("PASS " if c else "FAIL ") + n + ("" if c or not why else " -- " + str(why)))
    if not c: FAILS.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; uid = call("GET", "/me", None, t)[1]["id"]
    # قرار 8 ديسمبر 2026: حساب مسجّل بلا منطقة بقى CART_NO_REGION على السلة — الفيكستشر لازم يحدد منطقة (3).
    sql("UPDATE users SET region_id=3 WHERE id=?", uid); return t, uid

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/cart", {"enabled": True}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)  # cart.enabled = shops.enabled
call("POST", "/admin/cart/rx", {"enabled": True}, at)   # فلاج سلة الروشتات
sql("INSERT OR REPLACE INTO settings VALUES('products_enabled','1')")  # فلاج منتجات الصيدليات

def mkpharm(ph, nm):
    t, uid = user(ph)
    sql("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.0,31.0)", uid, nm, "pharmacy", Z2, "شارع " + nm, int(time.time()))
    return {"t": t, "uid": uid, "name": nm}
def mkrx(cust_id):
    sql("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'x','forwarded',?,'rx')", cust_id, Z2, int(time.time()))
    return sql("SELECT MAX(id) FROM prescriptions")[0][0]
def reply(rid, ph, items):
    price = sum((p or 0) * q for _, q, p, a in items if a)
    sql("INSERT OR REPLACE INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,NULL,?)", rid, ph["uid"], "available", price, int(time.time()))
    sql("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", rid, ph["uid"])
    for n, (nm, q, p, a) in enumerate(items, 1):
        sql("INSERT OR REPLACE INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,?,?,?)", rid, ph["uid"], n, nm, q, p, 1 if a else 0)
    return price

P1 = mkpharm("01091000001", "صيدلية الشفاء")
cust, cid = user("01091000010")
R1 = mkrx(cid); reply(R1, P1, [("بنادول", 2, 15, True)])
st, body = call("POST", "/cart/rx-reply", {"prescription_id": R1, "provider_id": P1["uid"]}, cust)
ok("pharmacy reply added to the cart", st == 200, (st, body))
st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-rx-cancel"}, cust)
ok("cart checkout with an rx stop", st == 201, (st, co))
oid = co["id"]

def rx_stops():
    r = call("GET", "/cart/provider/stops", None, P1["t"]); assert r[0] == 200, r; return r[1]
def product_stops():
    r = call("GET", "/cart/pharmacy/stops", None, P1["t"]); assert r[0] == 200, r; return r[1]

ok("rx stop is visible to the pharmacy while the order is live",
   [(s["status"], s["order_status"]) for s in rx_stops()] == [("new", "searching")], rx_stops())

# المندوب استلم بضاعة الصيدلية، والطلب بقى collecting
stid = rx_stops()[0]["stop_id"]
sql("UPDATE cart_rx_stops SET stop_status='picked',picked_at=? WHERE id=?", int(time.time()), stid)
sql("UPDATE cart_orders SET status='collecting' WHERE id=?", oid)
# محطة منتجات لنفس الطلب/الصيدلية (الجدول التاني)
sql("INSERT INTO cart_product_stops(cart_order_id,seq,provider_id,items_json,items_total,note,stop_status,picked_at,created_at) VALUES(?,?,?,?,?,NULL,'picked',?,?)",
    oid, 2, P1["uid"], json.dumps([{"id": 1, "name": "كريم", "price": 40.0, "qty": 1}]), 40.0, int(time.time()), int(time.time()))

st, body = call("POST", "/admin/cart/orders/%d/cancel" % oid, {"reason": "إلغاء إداري بعد ما المندوب استلم"}, at)
ok("admin can still cancel a collecting order", st == 200 and body.get("status") == "cancelled", (st, body))

rows = rx_stops()
ok("rx picked stop stays visible on the cancelled order (accounting record kept)",
   len(rows) == 1 and rows[0]["status"] == "picked" and rows[0]["order_status"] == "cancelled", "returned %s" % rows)
print("  GET /cart/provider/stops after admin cancel: %s" % json.dumps(rows, ensure_ascii=False))
prows = product_stops()
ok("product picked stop stays visible on the cancelled order",
   len(prows) == 1 and prows[0]["status"] == "picked" and prows[0]["order_status"] == "cancelled", "returned %s" % prows)
print("  GET /cart/pharmacy/stops after admin cancel: %s" % json.dumps(prows, ensure_ascii=False))
ok("rx stop keeps picked in the DB (cancel does not overwrite the record)",
   [r[0] for r in sql("SELECT stop_status FROM cart_rx_stops WHERE cart_order_id=?", oid)] == ["picked"])
ok("the pharmacy cannot accept a stop on a cancelled order",
   call("POST", "/cart/provider/stops/%d/accept" % stid, {}, P1["t"])[0] == 409)

# طلب حي جنب الملغي ما يتأثرش (روشتة تانية عشان الرد مايتطلبش مرتين)
R2 = mkrx(cid); reply(R2, P1, [("فيتامين", 1, 40, True)])
st, _b = call("POST", "/cart/rx-reply", {"prescription_id": R2, "provider_id": P1["uid"]}, cust)
st2, co3 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-rx-live"}, cust)
ok("a new live order still lists its rx stop normally",
   st == 200 and st2 == 201 and any(s["status"] == "new" and s["order_status"] == "searching" for s in rx_stops()), (st, st2, rx_stops()))

if FAILS:
    print("FAILED: %d حالة" % len(FAILS)); exit(1)
print("ALL PASSED")
