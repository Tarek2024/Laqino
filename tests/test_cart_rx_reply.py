import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# السلة متعددة المحلات (cart.py): فلاج مطفي، مندوب واحد لعدة محطات، أجرة واحدة، عمولة بنفس الإعداد، كود تسليم، عزل عن delivery_orders.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8994; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
mk = lambda ph: user(ph)
cust, cid = user("01090000003"); cust2, cid2 = user("01090000004"); c1, u1 = user("01090000005"); c2, u2 = user("01090000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def mkshop(ph, tid, nm):
    t, uid = user(ph); r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]; return {"t": t, "uid": uid, "sid": r, "item": it}
A = mkshop("01090000001", 1, "مطعم الأمل"); B = mkshop("01090000002", 2, "سوبر النور"); C = mkshop("01090000008", 3, "حلويات الهنا"); D = mkshop("01090000009", 3, "محل رابع")
def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def add(t, s, qty=1): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, t)
GOODAD = {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-1"}
def notifs(t):
    r = call("GET", "/notifications", None, t)[1]; return r["items"] if isinstance(r, dict) and "items" in r else (r.get("notifications") if isinstance(r, dict) else r)


ADD = lambda t, rid, pid: call("POST", "/cart/rx-reply", {"prescription_id": rid, "provider_id": pid}, t)
def mkpharm(ph, nm, region=Z2):
    t, uid = user(ph); sqlv("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.0,31.0)", uid, nm, "pharmacy", region, "شارع " + nm, int(time.time())); return {"t": t, "uid": uid, "name": nm}
def mkrx(cust_id, parent=None):
    sqlv("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'x','forwarded',?,'rx')", cust_id, Z2, int(time.time())); i = sqlv("SELECT MAX(id) FROM prescriptions")[0][0]
    if parent: sqlv("INSERT INTO rx_search_links(parent_prescription_id,child_prescription_id,search_kind,created_at) VALUES(?,?, 'typed_items',?)", parent, i, int(time.time()))
    return i
def reply(rid, ph, items, status="available", review="approved"):
    price = sum((p or 0) * q for _, q, p, a in items if a)
    sqlv("INSERT OR REPLACE INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,NULL,?)", rid, ph["uid"], status, price, int(time.time()))
    sqlv("UPDATE prescription_responses SET review=? WHERE prescription_id=? AND provider_id=?", review, rid, ph["uid"])
    for n, (nm, q, p, a) in enumerate(items, 1): sqlv("INSERT OR REPLACE INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,?,?,?,?,?)", rid, ph["uid"], n, nm, q, p, 1 if a else 0)
    return price
P1 = mkpharm("01091000001", "صيدلية الشفاء"); P2 = mkpharm("01091000002", "صيدلية النور"); P3 = mkpharm("01091000003", "صيدلية بعيدة", region=3)
cu, cuid = user("01091000010"); cu2, cuid2 = user("01091000011")
R1 = mkrx(cuid); R2 = mkrx(cuid, parent=R1); R3 = mkrx(cuid2)
reply(R1, P1, [("بنادول", 2, 15, True), ("فيتامين", 1, 40, True)]); reply(R2, P2, [("مضاد حيوي", 1, 90, True), ("كريم", 1, 30, False)], status="needs_confirmation")
reply(R3, P1, [("دواء", 1, 10, True)])
GOOD = {"dropoff_text": "عمارة 7 شقة 2", "request_key": "rx-1"}
call("POST", "/admin/cart", {"enabled": True, "max_stops": 10}, at)

# ---- 1) الفلاج مطفي افتراضيًا (ومفعّل cart_enabled)
# مراجعة 8 ديسمبر 2026: الفلاج بيتطبق وقت الإضافة بس — الإضافة 404، وقايمة محطات
# الصيدلية الموجودة تفضل شغالة (وإلا محطة على طلب مفتوح تبقى مستحيلة).
ok("rx flag off by default: adding a new reply is 404, existing stops stay readable", ADD(cu, R1, P1["uid"])[0] == 404 and call("GET", "/cart/provider/stops", None, P1["t"])[0] == 200 and call("GET", "/admin/cart/rx", None, at)[1] == {"enabled": False, "cart_enabled": True})
ok("only admin changes the rx flag; bad value refused", call("POST", "/admin/cart/rx", {"enabled": True}, cu)[0] == 403 and call("POST", "/admin/cart/rx", {"enabled": "yes"}, at)[0] == 400)
ok("admin enables the rx flag", call("POST", "/admin/cart/rx", {"enabled": True}, at)[1]["enabled"] is True)

# ---- 2) إضافة رد: السعر والبنود من السيرفر فقط
r = call("POST", "/cart/rx-reply", {"prescription_id": R1, "provider_id": P1["uid"], "price": 1, "lines": [{"name": "x", "price": 1}]}, cu)
ok("customer sends ids only: price and lines come from the quote (2x15+40=70)", r[0] == 200 and r[1]["subtotal"] == 70 and [l["name"] for l in r[1]["lines"]] == ["بنادول", "فيتامين"])
ok("partial reply adds only the available lines (90)", ADD(cu, R2, P2["uid"])[1]["subtotal"] == 90)
ok("someone else's prescription is 404", ADD(cu2, R1, P1["uid"])[0] == 404)
ok("unapproved reply is refused", (reply(R3, P2, [("x", 1, 5, True)], review="pending"), ADD(cu2, R3, P2["uid"])[0])[1] == 409)
ok("unknown pharmacy / bad ids refused", ADD(cu, R1, 99999)[0] == 404 and call("POST", "/cart/rx-reply", {"prescription_id": "a", "provider_id": 1}, cu)[0] == 400)
ok("reply with an unpriced available line is refused", (reply(R3, P2, [("x", 1, None, True)]), ADD(cu2, R3, P2["uid"])[0])[1] == 409)
ok("pharmacy in another region cannot join this cart", (reply(R1, P3, [("y", 1, 5, True)]), ADD(cu, R1, P3["uid"])[0])[1] == 409)
ok("second full reply for the same prescription is refused", (reply(R1, P2, [("z", 1, 5, True)]), ADD(cu, R1, P2["uid"])[0])[1] == 409)
sqlv("DELETE FROM prescription_responses WHERE prescription_id=? AND provider_id IN (?,?)", R1, P2["uid"], P3["uid"])

# ---- 3) سلة واحدة: مطعم + محل + روشتتين، أجرة مرجعية واحدة
ok("restaurant and market items go in the same cart", add(cu, A)[0] == 200 and add(cu, B)[0] == 200)
v = call("GET", "/cart", None, cu)[1]
ok("cart view: 2 shops, 2 pharmacy groups with parent link, one total, ONE reference fee", len(v["shops"]) == 2 and len(v["rx_replies"]) == 2 and v["rx_replies"][1]["parent_prescription_id"] == R1 and v["items_total"] == 40 + 70 + 90 and v["reference_fee"] == 25)
ok("stop limit counts pharmacies too", call("POST", "/admin/cart", {"max_stops": 3}, at)[0] == 200 and add(cu, C)[0] == 409 and call("POST", "/cart/checkout", GOOD, cu)[0] == 409)
call("POST", "/admin/cart", {"max_stops": 10}, at)
sqlv("UPDATE rx_quote_items SET unit_price=20 WHERE prescription_id=? AND provider_id=? AND line_no=1", R1, P1["uid"])
ok("cart shows the pharmacy changed its price", [g["price_changed"] for g in call("GET", "/cart", None, cu)[1]["rx_replies"]] == [True, False])
ok("checkout refuses a changed quote (no client re-pricing, no order created)", call("POST", "/cart/checkout", GOOD, cu)[0] == 409 and sqlv("SELECT COUNT(*) FROM cart_orders")[0][0] == 0)
ok("customer re-confirms the new price (2x20+40=80)", ADD(cu, R1, P1["uid"])[1]["subtotal"] == 80)

# ---- 4) checkout: طلب واحد، أجرة واحدة، كود واحد، كل الأماكن تتنبه
st, co = call("POST", "/cart/checkout", GOOD, cu)
ok("one order, 4 stops, one code, total 40+80+90", st == 201 and co["stops"] == 4 and co["items_total"] == 210 and len(co["delivery_code"]) == 6 and co["reference_fee"] == 25)
OID = co["id"]
ok("exactly one cart order, one fee row, no delivery_orders written", sqlv("SELECT COUNT(*),COUNT(DISTINCT delivery_code) FROM cart_orders")[0] == (1, 1) and sqlv("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0)
ok("pharmacy stops saved with prescription, parent and server prices", sqlv("SELECT prescription_id,parent_prescription_id,items_total FROM cart_rx_stops WHERE cart_order_id=? ORDER BY seq", OID) == [(R1, None, 80.0), (R2, R1, 90.0)])
ok("both pharmacies and both shop owners were notified", all(any(n.get("kind") == "cart.stop_new" for n in notifs(x["t"])) for x in (P1, P2, A, B)))
ok("cart emptied; duplicate request_key returns the same order", call("GET", "/cart", None, cu)[1]["rx_replies"] == [] and call("POST", "/cart/checkout", GOOD, cu)[1]["id"] == OID)
ok("same reply cannot be ordered twice", ADD(cu, R1, P1["uid"])[0] == 409)
ok("rx tables untouched by the cart (responses and links unchanged)", sqlv("SELECT COUNT(*) FROM medical_delivery_links")[0][0] == 0 and sqlv("SELECT COUNT(*) FROM prescription_responses WHERE prescription_id IN (?,?)", R1, R2)[0][0] == 2)

# ---- 5) المندوب يشوف الصيدليات ضمن المحطات ويستلم منها
av = call("GET", "/cart/courier/available", None, c1)[1]
ok("courier sees pharmacies as pickup places, typed", [(s["stop_type"], s["shop_name"]) for s in av[0]["stops"]] == [("shop", "مطعم الأمل"), ("shop", "سوبر النور"), ("pharmacy", "صيدلية الشفاء"), ("pharmacy", "صيدلية النور")])
call("POST", f"/cart/courier/{OID}/accept", {}, c1); call("POST", f"/cart/courier/{OID}/fare", {"fee": 35}, c1); call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 35}, cu)
ok("one fare for the whole trip, wallet commission is the existing setting", sqlv("SELECT fee,commission FROM cart_orders")[0] == (35.0, 4.0))
RS = {r[0]: r[1] for r in sqlv("SELECT provider_id,id FROM cart_rx_stops WHERE cart_order_id=?", OID)}
ok("a pharmacy only sees and answers its own stop", len(call("GET", "/cart/provider/stops", None, P1["t"])[1]) == 1 and call("POST", f"/cart/provider/stops/{RS[P2['uid']]}/accept", {}, P1["t"])[0] == 404 and call("GET", "/cart/provider/stops", None, cu)[0] == 403)
ok("pharmacy accepts then marks ready", call("POST", f"/cart/provider/stops/{RS[P1['uid']]}/accept", {}, P1["t"])[1]["stop_status"] == "accepted" and call("POST", f"/cart/provider/stops/{RS[P1['uid']]}/ready", {}, P1["t"])[1]["stop_status"] == "ready")
ok("pickup at pharmacy: wrong order id / wrong courier refused", call("POST", f"/cart/courier/{OID}/rx-stops/{RS[P1['uid']]}/picked", {}, c2)[0] == 404 and call("POST", f"/cart/courier/{OID}/rx-stops/99999/picked", {}, c1)[0] == 409)
ok("courier picks up at pharmacy 1", call("POST", f"/cart/courier/{OID}/rx-stops/{RS[P1['uid']]}/picked", {}, c1)[1]["stop_status"] == "picked")
ok("cannot cancel after a pharmacy pickup", call("POST", f"/cart/orders/{OID}/cancel", {}, cu)[0] == 409)
ok("pharmacy 2 rejects: fare unchanged, order continues, total drops to 120", call("POST", f"/cart/provider/stops/{RS[P2['uid']]}/reject", {"reason": "نفد"}, P2["t"])[0] == 200 and sqlv("SELECT fee,status,items_total FROM cart_orders")[0] == (35.0, "collecting", 120.0))
ok("cannot head to customer while a shop stop is still open", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c1)[0] == 409)
for s in sqlv("SELECT id FROM cart_stops WHERE cart_order_id=?", OID): call("POST", f"/cart/courier/{OID}/stops/{s[0]}/picked", {}, c1)
ok("heading to customer, arrive, handover with the ONE code completes", call("POST", f"/cart/courier/{OID}/advance", {"to": "heading_customer"}, c1)[0] == 200 and call("POST", f"/cart/courier/{OID}/advance", {"to": "arrived"}, c1)[0] == 200 and call("POST", f"/cart/courier/{OID}/handover", {"code": co["delivery_code"]}, c1)[1]["status"] == "completed")

