import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# المرحلة 69 (م4 من خطة المحلات): الدليفري للمحلات — المحل يطلب مندوب (مثل الصيدلية) + العميل يطلب من المحل ويوصله المندوب. قاعدة مؤقتة معزولة.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8971; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", "X-Region-Id": "3", **({"Authorization": "Bearer " + t} if t else {})}, method=m)  # زي الكلاينت: منطقة الطلب في الهيدر (بوابة الزائر بقت تشترط منطقة)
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
own, oid_ = user("01090000001"); own2, _ = user("01090000002"); cust, cid = user("01090000003"); cust2, _ = user("01090000004"); stf, sid_ = user("01090000007"); c1, u1 = user("01090000005"); c2, u2 = user("01090000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def mkshop(t, tid, nm, approve=True):
    r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, t)[1]["id"]
    if approve: call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at)
    return r
S1 = mkshop(own, 1, "مطعم الأمل"); S2 = mkshop(own2, 2, "سوبر ماركت النور"); SP = mkshop(cust2, 3, "حلويات معلقة", approve=False)
call("POST", "/owner/shops/%d/open" % S1, {}, own)
I = lambda s: "/owner/shops/%d/items" % s
i1 = call("POST", I(S1), {"name_ar": "كشري", "price": 35.5}, own)[1]["id"]; i2 = call("POST", I(S1), {"name_ar": "فول", "price": 10}, own)[1]["id"]
i3 = call("POST", I(S1), {"name_ar": "طعمية", "price": 8, "is_available": False}, own)[1]["id"]; ix = call("POST", I(S2), {"name_ar": "أرز", "price": 20}, own2)[1]["id"]
def pk(s, **x): return call("POST", "/owner/shops/%d/delivery-request" % s, x, own)
def ordr(**x): return call("POST", "/shops/%d/order" % S1, x, cust)
def cord(t, oid): return [o for o in call("GET", "/courier/orders", None, t)[1] if o["id"] == oid][0]
def notifs(t): return call("GET", "/notifications", None, t)[1]
GOOD = {"items": [{"item_id": i1, "qty": 2}, {"item_id": i2, "qty": 1}], "dropoff_text": "عمارة 5 شقة 3"}

# ---- 1) المفتاح: مطفي افتراضيًا، للمدير فقط، مدخلات صالحة فقط
ok("default off, zero commission", call("GET", "/admin/shop-delivery", None, at)[1] == {"enabled": False, "commission": 0.0, "late_minutes": 45})
ok("customers get 403, anonymous 401", call("GET", "/admin/shop-delivery", None, cust)[0] == 403 and call("POST", "/admin/shop-delivery", {"enabled": True}, cust)[0] == 403 and call("GET", "/admin/shop-delivery")[0] == 401)
sql("UPDATE users SET role='staff' WHERE id=?", sid_)
ok("staff: settings closed by default (owner decision 6 Dec 2026: staff needs an explicit grant), write stays admin-only", call("GET", "/admin/shop-delivery", None, stf)[0] == 403 and call("POST", "/admin/shop-delivery", {"enabled": True}, stf)[0] == 403)
for bad in ({"enabled": "yes"}, {"enabled": True, "commission": -1}, {"enabled": True, "commission": "abc"}, {"enabled": True, "commission": 100001}, {"enabled": True, "commission": "nan"}):
    ok(f"invalid settings {bad} rejected", call("POST", "/admin/shop-delivery", bad, at)[0] == 400)
ok("both directions refused while off", pk(S1)[0] == 403 and ordr(**GOOD)[0] == 403 and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 0)
ok("shop list says enabled=false while off", call("GET", "/owner/shops/%d/delivery-requests" % S1, None, own)[1] == {"enabled": False, "late_minutes": 45, "items": []})
ok("admin enables with commission 2", call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 2}, at)[1] == {"enabled": True, "commission": 2.0, "late_minutes": 45})
sql("UPDATE shops SET delivery_enabled=1")  # كيانات قاعدة الاختبار كلها مفعّلة للزر (الافتراضي في الإنتاج مقفول — قرار المالك: التفعيل لكل كيان من الأدمن)
call("POST", "/admin/shops-settings", {"enabled": False}, at); ok("shops_enabled off also blocks (both switches required)", pk(S1)[0] == 403 and ordr(**GOOD)[0] == 403)
call("POST", "/admin/shops-settings", {"enabled": True}, at)

