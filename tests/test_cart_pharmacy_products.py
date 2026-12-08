import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# منتج الصيدلية داخل السلة متعددة المحلات (cart_products.py): سلة مختلطة محل + صيدلية ← طلب واحد، مندوب واحد، كود واحد، أجرة واحدة.
# السعر من السيرفر، رفض تغيّر السعر عند الدفع، المنطقة، max_stops، request_key المكرر، وعدم المساس بمسار المحلات ولا بمسار الروشتات.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8995; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None, hdr=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {}), **(hdr or {})}, method=m)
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
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2, Z3 = Z["المجد 55"], Z["العاقولة"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)  # السلة شغالة طول ما المحلات شغالة
cust, cuid = user("01092000003"); cust2, cuid2 = user("01092000004")
for t in (cust, cust2): call("POST", "/me/region", {"region_id": Z2}, t)
c1, u1 = user("01092000005")
apply_docs(call, c1); call("POST", f"/admin/couriers/{u1}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF0001"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, c1)
def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}
A = mkshop("01092000001", 1, "مطعم الأمل"); B = mkshop("01092000002", 2, "سوبر النور")
def mkpharm(ph, nm, region=Z2):
    t, uid = user(ph); call("POST", "/providers/apply", {"name_ar": nm, "region_id": region, "address": "شارع " + nm}, t); call("POST", f"/admin/providers/{uid}/review", {"status": "approved"}, at); return {"t": t, "uid": uid, "name": nm}
P1 = mkpharm("01092000011", "صيدلية الشفاء"); P2 = mkpharm("01092000012", "صيدلية بعيدة", region=Z3)
call("POST", "/admin/products/seed-categories", {}, at)
cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
def offer(ph, title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, ph["t"])[1]
    call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at); return r["id"]
o1 = offer(P1, "كريم مرطب", 120); o2 = offer(P1, "شامبو أطفال", 45.5); o3 = offer(P2, "منتج صيدلية بعيدة", 10)
ADD = lambda t, pid, ofid, qty=1, **kw: call("POST", "/cart/pharmacy-items", {"provider_id": pid, "offer_id": ofid, "qty": qty, **kw}, t)
addshop = lambda t, s, qty=1: call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, t)
def notifs(t):
    r = call("GET", "/notifications", None, t)[1]; return r["items"] if isinstance(r, dict) and "items" in r else r
def cartof(t): return call("GET", "/cart", None, t)[1]
def checkout(t, key): return call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": key}, t)
def cancel(t, oid): return call("POST", f"/cart/orders/{oid}/cancel", {}, t)

# ---- 1) الفلاج مطفي افتراضيًا: مفيش منتجات صيدلية في السلة ولا مسار
ok("products off: pharmacy-items 404 and no pharmacy_products in the cart", ADD(cust, P1["uid"], o1)[0] == 404 and "pharmacy_products" not in cartof(cust))
setting("products_enabled", "1")
ok("products on: pharmacy_products group appears empty", cartof(cust).get("pharmacy_products") == [] and cartof(cust)["items_total"] == 0)

# ---- 2) الإضافة: السعر من السيرفر، مش من العميل
st, r = ADD(cust, P1["uid"], o1, price=1, subtotal=1)
ok("add product -> 200 with the SERVER price (client price ignored)", st == 200 and r["price"] == 120 and r["title"] == "كريم مرطب" and r["pharmacy"] == "صيدلية الشفاء")
c = cartof(cust); g = c["pharmacy_products"][0]
ok("cart shows the pharmacy group with live price, one stop, total = product total", len(c["pharmacy_products"]) == 1 and g["provider_id"] == P1["uid"] and g["orderable"] is True and g["lines"][0]["price"] == 120 and g["subtotal"] == 120 and c["items_total"] == 120)
ok("cart_items row uses kind=pharmacy_product (source=provider, item=offer)", sql("SELECT kind,source_id,item_id,qty FROM cart_items WHERE kind='pharmacy_product'") == [("pharmacy_product", P1["uid"], o1, 1)])