# ---- 6) رد فقط (بلا محلات)، مهلة الصيدلية، وكل المحطات ترفض
reply(R3, P1, [("دواء", 1, 10, True)])
ok("pharmacy-only cart checks out (no shops needed)", ADD(cu2, R3, P1["uid"])[0] == 200 and (lambda r: r[0] == 201 and r[1]["stops"] == 1 and r[1]["items_total"] == 10)(call("POST", "/cart/checkout", {"dropoff_text": "شارع الجامعة", "request_key": "rx-2"}, cu2)))
O2 = sqlv("SELECT MAX(id) FROM cart_orders")[0][0]; sqlv("UPDATE cart_rx_stops SET created_at=created_at-7200 WHERE cart_order_id=?", O2)
call("GET", "/cart", None, cu2)
ok("silent pharmacy times out; last live stop gone cancels the order", sqlv("SELECT stop_status FROM cart_rx_stops WHERE cart_order_id=?", O2)[0][0] == "rejected" and sqlv("SELECT status FROM cart_orders WHERE id=?", O2)[0][0] == "cancelled")
ok("remove a reply from the cart", ADD(cu2, R3, P1["uid"])[0] == 200 and call("POST", "/cart/rx-reply/remove", {"prescription_id": R3, "provider_id": P1["uid"]}, cu2)[0] == 200 and call("GET", "/cart", None, cu2)[1]["rx_replies"] == [])

