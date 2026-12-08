import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# لوحة الإدارة وطلبات السلة: عرض (GET /api/admin/cart-orders) + أكشنات (إلغاء بسبب، تعيين مندوب، إغلاق «تم التسليم يدوي»، «توصيل من المحل»)
# + إشعار خارجي بعد «محل قبل طلبك». كل الأكشنات أدمن فقط، مسجّلة في audit_log، وممنوعة لو الحالة ما بتسمحش.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, cart as cartmod
from testutil import apply_docs, seed_zones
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
def user(ph, name=None):
    call("POST", "/register", {"phone": ph, "name": name or ("u" + ph[-3:]), "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
cust, cid = user("01090000031", "عميل السلة")
ct, ctid = user("01090000032", "مندوب السلة")
apply_docs(call, ct); call("POST", f"/admin/couriers/{ctid}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF0001"}, ct)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, ct)
st, staff = user("01090000033", "موظف")
sql("UPDATE users SET role='staff' WHERE phone='01090000033'")
staff_t = call("POST", "/login", {"phone": "01090000033", "password": "password1"})[1]["token"]
sht, shuid = user("01090000034", "صاحب المحل")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الاختبار", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, sht)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, sht)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف", "price": 20}, sht)[1]["id"]

# ---- 0) إشعار خارجي بعد «محل قبل طلبك» (كان داخلي فقط)
HITS = []
cartmod._H["has_push"] = lambda c, uid: True
cartmod._H["push_to_users"] = lambda c, uids, ttl, **kw: HITS.append((tuple(uids), kw.get("kind"), kw.get("oid"))) or len(uids)

def new_order(key):
    okk = call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    s, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": key}, cust)
    assert okk and s == 201, (s, r); return r["id"]

O1 = new_order("adm-1")
stop1 = sql("SELECT id FROM cart_stops WHERE cart_order_id=?", O1)[0][0]
HITS[:] = []
ok("shop accepts its stop", call("POST", f"/cart/shop/{sid}/stops/{stop1}/accept", {}, sht)[0] == 200)
time.sleep(.7)
ok("customer got an external push for «محل قبل طلبك» (cart_update with the order id)",
   any(cid in h[0] and h[1] == "cart_update" and h[2] == O1 for h in HITS))

# ---- 1) قراءة القائمة: أدمن/موظف فقط
ok("anonymous cannot read admin cart orders", call("GET", "/admin/cart-orders")[0] == 401)
ok("customer cannot read admin cart orders", call("GET", "/admin/cart-orders", None, cust)[0] == 403)
s, lst = call("GET", "/admin/cart-orders", None, at)
ok("admin sees the cart order with full detail", s == 200 and len(lst) == 1 and lst[0]["id"] == O1 and lst[0]["customer"]["id"] == cid and lst[0]["customer"]["phone"] == "01090000031" and lst[0]["items_total"] == 20 and lst[0]["commission"] == 4 and lst[0]["stops"][0]["name"] == "مطعم الاختبار" and lst[0]["region_name"] == "المجد 55" and lst[0]["dropoff_text"] == "عمارة 5 شقة 3")
ok("waiting minutes and allowed actions come from the server", isinstance(lst[0]["waiting_minutes"], int) and lst[0]["can"] == {"cancel": True, "assign": True, "complete": False, "shop_delivery": True})
ok("staff can read (like the delivery orders tab)", call("GET", "/admin/cart-orders", None, staff_t)[0] == 200)
ok("status filter works", call("GET", "/admin/cart-orders?status=completed", None, at)[1] == [] and call("GET", "/admin/cart-orders?status=searching", None, at)[1][0]["id"] == O1)

# ---- 2) الأكشنات: أدمن فقط + الحالة + السبب + التدقيق
ok("staff cannot run admin cart actions", all(call("POST", f"/admin/cart/orders/{O1}/{a}", {"reason": "سبب"}, staff_t)[0] == 403 for a in ("cancel", "assign", "complete", "shop-delivery")))
ok("customer cannot run admin cart actions", call("POST", f"/admin/cart/orders/{O1}/cancel", {"reason": "سبب"}, cust)[0] == 403)
ok("cancel needs a reason", call("POST", f"/admin/cart/orders/{O1}/cancel", {"reason": ""}, at)[0] == 400)
ok("assign needs an approved courier", call("POST", f"/admin/cart/orders/{O1}/assign", {"courier_id": 99999}, at)[0] == 404 and call("POST", f"/admin/cart/orders/{O1}/assign", {}, at)[0] == 404)
ok("complete refused on a searching order (no courier)", call("POST", f"/admin/cart/orders/{O1}/complete", {"reason": "اتسلم بالفعل"}, at)[0] == 409)