# ---- 3) تحقق الإدخال والصلاحيات
ok("qty 0 is a removal, not an add (200)", ADD(cust, P1["uid"], o1, 0)[0] == 200)
ok("bad qty / ids rejected", all(ADD(cust, P1["uid"], o1, q)[0] == 400 for q in (999, -1, "x", True)) and call("POST", "/cart/pharmacy-items", {"provider_id": "x", "offer_id": o1, "qty": 1}, cust)[0] == 400)
ok("unknown offer / offer of another pharmacy -> 404", ADD(cust, P1["uid"], 99999)[0] == 404 and ADD(cust, P1["uid"], o3)[0] == 404)
ok("pharmacy cannot order from itself -> 403", ADD(P1["t"], P1["uid"], o1)[0] == 403)
ok("anonymous -> 401", call("POST", "/cart/pharmacy-items", {"provider_id": P1["uid"], "offer_id": o1, "qty": 1})[0] == 401)
sql("UPDATE product_offers SET available=0 WHERE id=?", o2); ok("unavailable offer -> 409", ADD(cust, P1["uid"], o2)[0] == 409); sql("UPDATE product_offers SET available=1 WHERE id=?", o2)
sql("UPDATE product_offers SET confirmed_at=? WHERE id=?", int(time.time()) - 40 * 86400, o2); ok("stale (not re-confirmed) offer -> 409", ADD(cust, P1["uid"], o2)[0] == 409); sql("UPDATE product_offers SET confirmed_at=? WHERE id=?", int(time.time()), o2)

# ---- 4) الكمية والتكرار: سطر واحد لكل عرض ومحطة واحدة لكل صيدلية
ok("qty 2 for the same offer updates the line, no duplicate line", ADD(cust, P1["uid"], o1, 2)[0] == 200 and sql("SELECT COUNT(*),MAX(qty) FROM cart_items WHERE kind='pharmacy_product'")[0] == (1, 2) and cartof(cust)["items_total"] == 240)
ok("qty 0 removes the line", ADD(cust, P1["uid"], o1, 0)[0] == 200 and cartof(cust)["pharmacy_products"] == [] and cartof(cust)["items_total"] == 0)
ok("two products from the same pharmacy = one station", ADD(cust, P1["uid"], o1, 2)[0] == 200 and ADD(cust, P1["uid"], o2)[0] == 200 and len(cartof(cust)["pharmacy_products"]) == 1 and cartof(cust)["items_total"] == 285.5)

# ---- 5) سلة مختلطة: محل + صيدلية ← طلب واحد بمحطتين وأجرة واحدة وكود واحد
ok("mixed cart: shop + pharmacy group together", addshop(cust, A)[0] == 200 and len(cartof(cust)["shops"]) == 1 and len(cartof(cust)["pharmacy_products"]) == 1 and cartof(cust)["items_total"] == 305.5)
st, co = checkout(cust, "mix-1")
ok("checkout -> ONE order, two stops (shop + pharmacy_product), one code, one fee", st == 201 and co["status"] == "searching" and co["stops"] == 2 and co["product_stops"] == 1 and len(co["delivery_code"]) == 6 and co["items_total"] == 305.5 and co["reference_fee"] == 25)
OID = co["id"]; CODE = co["delivery_code"]
ok("exactly one cart_order, one shop stop, one product stop", sql("SELECT COUNT(*) FROM cart_orders")[0][0] == 1 and sql("SELECT COUNT(*) FROM cart_stops")[0][0] == 1 and sql("SELECT COUNT(*) FROM cart_product_stops")[0][0] == 1)
ok("cart emptied after checkout and product lines deleted", cartof(cust)["shops"] == [] and cartof(cust)["pharmacy_products"] == [] and sql("SELECT COUNT(*) FROM cart_items")[0][0] == 0)
ok("both the shop and the pharmacy were notified at checkout", any(n.get("kind") == "cart.stop_new" for n in notifs(A["t"])) and any(n.get("kind") == "cart.stop_new" for n in notifs(P1["t"])))
v = call("GET", f"/cart/orders/{OID}", None, cust)[1]
ok("customer sees two stops: shop + pharmacy_product with pharmacy name, no prescription", [s["stop_type"] for s in v["stops"]] == ["shop", "pharmacy_product"] and v["stops"][1]["pharmacy_name"] == "صيدلية الشفاء" and v["stops"][1]["prescription_id"] is None and v["items_total"] == 305.5)
ok("pharmacy stop lines carry the server price and qty", [(l["offer_id"], l["price"], l["qty"]) for l in v["stops"][1]["items"]] == [(o1, 120.0, 2), (o2, 45.5, 1)])
ok("nothing leaked into delivery_orders", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0)

