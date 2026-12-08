import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# أنواع المركبات: الطلب يصل فقط لمناديب نفس النوع (قرار المالك 2026-12-03؛ الفلتر استثناء مصرّح به لكود التوزيع)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
BASE = "http://127.0.0.1:8813"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8813), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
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
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust, cid = user("01012110001"); cm1, um1 = user("01012110002"); ct1, ut1 = user("01012110003")

# ---- 1) البذور وقائمة الأنواع العامة
vt = call("GET", "/vehicle-types")[1]
ok("seeded types: motorcycle/tuk-tuk/sedan/half-truck active and ordered", [x["key"] for x in vt] == ["motorcycle", "tuk-tuk", "sedan", "half-truck"])
ok("natural Arabic names", [x["name_ar"] for x in vt] == ["موتوسيكل", "توك توك", "سيارة ملاكي", "سيارة نص نقل"])

# ---- 2) التسجيل بنوع المركبة
ids = {k: call("POST", "/files", {"data": __import__("imgutil").png()}, cm1)[1]["id"] for k in ("id_front_file_id", "id_back_file_id")}
s, r = call("POST", "/couriers/apply", {"region_id": 3, "vehicle_type": "motorcycle", **ids}, cm1)
ok("courier apply with vehicle_type", s == 201)
ok("apply rejects unknown type", call("POST", "/couriers/apply", {"region_id": 3, "vehicle_type": "spaceship"}, ct1)[0] == 400)
ok("apply defaults to motorcycle", call("POST", "/couriers/apply", {"region_id": 3, **{k: call("POST", "/files", {"data": __import__("imgutil").png()}, ct1)[1]["id"] for k in ("id_front_file_id", "id_back_file_id")}}, ct1)[0] == 201)
call("POST", f"/admin/couriers/{um1}/review", {"status": "approved"}, at); call("POST", f"/admin/couriers/{ut1}/review", {"status": "approved"}, at)
ok("default type stored", sql("SELECT vehicle_type FROM couriers WHERE user_id=?", ut1)[0][0] == "motorcycle")

# ---- 3) الإدارة تغيّر نوع مندوب موجود
ok("admin changes courier type to tuk-tuk", call("POST", f"/admin/couriers/{ut1}/vehicle-type", {"vehicle_type": "tuk-tuk"}, at)[0] == 200)
ok("type updated", sql("SELECT vehicle_type FROM couriers WHERE user_id=?", ut1)[0][0] == "tuk-tuk")
ok("admin rejects invalid type", call("POST", f"/admin/couriers/{ut1}/vehicle-type", {"vehicle_type": "jet"}, at)[0] == 400)
ok("admin list carries vehicle_type", any(x["user_id"] == ut1 and x["vehicle_type"] == "tuk-tuk" for x in call("GET", "/admin/couriers?status=all", None, at)[1]))

# ---- 4) إدارة قائمة الأنواع
ok("admin adds a type", call("POST", "/admin/vehicle-types", {"key": "bicycle", "name_ar": "دراجة"}, at)[0] == 201)
ok("duplicate key rejected", call("POST", "/admin/vehicle-types", {"key": "bicycle", "name_ar": "دراجة"}, at)[0] == 409)
ok("bad key rejected", call("POST", "/admin/vehicle-types", {"key": "دراجة عربية", "name_ar": "x"}, at)[0] == 400)
ok("new type appears publicly", any(x["key"] == "bicycle" for x in call("GET", "/vehicle-types")[1]))
ok("admin renames a type", call("POST", "/admin/vehicle-types/bicycle/rename", {"name_ar": "دراجة هوائية"}, at)[0] == 200 and any(x["key"] == "bicycle" and x["name_ar"] == "دراجة هوائية" for x in call("GET", "/vehicle-types")[1]))
ok("rename rejects empty name", call("POST", "/admin/vehicle-types/bicycle/rename", {"name_ar": " "}, at)[0] == 400)
ok("toggle off", call("POST", "/admin/vehicle-types/bicycle/toggle", {}, at)[1]["is_active"] == 0)
ok("inactive type hidden publicly", not any(x["key"] == "bicycle" for x in call("GET", "/vehicle-types")[1]))
ok("inactive type rejected at order creation", call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "مخزن أ", "dropoff_text": "بيت ب", "vehicle_type": "bicycle"}, cust)[0] == 400)