# ---- 7) كريم: رد قديم ميدخلش السلة، ووقفات الطلب الملغي مختفية من قايمة الصيدلية
sqlv("UPDATE prescription_responses SET updated_at=? WHERE prescription_id=? AND provider_id=?", int(time.time()) - 25*3600, R3, P1["uid"]); sqlv("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", R3, P1["uid"])  # تعديل updated_at بيطلّع الرد من الاعتماد (trigger) — بنرجّع approved عشان نعزل فحص القِدم
r = ADD(cu2, R3, P1["uid"])
ok("stale reply refused: refresh it from the pharmacy first", r[0] == 409 and "قديم" in str(r[1]))
sqlv("UPDATE prescription_responses SET updated_at=? WHERE prescription_id=? AND provider_id=?", int(time.time()), R3, P1["uid"]); sqlv("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", R3, P1["uid"])
ok("refreshed reply adds again", ADD(cu2, R3, P1["uid"])[0] == 200)
st, co3 = call("POST", "/cart/checkout", {"dropoff_text": "ميدان التحرير", "request_key": "rx-4"}, cu2)
ok("pharmacy sees the new stop", st == 201 and any(s["order_id"] == co3["id"] for s in call("GET", "/cart/provider/stops", None, P1["t"])[1]))
ok("cancel works before pickup", call("POST", f"/cart/orders/{co3['id']}/cancel", {}, cu2)[0] == 200)
ok("cancelled order's stops disappear from the pharmacy list", all(s["order_id"] != co3["id"] for s in call("GET", "/cart/provider/stops", None, P1["t"])[1]))

# ---- 7) فلاج مطفي تاني: مخفي بلا مسح بيانات، والسلة القديمة سليمة
# مراجعة 8 ديسمبر 2026: بدل ما الرد يختفي والدفع يكمّل من غيره في صمت — الرد
# الموجود بيفضل ظاهر في السلّة عشان العميل يشيله، والدفع يرفض بـ409 واضح.
ADD(cu2, R3, P1["uid"]); ok("flag off: the existing rx reply stays visible in the cart and checkout refuses with 409", call("POST", "/admin/cart/rx", {"enabled": False}, at)[0] == 200 and bool(call("GET", "/cart", None, cu2)[1].get("rx_replies")) and add(cu2, A)[0] == 200 and call("POST", "/cart/checkout", {"dropoff_text": "شارع النصر", "request_key": "rx-3"}, cu2)[0] == 409 and sqlv("SELECT COUNT(*) FROM cart_rx_items")[0][0] == 1)
print("ALL CART RX TESTS PASSED")