# ---- 6) المندوب: محطتين، أجرة واحدة، كود واحد
av = call("GET", "/cart/courier/available", None, c1)[1]
ok("courier sees the trip with both pickups", len(av) == 1 and [s["stop_type"] for s in av[0]["stops"]] == ["shop", "pharmacy_product"] and av[0]["dropoff_text"] is None)
ok("courier accepts the single trip", call("POST", f"/cart/courier/{OID}/accept", {}, c1)[1]["fare_status"] == "draft")
ok("one fare for the whole trip", call("POST", f"/cart/courier/{OID}/fare", {"fee": 40}, c1)[1] == {"fee": 40.0, "fare_status": "proposed"})
ok("customer approves the fare once for the whole trip", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 40}, cust)[1]["fare_status"] == "approved")
sid1 = sql("SELECT id FROM cart_stops WHERE cart_order_id=?", OID)[0][0]; pid1 = sql("SELECT id FROM cart_product_stops WHERE cart_order_id=?", OID)[0][0]
ok("pickup refused before fare approval is not the case now: shop stop picked", call("POST", f"/cart/courier/{OID}/stops/{sid1}/picked", {}, c1)[0] == 200)
ok("pharmacy product stop picked through its own route", call("POST", f"/cart/courier/{OID}/product-stops/{pid1}/picked", {}, c1)[0] == 200)
ok("both stops picked -> can head to the customer", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c1)[0] == 200 and call("POST", f"/cart/courier/{OID}/advance", {"to": "arrived"}, c1)[0] == 200)
ok("wrong code refused, right code completes with the one fee and no debt", call("POST", f"/cart/courier/{OID}/handover", {"code": "000000" if CODE != "000000" else "111111"}, c1)[0] == 403 and call("POST", f"/cart/courier/{OID}/handover", {"code": CODE}, c1)[1] == {"status": "completed", "debt": 0.0})
ok("commission charged once on the cart order", sql("SELECT COUNT(*) FROM wallet_entries WHERE kind='commission' AND ref_type='cart_order'")[0][0] == 1)

# ---- 7) سلة محل بس: زي ما هي (محطة واحدة، بلا منتجات)
ok("shop-only cart unchanged", addshop(cust2, A, 2)[0] == 200 and checkout(cust2, "shop-only")[1]["stops"] == 1)
ok("shop-only order has no product stops", sql("SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=(SELECT MAX(id) FROM cart_orders)")[0][0] == 0)
cancel(cust2, sql("SELECT MAX(id) FROM cart_orders")[0][0])

# ---- 8) صيدلية بس: محطة واحدة وأجرة المنطقة + request_key المكرر
ok("pharmacy-only cart", ADD(cust2, P1["uid"], o2, 3)[0] == 200 and cartof(cust2)["shops"] == [] and cartof(cust2)["items_total"] == 136.5)
st, po = checkout(cust2, "pharm-only")
ok("pharmacy-only checkout -> one stop, one fee, product total", st == 201 and po["stops"] == 1 and po["product_stops"] == 1 and po["items_total"] == 136.5 and po["reference_fee"] == 25)
ok("duplicate request_key returns the same order (200 duplicate, no second order)", checkout(cust2, "pharm-only")[1].get("duplicate") is True and sql("SELECT COUNT(*) FROM cart_orders WHERE request_key='pharm-only'")[0][0] == 1)
cancel(cust2, po["id"])

# ---- 9) تغيّر سعر العرض بعد الإضافة ← 409 عند الدفع
ok("add then change the offer price on the server", ADD(cust2, P1["uid"], o1)[0] == 200 and sql("UPDATE product_offers SET price=130 WHERE id=?", o1) == [])
cv = cartof(cust2)
ok("cart flags the changed price and shows the new one", cv["pharmacy_products"][0]["price_changed"] is True and cv["pharmacy_products"][0]["lines"][0]["price"] == 130 and cv["items_total"] == 130)
ok("checkout refuses the changed price", checkout(cust2, "price-change")[0] == 409)
ok("re-adding at the new price goes through", ADD(cust2, P1["uid"], o1)[0] == 200 and checkout(cust2, "price-ok")[0] == 201)
cancel(cust2, sql("SELECT MAX(id) FROM cart_orders")[0][0])

