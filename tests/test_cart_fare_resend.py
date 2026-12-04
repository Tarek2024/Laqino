import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# إعادة إرسال الأجرة المعدّلة من المندوب (cart.py): POST /api/cart/courier/<id>/fare/resend — حراسة المندوب المسند فقط،
# الطلب لازم يكون بانتظار رد العميل (proposed)، إشعار للعميل مع كل إرسال، تسجيل كل مقترح في التاريخ، والقبول/الرفض زي ما هو.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs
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
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01091000003"); c1, u1 = user("01091000005"); c2, u2 = user("01091000006")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st, uid1 = user("01091000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)
def new_proposed4(rk, tok):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, co
    oid = co["id"]
    assert call("POST", f"/cart/courier/{oid}/accept", None, tok)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, tok)[0] == 200
    return oid
def new_proposed(rk):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st == 201, co
    oid = co["id"]
    assert call("POST", f"/cart/courier/{oid}/accept", None, c1)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, c1)[0] == 200
    return oid

# ---- إعادة إرسال أجرة معدّلة من المندوب
def notif_count(kind="cart.fare"):
    return sql("SELECT COUNT(*) FROM notifications WHERE kind=?", kind)[0][0]
def hist(oid):
    return sql("SELECT event, detail FROM cart_events WHERE cart_order_id=? AND event='fare_reproposed' ORDER BY id", oid)

OID = new_proposed("rk-r1")
n0 = notif_count()
ok("قبل التعديل: 40 ج مقترحة", sql("SELECT fee,fare_status FROM cart_orders WHERE id=?", OID)[0] == (40, "proposed"))
s, r = call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": 55}, c1)
ok("المندوب المسند يعدّل ويعيد الإرسال: 200", s == 200 and r["fee"] == 55 and r["previous_fee"] == 40 and r["fare_status"] == "proposed")
ok("الأجرة والعمولة اتحدّثوا والطلب لسه بانتظار العميل", sql("SELECT fee,commission,fare_status,status FROM cart_orders WHERE id=?", OID)[0] == (55, 4, "proposed", "assigned"))
ok("إشعار جديد للعميل مع كل إعادة إرسال", notif_count() == n0 + 1)
n1 = notif_count()
call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": 60}, c1)
ok("إعادة إرسال تانية: إشعار تاني", notif_count() == n1 + 1 and sql("SELECT fee FROM cart_orders WHERE id=?", OID)[0][0] == 60)
h = hist(OID)
ok("كل مقترح متسجل في التاريخ بالقديم والجديد", len(h) == 2 and json.loads(h[0][1])["fee"] == 55 and json.loads(h[0][1])["previous_fee"] == 40 and json.loads(h[1][1])["fee"] == 60 and json.loads(h[1][1])["previous_fee"] == 55)
v = call("GET", f"/cart/orders/{OID}", None, cust)[1]
ok("العميل شايف الأجرة الجديدة بانتظار قراره", v["fare_status"] == "proposed" and v["fee"] == 60)
_s2 = call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": 10}, c2); print("other courier ->", _s2)
ok("مندوب تاني ما يقدرش يعدّل", _s2[0] in (403, 404) and sql("SELECT fee FROM cart_orders WHERE id=?", OID)[0][0] == 60)
ok("أجرة غير صالحة مرفوضة", call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": 0}, c1)[0] == 400 and call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": "x"}, c1)[0] == 400 and call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": -5}, c1)[0] == 400 and sql("SELECT fee FROM cart_orders WHERE id=?", OID)[0][0] == 60)
ok("العميل يوافق على الأجرة المعدّلة: 200", call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 60}, cust)[0] == 200)
ok("بعد الموافقة: approved بـ60 وعمولة 4", sql("SELECT fare_status,fee,commission FROM cart_orders WHERE id=?", OID)[0] == ("approved", 60, 4))
ok("إعادة إرسال بعد الموافقة مرفوضة 409", call("POST", f"/cart/courier/{OID}/fare/resend", {"fee": 70}, c1)[0] == 409 and sql("SELECT fee FROM cart_orders WHERE id=?", OID)[0][0] == 60)

# ---- قبل أي أجرة (draft) مرفوض
OID2 = None
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-r2"}, cust); OID2 = co["id"]
ok("مندوب يقبل الطلب (draft) — إعادة إرسال مرفوضة 409", call("POST", f"/cart/courier/{OID2}/accept", None, c1)[0] == 200 and call("POST", f"/cart/courier/{OID2}/fare/resend", {"fee": 50}, c1)[0] == 409 and sql("SELECT fare_status FROM cart_orders WHERE id=?", OID2)[0][0] == "draft")

# ---- تعديل وأنا فيه قاومة pending: القاومة القديمة تتلغي والجديدة هي المعروضة
OID3 = new_proposed("rk-r3")
ok("قاومة من العميل بـ30", call("POST", f"/cart/orders/{OID3}/fare/counter", {"amount": 30}, cust)[0] == 201)
ok("المندوب يعدّل ويعيد الإرسال رغم وجود قاومة: 200", call("POST", f"/cart/courier/{OID3}/fare/resend", {"fee": 45}, c1)[0] == 200)
ok("القاومة القديمة اتلغت (expired) فما تفضلش قابلة للقبول", sql("SELECT status FROM fare_counters WHERE order_id=?", OID3)[0][0] == "expired" and call("POST", f"/cart/courier/{OID3}/counter/accept", None, c1)[0] == 404)
v3 = call("GET", f"/cart/orders/{OID3}", None, cust)[1]
ok("العميل شايف 45 بلا قاومة معلّقة", v3["fee"] == 45 and v3["fare_status"] == "proposed" and "counter" not in v3)
ok("الرفض زي ما هو: العميل يرفض فيرجع الطلب للبحث", call("POST", f"/cart/orders/{OID3}/fare/reject", {}, cust)[0] == 200 and sql("SELECT status,fare_status FROM cart_orders WHERE id=?", OID3)[0] == ("searching", "none"))
print("DONE fare/resend")
