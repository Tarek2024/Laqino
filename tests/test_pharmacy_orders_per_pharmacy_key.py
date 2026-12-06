import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# طلب منتجات الصيدلية (product_orders.py): مفتاح idempotency لكل صيدلية ولكل محتوى.
# الثغرة اللي التست ده بيحرسها: مفتاح واحد مشترك بين صيديلتين كان بيرجع «duplicate» بطلب الصيدلية الأولى،
# فطلب الصيدلية التانية ما بيتعملش خالص — من غير أي خطأ للعميل. دلوقتي نفس المفتاح بمحتوى مختلف = 409 واضح،
# ونفس المفتاح بنفس المحتوى = إعادة محاولة حقيقية (200 duplicate بنفس الطلب).
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z2 = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cuid = user("01298700003"); call("POST", "/me/region", {"region_id": Z2}, cust)
def mkpharm(ph, nm):
    t, uid = user(ph); call("POST", "/providers/apply", {"name_ar": nm, "region_id": Z2, "address": "شارع " + nm}, t); call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at); return {"t": t, "uid": uid, "name": nm}
P1 = mkpharm("01298700008", "صيدلية النور"); P2 = mkpharm("01298700009", "صيدلية الشفاء")
call("POST", "/admin/products/seed-categories", {}, at)
cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
def offer(ph, title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, ph["t"])[1]
    call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at); return r["id"]
o1 = offer(P1, "كريم مرطب", 120); o2 = offer(P1, "شامبو أطفال", 45.5)
o3 = offer(P2, "فيتامين د", 10); o4 = offer(P2, "مطهر جروح", 7)
sql("INSERT INTO settings(key,value) VALUES('products_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'")
ADDR = "عمارة 5 شقة 3"
def PO(ph, items, key, t=None): return call("POST", f"/medical/pharmacies/{ph['uid']}/order", {"items": items, "dropoff_text": ADDR, "request_key": key}, t or cust)
def key_for(ph, items):  # اللي التطبيق المفروض يعمله: مفتاح لكل صيدلية + لكل محتوى
    return "ph-%d-%s" % (ph["uid"], "-".join("%d:%d" % (i["offer_id"], i["qty"]) for i in items))
def orders(): return call("GET", "/my/product-orders", None, cust)[1]
def byid(oid): return [o for o in orders() if o["id"] == oid][0]

# ---- 1) الثغرة: مفتاح واحد مشترك بين صيديلتين
st, a = PO(P1, [{"offer_id": o1, "qty": 2}], "shared-key-1")
ok("first pharmacy order created", st == 201 and a["status"] == "new")
st, b = PO(P2, [{"offer_id": o3, "qty": 1}], "shared-key-1")
ok("second pharmacy with the SAME key is refused loudly (409), not silently reported as a duplicate", st == 409 and b.get("duplicate") is not True and b.get("existing", {}).get("id") == a["id"])  # العقد اتغيّر: الـ409 بقى بيسمّي الطلب الأول بدل ما يقول «ابعت مفتاح جديد»
ok("no order was created for the second pharmacy", sql("SELECT COUNT(*) FROM product_orders")[0][0] == 1 and sql("SELECT COUNT(*) FROM product_orders WHERE provider_id=?", P2["uid"])[0][0] == 0)

# ---- 2) الإصلاح: مفتاح لكل صيدلية ولكل محتوى → طلبين منفصلين بمحتواهم الصح
i1 = [{"offer_id": o1, "qty": 2}, {"offer_id": o2, "qty": 1}]
i2 = [{"offer_id": o3, "qty": 1}, {"offer_id": o4, "qty": 3}]
st1, r1 = PO(P1, i1, key_for(P1, i1))
st2, r2 = PO(P2, i2, key_for(P2, i2))
ok("two pharmacies in one cart -> two distinct orders", st1 == 201 and st2 == 201 and r1["id"] != r2["id"])
rows = sql("SELECT id,provider_id,items_json,items_total FROM product_orders ORDER BY id")
mine = {r[1]: r for r in rows if r[1] in (P1["uid"], P2["uid"])}
ok("each order belongs to its own pharmacy with its own lines and total", mine[P1["uid"]][3] == 285.5 and mine[P2["uid"]][3] == 31)
ok("stored lines are exactly that pharmacy's lines", [x["id"] for x in json.loads(mine[P1["uid"]][2])] == [o1, o2] and [x["id"] for x in json.loads(mine[P2["uid"]][2])] == [o3, o4])
ok("customer sees both orders with their own lines", [x["offer_id"] for x in byid(r1["id"])["items"]] == [o1, o2] and [x["offer_id"] for x in byid(r2["id"])["items"]] == [o3, o4])
ok("nothing was lost: the second pharmacy got its own row and the first kept both of its orders", sql("SELECT COUNT(*) FROM product_orders WHERE provider_id=?", P2["uid"])[0][0] == 1 and sql("SELECT COUNT(*) FROM product_orders WHERE provider_id=?", P1["uid"])[0][0] == 2)

# ---- 3) نفس المفتاح بنفس المحتوى = إعادة محاولة حقيقية
st, again = PO(P1, i1, key_for(P1, i1))
ok("retry with the same key and same content still returns the same order (200 duplicate)", st == 200 and again.get("duplicate") is True and again["id"] == r1["id"] and sql("SELECT COUNT(*) FROM product_orders WHERE customer_id=? AND request_key=?", cuid, key_for(P1, i1))[0][0] == 1)

# ---- 4) نفس المفتاح بمحتوى مختلف لنفس الصيدلية → رفض واضح
st, bad = PO(P1, [{"offer_id": o2, "qty": 1}], key_for(P1, i1))
ok("same key with different items is refused (409) and the body names the earlier order, not answered with the old order", st == 409 and bad.get("existing", {}).get("id") == r1["id"] and "مفتاح" not in bad.get("error", "") and sql("SELECT COUNT(*) FROM product_orders WHERE customer_id=? AND request_key=?", cuid, key_for(P1, i1))[0][0] == 1)  # العقد اتغيّر: الـ409 بقى صادق وبيسمّي الطلب الأول

# ---- 5) نفس الحماية على مسار السلة الموحدة: السلة فيها صيديلتين = محطتين في طلب واحد، مفيش مفاتيح متشاركة
call("POST", "/admin/shops-settings", {"enabled": True}, at)
for pid, ofid in ((P1["uid"], o1), (P2["uid"], o3)):
    call("POST", "/cart/pharmacy-items", {"provider_id": pid, "offer_id": ofid, "qty": 1}, cust)
st, co = call("POST", "/cart/checkout", {"dropoff_text": ADDR, "request_key": "mixed-two-pharmacies"}, cust)
ok("two pharmacies in the cart -> ONE cart order with two pharmacy stops, no per-pharmacy keys involved", st == 201 and co["product_stops"] == 2 and co["stops"] == 2 and sql("SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=?", co["id"])[0][0] == 2)
print("ALL PER-PHARMACY KEY TESTS PASSED")