# ---- 10) المنطقة (قرار المالك 8 ديسمبر 2026): منطقة الطلب = منطقة العميل دايمًا.
# مكان الصيدلية مسألة توريد مش توصيل: التوجيه اليدوي للروشتة (مسار cart_rx) بيعدي،
# لكن الإضافة المباشرة للسلة من صيدلية برّه منطقة العميل بتترفض، والطلب ما يتسجلش على منطقة الصيدلية.
st, ores = ADD(cust2, P2["uid"], o3)
ok("صيدلية في منطقة تانية -> 403 CART_SHOP_OUT_OF_REGION (%s %s)" % (st, (ores or {}).get("code")),
   st == 403 and (ores or {}).get("code") == "CART_SHOP_OUT_OF_REGION")
ok("ومفيش سطر اتكتب في السلة", sql("SELECT COUNT(*) FROM cart_items WHERE kind='pharmacy_product'")[0][0] == 0)
st, ores = ADD(cust2, P1["uid"], o1)
ok("صيدلية في منطقة العميل: 200 (%s)" % (st,), st == 200)
# منطقة السلة = منطقة العميل (والطلب بيتسجل على منطقة السلة). التحقق من منطقة الطلب نفسه في القسم 17
# على أوردر حقيقي، من غير ما نزوّد طلب هنا (سقف الطلبات في الساعة في cart.py).
ok("الصيدلية ظاهرة في السلة", len(cartof(cust2).get("pharmacy_products") or []) == 1)
ADD(cust2, P1["uid"], o1, 0)

# ---- 11) max_stops محترم مع المحطات المختلطة
call("POST", "/admin/cart", {"max_stops": 2}, at)
ok("two shops fill the limit", addshop(cust2, A)[0] == 200 and addshop(cust2, B)[0] == 200)
ok("third station (pharmacy) refused at the limit", ADD(cust2, P1["uid"], o2)[0] == 409)
ok("raising the limit allows it", call("POST", "/admin/cart", {"max_stops": 3}, at)[0] == 200 and ADD(cust2, P1["uid"], o2)[0] == 200)
ok("a second product from the SAME pharmacy is not a new station", ADD(cust2, P1["uid"], o1)[0] == 200 and checkout(cust2, "mix-3")[1]["stops"] == 3)
cancel(cust2, sql("SELECT MAX(id) FROM cart_orders")[0][0])
call("POST", "/admin/cart", {"max_stops": 3}, at)

# ---- 12) شاشة الصيدلية: القبول/الجاهزية على محطة منتجات في طلب جديد
addshop(cust, A); ADD(cust, P1["uid"], o2); st, pr = checkout(cust, "prov-1")
pstop = sql("SELECT id FROM cart_product_stops WHERE cart_order_id=?", pr["id"])[0][0]
ok("pharmacy sees its product stop", any(s["stop_id"] == pstop for s in call("GET", "/cart/pharmacy/stops", None, P1["t"])[1]))
ok("another pharmacy cannot touch it -> 404", call("POST", f"/cart/pharmacy/stops/{pstop}/accept", {}, P2["t"])[0] == 404)
ok("non-pharmacy account refused -> 403", call("GET", "/cart/pharmacy/stops", None, cust)[0] == 403)
ok("pharmacy accepts then marks ready", call("POST", f"/cart/pharmacy/stops/{pstop}/accept", {}, P1["t"])[0] == 200 and call("POST", f"/cart/pharmacy/stops/{pstop}/ready", {}, P1["t"])[1]["stop_status"] == "ready")
ok("customer was notified of the pharmacy stop stages", any(n.get("kind") == "cart.stop_ready" for n in notifs(cust)))
cancel(cust, pr["id"])

# ---- 13) اعتذار الصيدلية عن المحطة الوحيدة يلغي الطلب (بلا ازدواج)
ADD(cust2, P1["uid"], o2); st, rej = checkout(cust2, "reject-1")
pstop2 = sql("SELECT id FROM cart_product_stops WHERE cart_order_id=?", rej["id"])[0][0]
ok("pharmacy rejects its only stop -> order cancelled and total zeroed", call("POST", f"/cart/pharmacy/stops/{pstop2}/reject", {"reason": "خلص المنتج"}, P1["t"])[0] == 200 and sql("SELECT status,items_total FROM cart_orders WHERE id=?", rej["id"])[0] == ("cancelled", 0))

