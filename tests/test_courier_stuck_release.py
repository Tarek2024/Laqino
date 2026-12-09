import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# طلب معلّق على مندوب اتوقف حسابه: يتحرر تلقائيًا بعد المهلة (stuck_release_secs، 10 دقايق افتراضيًا)
# ويرجع للبحث عن مندوب تاني — بلا أي خصم عمولة وبلا حجز رصيد على المندوب الموقوف.
# قرار المالك 6 ديسمبر 2026 (بعد تقرير Delivery QA).
import os, json, time, threading, urllib.request, urllib.error, tempfile, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
BASE = "http://127.0.0.1:8801"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8801), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB, timeout=15); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def row(oid): return sql("SELECT status,courier_id,fare_status,updated_at,search_started_at FROM delivery_orders WHERE id=?", oid)[0]
def backdate(oid, secs): sql("UPDATE delivery_orders SET updated_at=updated_at-?,search_started_at=search_started_at-? WHERE id=?", secs, secs, oid)
def sweep(): call("GET", "/admin/orders", None, at)   # أي طلب API بينادي sweep(c)
def wallet(tok, uid=None):
    # المندوب الموقوف مايقدرش يفتح محفظته (403)، فنقرا نفس حساب السيرفر من الداتابيز
    if uid is not None:
        bal = sql("SELECT (SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?)+(SELECT COALESCE(SUM(amount),0) FROM wallet_adjustments WHERE user_id=?)", uid, uid)[0][0]
        held = sql("SELECT COALESCE(SUM(commission),0) FROM delivery_orders o WHERE o.courier_id=? AND o.status NOT IN('completed','cancelled','disputed') AND NOT EXISTS(SELECT 1 FROM wallet_entries w WHERE w.kind='commission' AND w.ref_type='order' AND w.ref_id=o.id)", uid)[0][0]
        return round(float(bal), 2), round(float(bal) - float(held), 2)
    w = call("GET", "/courier/wallet", None, tok)[1]; return w["balance"], w["available"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01033330001"); c1, u1 = user("01033330002"); c2, u2 = user("01033330003")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", "/admin/couriers/%d/review" % u, {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "SR%05d" % u}, t)
for tp in call("GET", "/admin/topups", None, at)[1]:
    call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)

def new_order(fee=20):
    s, o = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "صيدلية الأمل", "dropoff_text": "شارع النيل 4", "offer_fee": fee}, cust)
    assert s == 201, o
    return o["id"]

# ---- 1) مندوب معتمد ثابت على طلب: مايتحررش (حارس)
o1 = new_order()
call("GET", "/courier/available", None, c1)
assert call("POST", "/courier/orders/%d/accept" % o1, {}, c1)[0] == 200
backdate(o1, 900); sweep()
ok("طلب مندوب معتمد (حتى لو ثابت 15 دقيقة) مايتحررش", row(o1)[0] == "assigned" and row(o1)[1] == u1)
call("POST", "/delivery/orders/%d/cancel" % o1, {}, cust)

# ---- 2) طلب لمندوب اتوقف: مايتحررش قبل المهلة
o2 = new_order()
call("GET", "/courier/available", None, c1)
assert call("POST", "/courier/orders/%d/accept" % o2, {}, c1)[0] == 200
ok("قبل التوقف: العمولة محجوزة من رصيد المندوب (متاح = 296)", wallet(None, u1) == (300.0, 296.0))
call("POST", "/admin/couriers/%d/review" % u1, {"status": "suspended", "reason": "مراجعة"}, at)
sweep()
ok("مندوب موقوف حديثًا: الطلب لسه مسلّم له (المهلة لسه ما خلصتش)", row(o2)[0] == "assigned" and row(o2)[1] == u1)

# ---- 3) بعد المهلة: يتحرر ويرجع searching
backdate(o2, 601); sweep()
r = row(o2)
ok("بعد 10 دقايق: الطلب رجع searching وبلا مندوب وبلا أجرة معلّقة", r[0] == "searching" and r[1] is None and r[2] == "none")
ok("نافذة البحث اتجددت (search_started_at حديث)", r[4] >= int(time.time()) - 5)
ok("الحدث مسجّل: assigned → searching بفاعل النظام (NULL)",
   sql("SELECT COUNT(*) FROM order_events WHERE order_id=? AND from_status='assigned' AND to_status='searching' AND actor_id IS NULL", o2)[0][0] == 1)