# ---- 2) المحل يطلب مندوب: الصلاحيات
ok("anonymous 401", call("POST", "/owner/shops/%d/delivery-request" % S1, {})[0] == 401)
ok("another owner gets 404 (existence not leaked)", call("POST", "/owner/shops/%d/delivery-request" % S1, {}, own2)[0] == 404 and call("GET", "/owner/shops/%d/delivery-requests" % S1, None, own2)[0] == 404)
ok("pending-shop owner gets 403", call("POST", "/owner/shops/%d/delivery-request" % SP, {}, cust2)[0] == 403)
ok("a courier or customer cannot", call("POST", "/owner/shops/%d/delivery-request" % S1, {}, c1)[0] == 404 and call("POST", "/owner/shops/%d/delivery-request" % S1, {}, cust)[0] == 404)

# ---- 3) المحل يطلب مندوب: ضغطة واحدة، بلا أجرة، ينتهي عند الاستلام
s, r = pk(S1, request_key="k1"); po = r["id"]
ok("one tap creates a searching order", s == 201 and r["status"] == "searching")
row = sql("SELECT origin_type,fee,commission,pickup_text,dropoff_text,fare_status,customer_id,comm_type FROM delivery_orders WHERE id=?", po)[0]
ok("shop pickup: no fee, commission from shop setting, auto pickup text, approved fare", row[0] == "shop_pickup" and row[1] == 0 and row[2] == 2 and "مطعم الأمل" in row[3] and "شارع النصر" in row[3] and row[4] == "" and row[5] == "approved" and row[6] == oid_ and row[7] == "fixed")
ok("linked to the shop", sql("SELECT shop_id,kind FROM shop_delivery_links WHERE order_id=?", po)[0] == (S1, "shop_pickup"))
ok("double tap with the same key returns the same order", pk(S1, request_key="k1")[1].get("id") == po and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == 1)
s2, r2 = pk(S1, request_key="k2", dropoff_text="  عمارة 9  "); ok("optional customer address stored trimmed", s2 == 201 and sql("SELECT dropoff_text FROM delivery_orders WHERE id=?", r2["id"])[0][0] == "عمارة 9")
ok("list is per shop", [x["id"] for x in call("GET", "/owner/shops/%d/delivery-requests" % S1, None, own)[1]["items"]] == [r2["id"], po] and call("GET", "/owner/shops/%d/delivery-requests" % S2, None, own2)[1]["items"] == [])
ok("courier sees it as shop pickup with no fee negotiation", any(a["id"] == po and a["origin_type"] == "shop_pickup" for a in call("GET", "/courier/available", None, c1)[1]))
ok("courier accepts directly (fare approved)", call("POST", f"/courier/orders/{po}/accept", {}, c1) == (200, {"ok": True, "fee": None, "fare_status": "approved"}))
ok("second courier gets 409", call("POST", f"/courier/orders/{po}/accept", {}, c2)[0] == 409)
co = cord(c1, po); ok("courier sees shop contact after accept", co["origin_type"] == "shop_pickup" and co["customer_phone"] and "مطعم الأمل" in co["pickup_text"])
ok("no fare proposal / cannot skip stages", call("POST", f"/courier/orders/{po}/fare", {"fee": 20}, c1)[0] == 409 and call("POST", f"/courier/orders/{po}/status", {"to": "picked_up"}, c1)[0] == 409 and call("POST", f"/courier/orders/{po}/status", {"to": "completed"}, c1)[0] == 409)  # م79: نفس مسار الصيدلية
ok("heading_pickup ok", call("POST", f"/courier/orders/{po}/status", {"to": "heading_pickup"}, c1)[0] == 200)
m = [x for x in call("GET", "/owner/shops/%d/delivery-requests" % S1, None, own)[1]["items"] if x["id"] == po][0]
ok("shop sees courier name and phone while active", m["courier_name"] and m["courier_phone"])
ok("pickup (picked_up) charges the pickup commission once, order still open", call("POST", f"/courier/orders/{po}/status", {"to": "picked_up"}, c1)[1] == {"status": "picked_up"} and sql("SELECT COUNT(*),SUM(amount) FROM wallet_entries WHERE kind='commission' AND ref_id=?", po)[0] == (1, -2.0))
ok("cannot skip heading_customer", call("POST", f"/courier/orders/{po}/status", {"to": "completed"}, c1)[0] == 409)
ok("heading_customer ok", call("POST", f"/courier/orders/{po}/status", {"to": "heading_customer"}, c1)[1] == {"status": "heading_customer"})
ok("delivery to the customer completes it; commission still charged once", call("POST", f"/courier/orders/{po}/status", {"to": "completed"}, c1)[1] == {"status": "completed"} and sql("SELECT COUNT(*),SUM(amount) FROM wallet_entries WHERE kind='commission' AND ref_id=?", po)[0] == (1, -2.0))
m = [x for x in call("GET", "/owner/shops/%d/delivery-requests" % S1, None, own)[1]["items"] if x["id"] == po][0]
ok("shop sees times, delivered_at and no courier phone after finish", m["status"] == "completed" and m["accepted_at"] and m["picked_at"] and m["delivered_at"] and m["courier_phone"] is None and m["delivered_by"] == "courier" and not m["legacy"])
ok("shop cancels a searching pickup via the normal cancel route", call("POST", f"/delivery/orders/{r2['id']}/cancel", {}, own)[1] == {"status": "cancelled"})
s3, r3 = pk(S1); o3 = r3["id"]; call("POST", f"/courier/orders/{o3}/accept", {}, c2)
ok("courier releases back to searching and another takes it", call("POST", f"/courier/orders/{o3}/release", {}, c2)[1] == {"status": "searching"} and call("POST", f"/courier/orders/{o3}/accept", {}, c1)[0] == 200)
call("POST", f"/delivery/orders/{o3}/cancel", {}, own)
ok("a shop owner cannot take their own pickup order as a courier", call("POST", f"/courier/orders/{o3}/accept", {}, own)[0] == 403)