# ---- 14) إطفاء المنتجات بعد وجود سطور (مراجعة 8 ديسمبر 2026): السطور تفضل ظاهرة
# في السلّة عشان العميل يشيلها بنفسه، والدفع يرفض بـ409 واضح بدل ما يمسحها في صمت.
ADD(cust2, P1["uid"], o2); setting("products_enabled", "0")
ok("products off: the existing product lines are still visible in the cart (so they can be removed)", bool(cartof(cust2).get("pharmacy_products")))
ok("products off: checkout refuses with a clear 409 instead of silently dropping the lines", checkout(cust2, "off-1")[0] == 409)
ok("clear removes the stale product lines", call("POST", "/cart/clear", {}, cust2)[0] == 200 and sql("SELECT COUNT(*) FROM cart_items WHERE kind='pharmacy_product'")[0][0] == 0)
setting("products_enabled", "1")
# ---- 15) الفشل الجزئي وقت الإنشاء: مفيش نص-طلب — الطلب كله معاملة واحدة والفشل بيرجّع كل حاجة
call("POST", "/cart/clear", {}, cust2)
addshop(cust2, A); ADD(cust2, P1["uid"], o2)
sql("UPDATE product_offers SET available=0 WHERE id=?", o2)
before = sql("SELECT COUNT(*) FROM cart_orders")[0][0]
st, _e = checkout(cust2, "atomic-1")
ok("pharmacy leg invalid -> the WHOLE checkout fails 409: no order at all, so no shop order either", st == 409 and sql("SELECT COUNT(*) FROM cart_orders")[0][0] == before and sql("SELECT COUNT(*) FROM cart_orders WHERE request_key='atomic-1'")[0][0] == 0)
ok("the shop leg wrote nothing either (no orphan cart_stops row)", sql("SELECT COUNT(*) FROM cart_stops WHERE cart_order_id NOT IN (SELECT id FROM cart_orders)")[0][0] == 0 and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0)
c = cartof(cust2)
ok("failed checkout keeps BOTH legs in the cart (nothing was consumed) and flags the bad pharmacy line", len(c["shops"]) == 1 and len(c["pharmacy_products"]) == 1 and c["pharmacy_products"][0]["lines"][0]["unavailable"] is True and c["pharmacy_products"][0]["orderable"] is False and c["items_total"] == 20)
sql("UPDATE product_offers SET available=1 WHERE id=?", o2)
st, co = checkout(cust2, "atomic-1")
ok("retry is all-or-nothing: the same cart goes again as ONE order with both legs (no per-leg retry exists)", st == 201 and co["stops"] == 2 and co["product_stops"] == 1 and sql("SELECT COUNT(*) FROM cart_orders WHERE request_key='atomic-1'")[0][0] == 1)
cancel(cust2, co["id"])

# ---- 16) idempotency: نفس request_key بعد انقطاع شبكة → نفس الطلب، مش طلب تاني
call("POST", "/cart/clear", {}, cust2)
addshop(cust2, B); ADD(cust2, P1["uid"], o2)
st, o = checkout(cust2, "drop-1")
first = (o["id"], o["delivery_code"])
st2, dup = checkout(cust2, "drop-1")
ok("same request_key after a network drop -> 200 duplicate with the SAME order id and delivery code", st == 201 and st2 == 200 and dup.get("duplicate") is True and (dup["id"], dup["delivery_code"]) == first)
ok("the duplicate call created no second order and no duplicated stops", sql("SELECT COUNT(*) FROM cart_orders WHERE request_key='drop-1'")[0][0] == 1 and sql("SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=?", first[0])[0][0] == 1 and sql("SELECT COUNT(*) FROM cart_product_stops WHERE cart_order_id=?", first[0])[0][0] == 1)
addshop(cust2, A); st3, dup2 = checkout(cust2, "drop-1")
ok("retry with new items in the cart still returns the FIRST order (the key wins, nothing re-sent)", st3 == 200 and dup2["id"] == first[0] and len(cartof(cust2)["shops"]) == 1)
ok("the guard is the unique index ux_cart_orders_key on (customer_id, request_key)", sql("SELECT COUNT(*) FROM sqlite_master WHERE type='index' AND name='ux_cart_orders_key'")[0][0] == 1)
cancel(cust2, first[0])
call("POST", "/cart/clear", {}, cust2); addshop(cust2, A); ADD(cust2, P1["uid"], o2)
st, h1 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5"}, cust2, {"Idempotency-Key": "hdr-key-0001"})
st2, h2 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5"}, cust2, {"Idempotency-Key": "hdr-key-0001"})
ok("Idempotency-Key header behaves the same: one order, second call duplicate", st == 201 and st2 == 200 and h2.get("duplicate") is True and h2["id"] == h1["id"] and sql("SELECT COUNT(*) FROM cart_orders WHERE request_key='hdr-key-0001'")[0][0] == 1)
cancel(cust2, h1["id"])