# ---- 3) تعيين مندوب يدوي بأجرة: تروح للعميل كأجرة مقترحة
s, r = call("POST", f"/admin/cart/orders/{O1}/assign", {"courier_id": ctid, "fee": 40}, at)
ok("admin assigns a courier with a proposed fare", s == 200 and r["status"] == "assigned" and r["courier_id"] == ctid and r["fare_status"] == "proposed" and r["fee"] == 40)
time.sleep(.7)
ok("commission stored with the same rule (fixed 4)", sql("SELECT commission FROM cart_orders WHERE id=?", O1)[0][0] == 4)
ok("courier notified in-app and by push", any(h[1] == "cart_update" and ctid in h[0] for h in HITS))
ok("assign refused once the order is no longer searching", call("POST", f"/admin/cart/orders/{O1}/assign", {"courier_id": ctid}, at)[0] == 409)
ok("audit log records the manual assignment", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.admin_assign' AND target=?", str(O1))[0][0] == 1)
ok("complete refused while the customer has not approved the fare", call("POST", f"/admin/cart/orders/{O1}/complete", {"reason": "اتسلم بالفعل"}, at)[0] == 409)

# ---- 4) دورة عادية بعد التعيين: موافقة العميل، استلام، «تم التسليم يدوي» = إغلاق بعمولة
ok("customer approves the fare", call("POST", f"/cart/orders/{O1}/fare/approve", {"fee": 40}, cust)[0] == 200)
ok("courier picks the stop", call("POST", f"/cart/courier/{O1}/stops/{stop1}/picked", {}, ct)[0] == 200)
ok("order is collecting", sql("SELECT status FROM cart_orders WHERE id=?", O1)[0][0] == "collecting")
ok("complete needs a reason", call("POST", f"/admin/cart/orders/{O1}/complete", {"reason": "x"}, at)[0] == 400)
s, r = call("POST", f"/admin/cart/orders/{O1}/complete", {"reason": "العميل استلم والكود ما اتسجلش"}, at)
ok("admin closes as «delivered manually»", s == 200 and r["status"] == "completed" and r["debt"] == 0)
ok("commission charged exactly once, like a normal delivery", sql("SELECT COUNT(*),COALESCE(SUM(amount),0) FROM wallet_entries WHERE kind='commission' AND ref_type='cart_order' AND ref_id=?", O1) == [(1, -4.0)])
ok("audit log records the manual close with its reason", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.admin_complete' AND target=? AND detail LIKE '%الكود ما اتسجلش%'", str(O1))[0][0] == 1)
ok("complete refused on an already closed order", call("POST", f"/admin/cart/orders/{O1}/complete", {"reason": "تاني"}, at)[0] == 409)
ok("reversing the commission still works from the cart panel", call("POST", f"/admin/cart/orders/{O1}/reverse-commission", {"reason": "مرتجع تجريبي"}, at)[1] == {"reversed": 4.0})
ok("cancelling a completed order is refused", call("POST", f"/admin/cart/orders/{O1}/cancel", {"reason": "سبب"}, at)[0] == 409)

# ---- 5) «توصيل من المحل»: إغلاق بدون مندوب وبدون عمولة
O2 = new_order("adm-2")
s, r = call("POST", f"/admin/cart/orders/{O2}/shop-delivery", {"reason": "المحل وصّل بنفسه"}, at)
ok("admin closes a courier-less order as «delivered by the shop»", s == 200 and r["status"] == "completed" and r["shop_delivery"] is True)
ok("no commission is charged when the shop delivers (no courier)", sql("SELECT COUNT(*) FROM wallet_entries WHERE kind='commission' AND ref_type='cart_order' AND ref_id=?", O2)[0][0] == 0)
ok("shop-delivery is refused on an order that is no longer searching", call("POST", f"/admin/cart/orders/{O2}/shop-delivery", {"reason": "محاولة تانية"}, at)[0] == 409)

# ---- 6) إلغاء إداري بسبب: يلغي، ينبّه العميل والمندوب، ويتسجل
O3 = new_order("adm-3")
ok("admin assigns a courier without a fare (courier proposes later)", call("POST", f"/admin/cart/orders/{O3}/assign", {"courier_phone": "01090000032"}, at)[1]["fare_status"] == "draft")
HITS[:] = []
s, r = call("POST", f"/admin/cart/orders/{O3}/cancel", {"reason": "طلب مكرر من العميل"}, at); time.sleep(.7)
ok("admin cancels with a reason", s == 200 and r["status"] == "cancelled" and sql("SELECT status FROM cart_orders WHERE id=?", O3)[0][0] == "cancelled")
ok("customer and courier both got a cancel push", any(cid in h[0] for h in HITS) and any(ctid in h[0] for h in HITS))
ok("audit log records the cancellation reason", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.admin_cancel' AND target=? AND detail LIKE '%طلب مكرر%'", str(O3))[0][0] == 1)
ok("cancelling twice is refused", call("POST", f"/admin/cart/orders/{O3}/cancel", {"reason": "تاني"}, at)[0] == 409)
ok("no commission entries were created by cancellation", sql("SELECT COUNT(*) FROM wallet_entries WHERE ref_type='cart_order' AND ref_id=?", O3)[0][0] == 0)

# ---- 7) مراجعة 7 ديسمبر: صلاحيات الموظف، حواجز التعيين، وسبب «توصيل من المحل» إجباري
call("POST", "/admin/staff-perms/%d" % staff, {"key": "orders", "mode": "read", "allowed": False}, at)  # موظف بمنح تبويب «الطلبات» مقفول
ok("staff denied by the orders tab grant cannot read cart orders", call("GET", "/admin/cart-orders", None, staff_t)[0] == 403)
ok("...nor the courier picker", call("GET", "/admin/cart-couriers", None, staff_t)[0] == 403)
ok("...and the same grant closes delivery orders too (consistency)", call("GET", "/admin/orders", None, staff_t)[0] == 403)
call("POST", "/admin/staff-perms/%d" % staff, {"key": "orders", "mode": "read", "allowed": True}, at)
ok("staff with the orders tab grant reads both again", call("GET", "/admin/cart-orders", None, staff_t)[0] == 200 and call("GET", "/admin/cart-couriers", None, staff_t)[0] == 200)
call("POST", "/admin/staff-perms/%d" % staff, {"key": "cart", "mode": "write", "allowed": True}, at)
O4 = new_order("adm-4")
ok("a cart-write grant never opens «تم التسليم يدوي» (money)", call("POST", f"/admin/cart/orders/{O4}/complete", {"reason": "محاولة موظف"}, staff_t)[0] == 403)
ok("a cart-write grant never opens manual courier assignment", call("POST", f"/admin/cart/orders/{O4}/assign", {"courier_id": ctid}, staff_t)[0] == 403)

Z3 = Z["أبو مصطفى"]
far, farid = user("01090000035", "مندوب بعيد")
apply_docs(call, far); call("POST", f"/admin/couriers/{farid}/review", {"status": "approved"}, at)
sql("UPDATE couriers SET region_id=? WHERE user_id=?", Z3, farid)
poor, poorid = user("01090000036", "مندوب رصيده صفر")
apply_docs(call, poor); call("POST", f"/admin/couriers/{poorid}/review", {"status": "approved"}, at)
lst = call("GET", f"/admin/cart-couriers?order_id={O4}", None, at)[1]
row = [x for x in lst if x["id"] == farid]
ok("courier picker shows region, available balance and coverage of the order", len(row) == 1 and row[0]["region_name"] == "أبو مصطفى" and isinstance(row[0]["available"], (int, float)) and row[0]["covers_order"] is False)
s, r = call("POST", f"/admin/cart/orders/{O4}/assign", {"courier_id": farid}, at)
ok("assigning a courier from outside the order region is refused with a clear reason", s == 409 and "مش بيغطي منطقة الطلب" in r["error"])
ok("the refused attempt is audited", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.admin_assign_denied' AND target=? AND detail LIKE '%out_of_region%'", str(O4))[0][0] == 1)
s, r = call("POST", f"/admin/cart/orders/{O4}/assign", {"courier_id": poorid}, at)
ok("assigning a courier whose balance cannot cover the commission is refused", s == 409 and "ما يغطيش عمولة" in r["error"])
ok("that refusal is audited too", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.admin_assign_denied' AND target=? AND detail LIKE '%insufficient_balance%'", str(O4))[0][0] == 1)
ok("the good courier is still assignable", call("POST", f"/admin/cart/orders/{O4}/assign", {"courier_id": ctid}, at)[0] == 200)
O5 = new_order("adm-5")
ok("«توصيل من المحل» now requires a reason", call("POST", f"/admin/cart/orders/{O5}/shop-delivery", {}, at)[0] == 400)
ok("...and works with one", call("POST", f"/admin/cart/orders/{O5}/shop-delivery", {"reason": "المحل وصّل بنفسه"}, at)[0] == 200)

print("DONE admin cart orders")