# ---- 4) العميل يطلب من المحل: القائمة والتحقق
s, mn = call("GET", "/shops/%d/menu" % S1)
ok("menu is public, only available items, no images/phone", s == 200 and [x["name_ar"] for x in mn["items"]] == ["كشري", "فول"] and mn["shop"]["is_open"] is True and "phone" not in mn["shop"] and mn["items"][0]["price"] == 35.5)
ok("menu of a pending/unknown shop is 404", call("GET", "/shops/%d/menu" % SP)[0] == 404 and call("GET", "/shops/99999/menu")[0] == 404)
ok("anonymous cannot order", call("POST", "/shops/%d/order" % S1, GOOD)[0] == 401)
ok("owner cannot order from own shop", call("POST", "/shops/%d/order" % S1, GOOD, own)[0] == 403)
ok("pending shop: 404", call("POST", "/shops/%d/order" % SP, GOOD, cust)[0] == 404)
call("POST", "/owner/shops/%d/close" % S1, {}, own); ok("closed shop: 409", ordr(**GOOD)[0] == 409); call("POST", "/owner/shops/%d/open" % S1, {}, own)
bad = lambda **b: ordr(**{**GOOD, **b})[0]
ok("items must be a non-empty list within limits", bad(items=[]) == 400 and bad(items="x") == 400 and bad(items=None) == 400 and bad(items=[{"item_id": i1, "qty": 1}] * 2) == 400 and bad(items=[{"item_id": i, "qty": 1} for i in range(1000, 1021)]) == 400)
ok("qty validation (0, negative, >50, bool, str, float)", all(bad(items=[{"item_id": i1, "qty": q}]) == 400 for q in (0, -1, 51, True, "2", 1.5)))
ok("item id validation (bool, str, other shop's item, unknown, zero, negative, beyond sqlite range)", all(bad(items=[{"item_id": i, "qty": 1}]) == 400 for i in (True, str(i1), ix, 99999, None, 0, -3, 2 ** 63, 10 ** 30)))
ok("unavailable item: 409", bad(items=[{"item_id": i3, "qty": 1}]) == 409)
tmp = call("POST", I(S1), {"name_ar": "مؤقت", "price": 5}, own)[1]["id"]; call("POST", I(S1) + "/%d/delete" % tmp, {}, own)
ok("deleted item rejected", bad(items=[{"item_id": tmp, "qty": 1}]) == 400)
ok("dropoff required (>=3 chars)", bad(dropoff_text="") == 400 and bad(dropoff_text="ab") == 400)
ok("invalid coordinates rejected", bad(dropoff_lat="x", dropoff_lng=1) == 400 and bad(dropoff_lat=95, dropoff_lng=1) == 400)
ok("nothing was created by the invalid requests", sql("SELECT COUNT(*) FROM shop_delivery_links WHERE kind='shop_order'")[0][0] == 0)