# ---- 17) بعد إنشاء الطلب: المحل اعتذر والصيدلية قايمة → الطلب بيكمل، الأجرة ثابتة
call("POST", "/cart/clear", {}, cust2); addshop(cust2, A); ADD(cust2, P1["uid"], o2)
st, p1 = checkout(cust2, "part-1")
sstop = sql("SELECT id FROM cart_stops WHERE cart_order_id=?", p1["id"])[0][0]
ok("منطقة الطلب = منطقة العميل", sql("SELECT region_id FROM cart_orders WHERE id=?", p1["id"])[0][0] == Z2)
ok("shop rejects its stop -> order stays alive on the pharmacy stop", call("POST", f"/cart/shop/{A['sid']}/stops/{sstop}/reject", {"reason": "خلص"}, A["t"])[0] == 200)
row = sql("SELECT status,items_total,fee FROM cart_orders WHERE id=?", p1["id"])[0]
ok("order not cancelled, items_total = pharmacy total only, single fare unchanged, pharmacy stop untouched", row == ("searching", 45.5, 25) and sql("SELECT stop_status FROM cart_product_stops WHERE cart_order_id=?", p1["id"])[0][0] == "new")
ok("customer told that a part of the order was declined", any(n.get("kind") == "cart.stop_rejected" for n in notifs(cust2)))
cancel(cust2, p1["id"])

# ---- 18) العكس: الصيدلية اعتذرت والمحل قايم → نفس السلوك، ولو المحل اعتذر كمان الطلب يتلغي
call("POST", "/cart/clear", {}, cust2); addshop(cust2, A); ADD(cust2, P1["uid"], o2)
st, p2 = checkout(cust2, "part-2")
pstop2 = sql("SELECT id FROM cart_product_stops WHERE cart_order_id=?", p2["id"])[0][0]
ok("pharmacy rejects -> order stays alive on the shop stop, same single fare", call("POST", f"/cart/pharmacy/stops/{pstop2}/reject", {"reason": "خلص المنتج"}, P1["t"])[0] == 200 and sql("SELECT status,items_total,fee FROM cart_orders WHERE id=?", p2["id"])[0] == ("searching", 20, 25) and sql("SELECT stop_status FROM cart_stops WHERE cart_order_id=?", p2["id"])[0][0] == "new")
s2 = sql("SELECT id FROM cart_stops WHERE cart_order_id=?", p2["id"])[0][0]
ok("last stop rejected too -> order cancelled and total zeroed", call("POST", f"/cart/shop/{A['sid']}/stops/{s2}/reject", {"reason": "خلص"}, A["t"])[0] == 200 and sql("SELECT status,items_total FROM cart_orders WHERE id=?", p2["id"])[0] == ("cancelled", 0))

print("ALL CART PHARMACY PRODUCT TESTS PASSED")