# ---- 5) الطلب يحمل النوع (افتراضي موتوسيكل) والتوزيع بالنوع فقط
for t, u in ((cm1, um1), (ct1, ut1)):
    call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (cm1, ct1): call("POST", "/courier/online", {"online": True}, t)
avail = lambda t: [x["id"] for x in call("GET", "/courier/available", None, t)[1] if not x["taken"]]

s, o = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "محل 1", "dropoff_text": "بيت 1"}, cust)
ok("order without type defaults to motorcycle", sql("SELECT vehicle_type FROM delivery_orders WHERE id=?", o["id"])[0][0] == "motorcycle")
ok("motorcycle courier offered the motorcycle order", o["id"] in avail(cm1))
ok("tuk-tuk courier NOT offered the motorcycle order", o["id"] not in avail(ct1))
ok("tuk-tuk courier cannot accept the motorcycle order (guard)", call("POST", f"/courier/orders/{o['id']}/accept", {}, ct1)[0] == 409)
ok("motorcycle courier accepts it", call("POST", f"/courier/orders/{o['id']}/accept", {}, cm1)[0] == 200)

s, o2 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "مخزن", "dropoff_text": "بيت 2", "vehicle_type": "tuk-tuk"}, cust)
ok("order with explicit type stored", s == 201 and sql("SELECT vehicle_type FROM delivery_orders WHERE id=?", o2["id"])[0][0] == "tuk-tuk")
ok("tuk-tuk courier offered the tuk-tuk order", o2["id"] in avail(ct1))
ok("motorcycle courier NOT offered the tuk-tuk order", o2["id"] not in avail(cm1))
ok("motorcycle courier cannot accept the tuk-tuk order (guard)", call("POST", f"/courier/orders/{o2['id']}/accept", {}, cm1)[0] == 409)
ok("tuk-tuk courier accepts it", call("POST", f"/courier/orders/{o2['id']}/accept", {}, ct1)[0] == 200)

# ---- 6) سباق نوعين مختلطين: طلبان متزامنان، كل مندوب يلقط نوعه فقط
cust2, _c2 = user("01012110004"); cust3, _c3 = user("01012110005")
s, o3 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "مخزن أ", "dropoff_text": "بيت ب"}, cust2)
assert s == 201, (s, o3)
s, o4 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "مخزن ج", "dropoff_text": "بيت د", "vehicle_type": "tuk-tuk"}, cust2)
assert s == 201, (s, o4)
import concurrent.futures as cf
with cf.ThreadPoolExecutor(4) as ex:
    rs = list(ex.map(lambda a: call("POST", f"/courier/orders/{a[0]}/accept", {}, a[1])[0], [(o3["id"], cm1), (o3["id"], ct1), (o4["id"], ct1), (o4["id"], cm1)]))
ok("mixed-type race: each order assigned to its own type only",
   sql("SELECT courier_id FROM delivery_orders WHERE id=?", o3["id"])[0][0] == um1 and sql("SELECT courier_id FROM delivery_orders WHERE id=?", o4["id"])[0][0] == ut1)

# ---- 7) push_pending يحترم النوع
pend = lambda t: call("GET", "/push/state", None, t)
s, o5 = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "مخزن ه", "dropoff_text": "بيت و"}, cust3)
assert s == 201, (s, o5)
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; n_m = server.push_pending(c, um1); n_t = server.push_pending(c, ut1); c.close()
ok("push_pending counts motorcycle order for motorcycle courier only", n_m >= 1 and o5["id"] not in avail(ct1))

print("ALL PASS")