# اختبر إشعار FCM الأصلي لمالك المحل دون الاتصال بخدمة Firebase الحقيقية.
_fcm_has, _fcm_send = server.fcm.has_tokens, server.fcm.send
_fcm_event, _fcm_hits, _fcm_has_calls, _fcm_owner_calls = threading.Event(), [], [], []
def _fake_has_tokens(c, uid):
    _fcm_has_calls.append((uid, c.execute("SELECT COUNT(*) FROM fcm_tokens").fetchone()[0]))
    return uid == oid_
server.fcm.has_tokens = _fake_has_tokens
_owner_push_original = server.shop_delivery._H.get("owner_push")
def _trace_owner_push(uid):
    _fcm_owner_calls.append(uid)
    return _owner_push_original(uid)
server.shop_delivery._H["owner_push"] = _trace_owner_push
def _capture_shop_fcm(c, uids, ttl=300, kind="order", target=None, **kw):  # **kw: fcm.send بقى بياخد oid/oid_kind كمان
    if oid_ in uids:
        _fcm_hits.append((list(uids), ttl, kind, target))
        # Other asynchronous order_update pushes can arrive from setup; only the shop-order
        # notification should release this event, otherwise the test wakes too early.
        if kind == "shop" and target == "/shop.html#o":
            _fcm_event.set()
    return 1
server.fcm.send = _capture_shop_fcm

# ---- 5) العميل يطلب من المحل: الإنشاء
s, r = ordr(**GOOD, note="  من غير  بصل  ", request_key="ok1", dropoff_lat=30.0, dropoff_lng=31.0); oo = r["id"]
_fcm_ok = _fcm_event.wait(3) and any(x[0] == [oid_] and x[2] == "shop" and x[3] == "/shop.html#o" for x in _fcm_hits)
server.fcm.has_tokens, server.fcm.send = _fcm_has, _fcm_send
if not _fcm_ok: print("SHOP FCM TRACE", {"owner_id": oid_, "owner_callback": _fcm_owner_calls, "has_tokens": _fcm_has_calls, "hits": _fcm_hits, "event": _fcm_event.is_set()})
ok("shop owner receives native FCM on the shop dashboard", _fcm_ok)
ok("order created (201, total 81.0, delivery code)", s == 201 and r["status"] == "searching" and r["items_total"] == 81.0 and len(r["delivery_code"]) == 6)
row = sql("SELECT origin_type,fee,commission,pickup_text,dropoff_text,details,fare_status,customer_id,region_id,comm_type,comm_value,dropoff_lat FROM delivery_orders WHERE id=?", oo)[0]
ok("normal-flow order: no default region fee (0 — قرار 6:02، المندوب يقترح), commission 0 (restaurant with no restaurant commission configured — owner decision), fare 'none', pickup=shop, region=shop region", row[0] == "shop_order" and row[1] == 0 and row[2] == 0 and "مطعم الأمل" in row[3] and row[4] == "عمارة 5 شقة 3" and row[6] == "none" and row[7] == cid and row[8] == Z2 and row[9] == "fixed" and row[10] == 0 and row[11] == 30.0)
ok("details give the courier the order number, items and the normalized note — no prices", ("رقم الطلب %d" % oo) in row[5] and "2× كشري" in row[5] and "1× فول" in row[5] and "ملاحظة: من غير بصل" in row[5] and "35" not in row[5])
lk = sql("SELECT shop_id,kind,items_total,note,items_json FROM shop_delivery_links WHERE order_id=?", oo)[0]
ok("link snapshots items (name/price/qty) and note", lk[:4] == (S1, "shop_order", 81.0, "من غير بصل") and json.loads(lk[4]) == [{"id": i1, "name": "كشري", "price": 35.5, "qty": 2}, {"id": i2, "name": "فول", "price": 10, "qty": 1}])
ok("same request_key returns the same order (no duplicate)", ordr(**GOOD, request_key="ok1")[1] == {"id": oo, "status": "searching", "delivery_code": r["delivery_code"], "duplicate": True} and sql("SELECT COUNT(*) FROM shop_delivery_links WHERE kind='shop_order'")[0][0] == 1)
nt = notifs(own); nt = nt.get("items", nt) if isinstance(nt, dict) else nt
ok("shop owner got a 'new order' notification pointing at the shop orders tab", any(n.get("kind") == "shop.order" and n.get("ref_id") == oo and n.get("link") == "shoporders" for n in nt))
ok("price change after the order does not alter the snapshot", call("POST", I(S1) + "/%d/edit" % i1, {"price": 99}, own)[0] == 200 and json.loads(sql("SELECT items_json FROM shop_delivery_links WHERE order_id=?", oo)[0][0])[0]["price"] == 35.5)
ok("customer's open-orders cap applies (5)", all(ordr(**GOOD)[0] == 201 for _ in range(4)) and ordr(**GOOD)[0] == 429)
for x in sql("SELECT order_id FROM shop_delivery_links WHERE kind='shop_order' AND order_id!=?", oo): call("POST", f"/delivery/orders/{x[0]}/cancel", {}, cust)