# ---- الفلاج بيتطبق وقت الإضافة بس (مراجعة 8 ديسمبر 2026): قفل الفلاج والطلب شغال
# ما يمنعش قبول/تجهيز/اعتذار الصيدلية ولا استلام المندوب، وما يخلّيش checkout يمسح
# أصناف العميل في صمت.
cust3, cuid3 = user("01092000009"); call("POST", "/me/region", {"region_id": Z2}, cust3)
setting("products_enabled", "0")
ok("flag off: adding a new product line is still refused", ADD(cust3, P1["uid"], o1)[0] == 404)
setting("products_enabled", "1")
addshop(cust3, A); ADD(cust3, P1["uid"], o1, 2)
st3, co3 = checkout(cust3, "flag-guard-1")
ok("mixed cart (shop + pharmacy product) created while the flag is on", st3 == 201)
oid3 = co3["id"]
pstop3 = sql("SELECT id FROM cart_product_stops WHERE cart_order_id=?", oid3)[0][0]
setting("products_enabled", "0")  # الفلاج بيتقفل بعد الإضافة
ok("flag off: pharmacy can still accept its existing stop", call("POST", f"/cart/pharmacy/stops/{pstop3}/accept", {}, P1["t"])[0] == 200)
ok("flag off: pharmacy can still mark it ready", call("POST", f"/cart/pharmacy/stops/{pstop3}/ready", {}, P1["t"])[0] == 200)
ok("flag off: the existing stop is still listed for the pharmacy", any(r["stop_id"] == pstop3 for r in call("GET", "/cart/pharmacy/stops", None, P1["t"])[1]))
ok("courier accepts the trip", call("POST", f"/cart/courier/{oid3}/accept", {}, c1)[0] == 200)
ok("courier proposes the fare", call("POST", f"/cart/courier/{oid3}/fare", {"fee": 25}, c1)[0] == 200)
ok("customer approves the fare", call("POST", f"/cart/orders/{oid3}/fare/approve", {"fee": 25}, cust3)[0] == 200)
ok("flag off: courier can still pick the product stop", call("POST", f"/cart/courier/{oid3}/product-stops/{pstop3}/picked", {}, c1)[0] == 200)
setting("products_enabled", "1")

# checkout بفلاج مقفول وسلة فيها أصناف المنتجات: 409 واضح ومفيش مسح
addshop(cust3, A); ADD(cust3, P1["uid"], o1, 1)
setting("products_enabled", "0")
q = "SELECT COUNT(*) FROM cart_items WHERE cart_id=(SELECT id FROM carts WHERE customer_id=?)"
before3 = sql(q, cuid3)[0][0]
st4, e4 = checkout(cust3, "flag-guard-2")
after3 = sql(q, cuid3)[0][0]
ok("flag off with product lines in the cart -> 409 with a clear message", st4 == 409 and "متوقف" in (e4.get("error") or ""))
ok("nothing was deleted from the cart", before3 == after3 and after3 > 0)
setting("products_enabled", "1")
print("FLAG-GUARD DONE")

# ---- الشيل (qty=0) لازم يعدّي والفلاج مقفول: رسالة الـ409 بتقول «شيلها» فلازم يقدر
cust4, cuid4 = user("01092000010"); call("POST", "/me/region", {"region_id": Z2}, cust4)
setting("products_enabled", "1"); ADD(cust4, P1["uid"], o1, 1)
setting("products_enabled", "0")
ok("flag off: removing a product line (qty=0) is still allowed", ADD(cust4, P1["uid"], o1, 0)[0] == 200)
ok("flag off: the line is gone from the cart", not cartof(cust4).get("pharmacy_products"))
addshop(cust4, A)
st5, co5 = checkout(cust4, "flag-guard-3")
ok("flag off: checkout goes through once the stale line is removed", st5 == 201)
setting("products_enabled", "1")
print("REMOVE-GUARD DONE")

# ---- الشيل لازم يعدّي لو العرض بقى غير متاح (مراجعة 8 ديسمبر 2026): الشيل مش محتاج
# قراءة العرض أصلًا. قبل كده read_offer كان بياخد 409 والعميل يتعلّق: الدفع 409
# بيقوله «شيلها» والشيل نفسه 409.
cust5, cuid5 = user("01092000012"); call("POST", "/me/region", {"region_id": Z2}, cust5)
setting("products_enabled", "1")
ok("add a product line while the offer is available", ADD(cust5, P1["uid"], o1, 1)[0] == 200)
sql("UPDATE product_offers SET available=0 WHERE id=?", o1)
ok("offer became unavailable -> checkout refuses (the state that used to trap the customer)", checkout(cust5, "stale-offer-1")[0] == 409)
ok("offer unavailable -> removing the line still works (200)", ADD(cust5, P1["uid"], o1, 0)[0] == 200)
ok("the line is gone from the cart", not cartof(cust5).get("pharmacy_products"))
sql("UPDATE product_offers SET available=1 WHERE id=?", o1)
addshop(cust5, A)
st6, co6 = checkout(cust5, "stale-offer-2")
ok("checkout goes through after removing the stale line", st6 == 201)
print("STALE-OFFER DONE")