ok("العملية مسجّلة في التدقيق", sql("SELECT COUNT(*) FROM audit_log WHERE action='order.stuck_courier_released' AND target=?", str(o2))[0][0] == 1)
ok("مفيش عمولة اتخصمت من المندوب الموقوف", sql("SELECT COUNT(*) FROM wallet_entries WHERE kind='commission' AND ref_type='order' AND ref_id=?", o2)[0][0] == 0)
ok("الرصيد ما اتأثرش والحجز اتحرر (300 / 300)", wallet(None, u1) == (300.0, 300.0))
ok("عروض قديمة اتمسحت زي مسار التخلّي", sql("SELECT COUNT(*) FROM order_offers WHERE order_id=?", o2)[0][0] == 0)

# ---- 4) الطلب المتحرر يتعرض على مندوب تاني ويقبله
av = call("GET", "/courier/available", None, c2)[1]
ok("مندوب تاني يشوف الطلب المتحرر", any(x["id"] == o2 for x in av))
ok("ويقدر يقبله", call("POST", "/courier/orders/%d/accept" % o2, {}, c2)[0] == 200 and row(o2)[1] == u2)

# ---- 5) تكرار الـsweep مايكررش الحدث
for _ in range(3): sweep()
ok("تكرار الـsweep مايكررش الحدث ولا يلمس الطلب الجديد",
   sql("SELECT COUNT(*) FROM order_events WHERE order_id=? AND from_status='assigned' AND to_status='searching'", o2)[0][0] == 1
   and sql("SELECT COUNT(*) FROM audit_log WHERE action='order.stuck_courier_released' AND target=?", str(o2))[0][0] == 1 and row(o2)[1] == u2)

# ---- 6) الطلب اللي البضاعة اتحركت فيه (picked_up): مايتحررش تلقائيًا
o3 = new_order()
call("GET", "/courier/available", None, c2)
assert call("POST", "/courier/orders/%d/accept" % o3, {}, c2)[0] == 200
for to in ("heading_pickup", "picked_up"):
    assert call("POST", "/courier/orders/%d/status" % o3, {"to": to}, c2)[0] == 200
call("POST", "/admin/couriers/%d/review" % u2, {"status": "suspended", "reason": "مراجعة"}, at)
backdate(o3, 3600); sweep()
ok("طلب مستلَم بالفعل (picked_up) مايتحررش تلقائيًا — البضاعة مع المندوب",
   row(o3)[0] == "picked_up" and row(o3)[1] == u2)
ok("والإدارة لسه تقدر تلغيه يدويًا (سلوك موجود مااتغيرش)",
   call("POST", "/admin/orders/%d/cancel" % o3, {}, at)[0] == 200 and row(o3)[0] == "cancelled")

# ---- 7) مندوب رجع للاعتماد: طلبه القديم مايتحررش (الشرط حالة الحساب لحظة التنفيذ)
call("POST", "/admin/couriers/%d/review" % u1, {"status": "approved"}, at)
o4 = new_order()
call("POST", "/courier/online", {"online": True}, c1)
call("GET", "/courier/available", None, c1)
assert call("POST", "/courier/orders/%d/accept" % o4, {}, c1)[0] == 200
call("POST", "/admin/couriers/%d/review" % u1, {"status": "suspended"}, at)
call("POST", "/admin/couriers/%d/review" % u1, {"status": "approved"}, at)
backdate(o4, 3600); sweep()
ok("مندوب معتمد تاني: طلبه القديم مايتحررش مهما قدم (الشرط حالة الحساب لحظة التنفيذ)", row(o4)[0] == "assigned" and row(o4)[1] == u1)
call("POST", "/delivery/orders/%d/cancel" % o4, {}, cust)

# ---- 8) المندوب المرفوض/الملغي اعتماده زي الموقوف: طلبه يتحرر
call("POST", "/admin/couriers/%d/review" % u1, {"status": "rejected", "reason": "مستندات"}, at)
call("POST", "/admin/couriers/%d/review" % u2, {"status": "approved"}, at)  # كان موقوف من البند 6
o5 = new_order()
call("POST", "/courier/online", {"online": True}, c2)
call("GET", "/courier/available", None, c2)
assert call("POST", "/courier/orders/%d/accept" % o5, {}, c2)[0] == 200
call("POST", "/admin/couriers/%d/review" % u2, {"status": "suspended"}, at)
backdate(o5, 601); sweep()
ok("مندوب موقوف تاني: طلبه يتحرر كذلك", row(o5)[0] == "searching" and row(o5)[1] is None)
print("ALL PASS")