# ---- 6) المحل يرى الطلبات
lst = call("GET", "/owner/shops/%d/orders" % S1, None, own)[1]
it = [x for x in lst["items"] if x["id"] == oo][0]
ok("shop sees the order with items, total, note and no customer data", it["items_total"] == 81.0 and it["note"] == "من غير بصل" and [(x["name"], x["qty"]) for x in it["items"]] == [("كشري", 2), ("فول", 1)] and set(it) == {"id", "status", "created_at", "items", "items_total", "note", "courier_name", "courier_phone", "can_reject", "shop_status", "shop_accepted_at", "shop_ready_at", "can_progress"} and it["courier_name"] is None and it["can_reject"] and it["shop_status"] == "new")
ok("another shop owner cannot list or reject them", call("GET", "/owner/shops/%d/orders" % S1, None, own2)[0] == 404 and call("POST", "/owner/shops/%d/orders/%d/reject" % (S2, oo), {}, own2)[0] == 404 and call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, oo), {}, own2)[0] == 404)
ok("a pickup order cannot be rejected through the orders route", call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, po), {}, own)[0] == 404)

# اختبر تنبيه العميل الخارجي عند قبول المحل وتجهيز الطلب.
_stage_has, _stage_send = server.fcm.has_tokens, server.fcm.send
_stage_event, _stage_hits = threading.Event(), []
server.fcm.has_tokens = lambda c, uid: uid == cid
def _capture_shop_stage(c, uids, ttl=300, kind="order", target=None, **kw):  # **kw: fcm.send بقى بياخد oid/oid_kind كمان
    if cid in uids:
        _stage_hits.append((kind, target)); _stage_event.set()
    return 1
server.fcm.send = _capture_shop_stage
_stage_accept = call("POST", f"/owner/shops/{S1}/orders/{oo}/accept", {}, own)
_stage_accept_push = _stage_event.wait(3) and ("shop_update", "/") in _stage_hits
_stage_event.clear(); _stage_hits.clear()
_stage_ready = call("POST", f"/owner/shops/{S1}/orders/{oo}/ready", {}, own)
_stage_ready_push = _stage_event.wait(3) and ("shop_update", "/") in _stage_hits
server.fcm.has_tokens, server.fcm.send = _stage_has, _stage_send
ok("shop accepts order and customer receives native push", _stage_accept[0] == 200 and _stage_accept_push)
ok("shop marks order ready and customer receives native push", _stage_ready[0] == 200 and _stage_ready_push)

# ---- 7) دورة الطلب العادية كاملة: قبول → أجرة → موافقة → توصيل → تأكيد
ok("courier sees it as shop order", any(a["id"] == oo and a["origin_type"] == "shop_order" for a in call("GET", "/courier/available", None, c1)[1]))
_order_has, _order_send = server.fcm.has_tokens, server.fcm.send
_order_event, _order_hits = threading.Event(), []
server.fcm.has_tokens = lambda c, uid: uid == cid
def _capture_order_update(c, uids, ttl=300, kind="order", target=None, **kw):  # **kw: fcm.send بقى بياخد oid/oid_kind كمان
    if cid in uids:
        _order_hits.append((kind, target)); _order_event.set()
    return 1
