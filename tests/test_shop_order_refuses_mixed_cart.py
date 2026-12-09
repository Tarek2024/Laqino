import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# سلة مختلطة (محل + منتجات صيدلية): الطلب لازم يروح في مسار السلة الواحد.
# المسار القديم (POST /shops/<id>/order) بياخد أصناف المحل بس، فلو اتنادى وسلة العميل فيها منتجات صيدلية
# الطلب يطلع ناقص والمنتجات تفضل في السلة — ضياع صامت. التست ده يثبت إن السيرفر بقى يرفض بـ409
# ورسالة واضحة، وإن الرفض مابيمسّش الحالة الطبيعية (سلة محل بس) ولا الفلاج المطفي.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8997; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
call("POST", "/admin/shops-settings", {"enabled": True}, at)  # السلة شغالة طول ما المحلات شغالة
call("POST", "/admin/shop-delivery", {"enabled": True}, at)  # مسار المحل القديم (POST /shops/<id>/order) مفتوح
cust, cuid = user("01092000021"); call("POST", "/me/region", {"region_id": Z2}, cust)
def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}
A = mkshop("01092000031", 1, "مطعم الأمل")
t, puid = user("01092000032"); call("POST", "/providers/apply", {"name_ar": "صيدلية الشفاء", "region_id": Z2, "address": "شارع الصيدلية"}, t); call("POST", f"/admin/providers/{puid}/review", {"status": "approved"}, at)
call("POST", "/admin/products/seed-categories", {}, at)
cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
r = call("POST", "/provider/products", {"title": "كريم مرطب", "category_id": cat, "price": 120}, t)[1]
call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at); o1 = r["id"]
ADD = lambda qty=1: call("POST", "/cart/pharmacy-items", {"provider_id": puid, "offer_id": o1, "qty": qty}, cust)
addshop = lambda qty=1: call("POST", "/cart/items", {"shop_id": A["sid"], "item_id": A["item"], "qty": qty}, cust)
cartof = lambda: call("GET", "/cart", None, cust)[1]
legacy = lambda: call("POST", f"/shops/{A['sid']}/order", {"items": [{"item_id": A["item"], "qty": 1}], "dropoff_text": "عمارة 5 شقة 3", "request_key": "legacy-%d" % int(time.time() * 1000)}, cust)

setting("products_enabled", "1")

# ---- 1) سلة مختلطة + مسار المحل القديم = رفض واضح، مفيش طلب ناقص
ok("mixed cart: shop item + pharmacy product both in the cart", addshop()[0] == 200 and ADD()[0] == 200 and len(cartof()["shops"]) == 1 and len(cartof()["pharmacy_products"]) == 1)
st, r1 = legacy()
ok("legacy single-shop order refuses a cart that holds pharmacy products (409)", st == 409 and "منتجات صيدلية" in r1.get("error", "") and "السلة" in r1.get("error", ""))
ok("nothing was created: no delivery order went out with shop lines only", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0 and sql("SELECT COUNT(*) FROM shop_delivery_links")[0][0] == 0)
ok("the cart is untouched, so the customer can still finish it in one order", len(cartof()["shops"]) == 1 and len(cartof()["pharmacy_products"]) == 1 and cartof()["items_total"] == 140)

# ---- 2) نفس العميل بعد ما شال المنتج: المسار القديم يرجع يشتغل عادي (مفيش كسر للحالة الطبيعية)
ok("pharmacy line removed (qty=0)", ADD(0)[0] == 200 and cartof()["pharmacy_products"] == [])
st, r2 = legacy()
ok("shop-only order on the legacy path still works (201)", st == 201 and r2.get("items_total") == 20 and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 1)

# ---- 3) المسار المختلط كامل: نفس السلة المختلطة تطلع طلب واحد بمحطتين (الاختيار: نكمّل المسار مش نمنع الخلط)
sql("DELETE FROM delivery_orders"); sql("DELETE FROM shop_delivery_links"); sql("DELETE FROM cart_items")
ok("mixed cart again", addshop()[0] == 200 and ADD()[0] == 200)
st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "mix-one"}, cust)
ok("mixed cart checkout -> ONE order with shop + pharmacy stops, one fee, one code", st == 201 and co["stops"] == 2 and co["product_stops"] == 1 and co["items_total"] == 140 and co["reference_fee"] == 25 and len(co["delivery_code"]) == 6)
ok("the pharmacy lines are inside the order, not left behind in the cart", sql("SELECT COUNT(*) FROM cart_product_stops")[0][0] == 1 and sql("SELECT COUNT(*) FROM cart_items WHERE kind='pharmacy_product'")[0][0] == 0)

# ---- 4) الفلاج مطفي: صفوف قديمة متبقية في السلة ممنوع تعطّل الطلب القديم (سلوك اليوم زي ما هو)
setting("products_enabled", "0")
sql("INSERT INTO cart_items(cart_id,kind,source_id,item_id,qty,option_key,options_json,created_at) VALUES((SELECT id FROM carts WHERE customer_id=?),'pharmacy_product',?,?,1,'','[]',?)", cuid, puid, o1, int(time.time()))
st, r3 = legacy()
ok("products flag off: a leftover pharmacy row does not block the legacy shop order", st == 201 and "error" not in r3)

print("ALL MIXED-CART GUARD TESTS PASSED")