server.fcm.send = _capture_order_update
_accept_result = call("POST", f"/courier/orders/{oo}/accept", {}, c1)
_order_push = _order_event.wait(3) and ("order_update", "/") in _order_hits
server.fcm.has_tokens, server.fcm.send = _order_has, _order_send
ok("accept goes to fare draft (not direct; no default fee — قرار 6:02)", _accept_result == (200, {"ok": True, "fee": None, "fare_status": "draft"}))
ok("customer receives native push when courier accepts delivery", _order_push)
ok("cannot start before the customer approves the fare", call("POST", f"/courier/orders/{oo}/status", {"to": "heading_pickup"}, c1)[0] == 409)
ok("courier proposes 35, customer approves", call("POST", f"/courier/orders/{oo}/fare", {"fee": 35}, c1)[0] == 200 and call("POST", f"/delivery/orders/{oo}/fare/approve", {"fee": 35}, cust)[0] == 200)
it = [x for x in call("GET", "/owner/shops/%d/orders" % S1, None, own)[1]["items"] if x["id"] == oo][0]
ok("shop sees courier after fare approval", it["courier_name"] and it["courier_phone"])
ok("normal stages: heading_pickup → picked_up → heading_customer → arrived → awaiting_confirmation", all(call("POST", f"/courier/orders/{oo}/status", {"to": t}, c1)[0] == 200 for t in ("heading_pickup", "picked_up", "heading_customer", "arrived", "awaiting_confirmation")))
ok("shop can no longer reject after pickup", call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, oo), {}, own)[0] == 409)
code = sql("SELECT delivery_code FROM delivery_orders WHERE id=?", oo)[0][0]
ok("wrong code refused; customer confirms; zero restaurant commission means no wallet entry at all", call("POST", f"/courier/orders/{oo}/handover", {"code": "000000" if code != "000000" else "111111"}, c1)[0] == 403 and call("POST", f"/delivery/orders/{oo}/confirm", {}, cust)[0] == 200 and sql("SELECT COUNT(*),SUM(amount) FROM wallet_entries WHERE kind='commission' AND ref_id=?", oo)[0] == (0, None))

# ---- 8) رفض المحل قبل الاستلام
s, r = ordr(**GOOD); o8 = r["id"]
ok("shop rejects a searching order", call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, o8), {}, own)[1] == {"status": "cancelled"} and sql("SELECT status FROM delivery_orders WHERE id=?", o8)[0][0] == "cancelled")
ok("reject writes an order event by the shop owner", sql("SELECT actor_id,from_status,to_status FROM order_events WHERE order_id=? AND to_status='cancelled'", o8)[0] == (oid_, "searching", "cancelled"))
ok("rejecting twice is 409", call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, o8), {}, own)[0] == 409)
s, r = ordr(**GOOD); o9 = r["id"]; call("POST", f"/courier/orders/{o9}/accept", {}, c2)
ok("shop rejects after a courier accepted (before pickup) and the courier loses it", call("POST", "/owner/shops/%d/orders/%d/reject" % (S1, o9), {}, own)[1] == {"status": "cancelled"} and call("POST", f"/courier/orders/{o9}/status", {"to": "heading_pickup"}, c2)[0] in (404, 409))  # الطلب اتلغى واتحرر من المندوب (404) أو مرفوض كحالة (409) — الاتنين يعني خسره
ok("customer sees the cancelled order", [x for x in call("GET", "/delivery/orders", None, cust)[1] if x["id"] == o9][0]["status"] == "cancelled")

# ---- 9) منطقة المحل بلا أجرة: لا طلب
call("POST", "/admin/shops-settings", {"enabled": True}, at)
saved = sql("SELECT region_id,fee FROM region_fees"); sql("DELETE FROM region_fees")
s9, r9 = ordr(**GOOD); ok("no region fee for the shop's region: order created anyway (no default fare — قرار 6:02) and can be cancelled", s9 == 201 and call("POST", f"/delivery/orders/{r9['id']}/cancel", {}, cust)[0] == 200)
for rid_, fee_ in saved: call("POST", "/admin/region-fees", {"region_id": rid_, "fee": fee_}, at)

# ---- 9b) أحجام وإضافات الصنف: تُسعّر وتُحفظ كنسخة ثابتة داخل الطلب
groups = [
    {"name_ar": "الحجم", "kind": "variant", "required": True,
     "values": [{"name_ar": "صغير", "price_delta": 0}, {"name_ar": "كبير", "price_delta": 10}]},
    {"name_ar": "إضافات", "kind": "addon", "required": False,
     "values": [{"name_ar": "جبنة", "price_delta": 5}, {"name_ar": "صوص", "price_delta": 2}]},
]
opt_path = "/owner/shops/%d/items/%d/options" % (S1, i1)
ok("owner saves item variants and add-ons", call("POST", opt_path, {"groups": groups}, own)[0] == 200)
saved_options = call("GET", opt_path, None, own)[1]["groups"]
ok("owner can read back the exact option groups", len(saved_options) == 2 and saved_options[0]["required"] and saved_options[1]["kind"] == "addon")
ok("customer cannot manage item options", call("POST", opt_path, {"groups": []}, cust)[0] == 404)
ok("invalid option groups are rejected without replacing saved options",
   call("POST", opt_path, {"groups": [{"name_ar": "الحجم", "kind": "variant", "values": []}]}, own)[0] == 400 and len(call("GET", opt_path, None, own)[1]["groups"]) == 2)
public_menu = call("GET", "/shops/%d/menu" % S1)[1]
public_item = [x for x in public_menu["items"] if x["id"] == i1][0]
large_id = public_item["options"][0]["values"][1]["id"]
cheese_id = public_item["options"][1]["values"][0]["id"]
small_id = public_item["options"][0]["values"][0]["id"]
ok("public menu exposes the options needed by the customer cart",
   len(public_item["options"]) == 2 and large_id and cheese_id)
sstr, rstr = call("POST", "/shops/%d/order" % S1,
                   {"items": [{"item_id": i1, "qty": 1, "option_ids": [str(large_id), str(cheese_id)]}],
                    "dropoff_text": "عمارة 5 شقة 2"}, cust2)
ok("numeric-string option IDs are normalized safely", sstr == 201 and rstr["items_total"] == 114.0)
ok("menu popularity count comes from non-cancelled order snapshots", public_item["orders_count"] >= 1)
before_options_orders = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
invalid_missing = call("POST", "/shops/%d/order" % S1,
                       {"items": [{"item_id": i1, "qty": 1, "option_ids": [cheese_id]}],
                        "dropoff_text": "عمارة 5 شقة 2"}, cust2)
invalid_two = call("POST", "/shops/%d/order" % S1,
                   {"items": [{"item_id": i1, "qty": 1, "option_ids": [small_id, large_id]}],
                    "dropoff_text": "عمارة 5 شقة 2"}, cust2)
invalid_foreign = call("POST", "/shops/%d/order" % S1,
                       {"items": [{"item_id": i2, "qty": 1, "option_ids": [large_id]}],
                        "dropoff_text": "عمارة 5 شقة 2"}, cust2)
ok("required variant, one-value-per-variant and item ownership are validated",
   invalid_missing[0] == 400 and invalid_two[0] == 400 and invalid_foreign[0] == 400 and sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == before_options_orders)
sopt, ropt = call("POST", "/shops/%d/order" % S1,
                  {"items": [{"item_id": i1, "qty": 1, "option_ids": [large_id, cheese_id]}],
                   "dropoff_text": "عمارة 5 شقة 2"}, cust2)
saved_line = json.loads(sql("SELECT items_json FROM shop_delivery_links WHERE order_id=?", ropt.get("id"))[0][0])[0] if sopt == 201 else {}
ok("order total includes variant and add-on price deltas",
   sopt == 201 and ropt["items_total"] == 114.0 and saved_line["base_price"] == 99.0 and saved_line["price"] == 114.0)
ok("order snapshot stores the selected option names and prices",
   [x["name"] for x in saved_line["options"]] == ["كبير", "جبنة"] and [x["price_delta"] for x in saved_line["options"]] == [10.0, 5.0])

# ---- 10) تنظيف: الإشعارات لا تتأثر بحذف/إعادة تثبيت
import shop_delivery, shops
cn = server.boot_db(); shops.install(cn); shop_delivery.install(cn)
ok("install is idempotent and keeps exactly one order trigger", cn.execute("SELECT COUNT(*) FROM sqlite_master WHERE type='trigger' AND name='ntf_shop_dl_new'").fetchone()[0] == 1); cn.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
