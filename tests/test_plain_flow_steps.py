import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# المرحلة 25: الأجرة التفاوضية (مناطق ثابتة + أجرة افتراضية بحدّين + اقتراح المندوب + موافقة/رفض العميل + عمولة مرة واحدة)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
server.init("01000000000", "AdminPass123")  # التشغيل المتكرر لا يكرّر المناطق ولا يكتب فوق الأسعار
BASE = "http://127.0.0.1:8841"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8841), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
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
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)

# ---- المناطق والأسعار الافتراضية
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
EXPECT = {"فرج الكبرى / الكوم": 15, "المثلث / البرية (عزبة البط)": 25, "الحصفة / الثابت": 35, "أبو مصطفى": 40, "منشأة سلامة": 45, "الضبعة / الرصيف": 50, "الوزارية": 60, "العاقولة": 90, "بقلولة / العمران": 100, "المجد 55": 120}
ok("10 zones seeded under Riyad", set(Z) == set(EXPECT) and sql("SELECT COUNT(*) FROM regions WHERE parent_id=3")[0][0] == 10)
fees = {f["name_ar"]: f for f in call("GET", "/admin/settings", None, at)[1]["fees"]}
ok("default prices exact", all(fees[n]["fee"] == v for n, v in EXPECT.items()))
Z1, Z2 = Z["فرج الكبرى / الكوم"], Z["المجد 55"]
ok("fee endpoint exposes availability only", call("GET", f"/delivery/fee?region_id={Z1}")[1] == {"available": True})
ok("admin rejects negative fee", call("POST", "/admin/region-fees", {"region_id": Z1, "fee": -1}, at)[0] == 400)

# ---- أطراف
cust, cid = user("01022220001"); c1, u1 = user("01022220002"); c2, u2 = user("01022220003")
for t, u in ((c1, u1), (c2, u2)):
    apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF" + str(u).zfill(4)}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (c1, c2): call("POST", "/courier/online", {"online": True}, t)
def order(rid=Z1, **x): return call("POST", "/delivery/orders", {"region_id": rid, "pickup_text": "مخبز النور", "dropoff_text": "شارع المدرسة", **x}, cust)
def mine(oid): return [o for o in call("GET", "/delivery/orders", None, cust)[1] if o["id"] == oid][0]
def cord(t, oid): return [o for o in call("GET", "/courier/orders", None, t)[1] if o["id"] == oid][0]
def walk(t, oid):
    for to in ("heading_pickup", "picked_up", "heading_customer", "arrived", "awaiting_confirmation"):
        if call("POST", f"/courier/orders/{oid}/status", {"to": to}, t)[0] != 200: return False
    return True
def comm_rows(oid): return sql("SELECT user_id,amount FROM wallet_entries WHERE kind='commission' AND ref_type='order' AND ref_id=?", oid)

# ---- مسار الدليفري العادي كما وصفه المستخدم: العميل يكتب 15 → المندوب يقاوم مرة بـ20 → العميل يرفض → مندوب تاني بنفس الـ15
s, r = order(Z1, offer_fee=15); oid = r["id"]
ok("1) العميل هو اللي بيبدأ ويكتب أجرته (15)", s == 201 and sql("SELECT offer_fee,fee,fare_status FROM delivery_orders WHERE id=?", oid)[0] == (15, 15, "none"))
ok("2) العميل بيشوف أجرته 15 في قائمة طلباته", mine(oid)["offer_fee"] == 15)
av = [o for o in call("GET", "/courier/available", None, c1)[1] if o["id"] == oid][0]
ok("3) المندوب بيشوف عرض العميل 15 قبل ما يقبل", av.get("offer_fee") == 15 and "fee" not in av)
ok("4) المندوب يقبل مع مقاومة (counter:true) → draft مش قبول مباشر", call("POST", f"/courier/orders/{oid}/accept", {"counter": True}, c1)[0] == 200 and cord(c1, oid)["fare_status"] == "draft")
ok("5) المندوب يقاوم مرة واحدة بس بسعره (20)", call("POST", f"/courier/orders/{oid}/fare", {"fee": 20}, c1)[0] == 200 and cord(c1, oid)["fare_status"] == "proposed")
ok("6) العميل بيشوف 20 مقترحة (لسه محتاجة موافقته)", mine(oid)["fee"] == 20 and mine(oid)["fare_status"] == "proposed")
ok("7) العميل ممنوع يعمل قاومة تانية في الدليفري العادي (مفيش endpoint)", call("POST", f"/shop-delivery/orders/{oid}/fare/counter", {"amount": 18}, cust)[0] in (404, 409))
ok("8) العميل يرفض 20 → الطلب يرجع searching والمندوب يتشال", call("POST", f"/delivery/orders/{oid}/fare/reject", {"fee": 20}, cust)[0] == 200 and sql("SELECT status,courier_id,fare_status,offer_fee FROM delivery_orders WHERE id=?", oid)[0] == ("searching", None, "none", 15))
ok("9) العميل شايف طلبه لسه مفتوح بنفس أجرته 15", mine(oid)["status"] == "searching" and mine(oid)["offer_fee"] == 15 and mine(oid)["fee"] is None)
ok("10) المندوب اللي رفض مش بيشوفه تاني ومش يقدر يقبله", all(x["id"] != oid for x in call("GET", "/courier/available", None, c1)[1]) and call("POST", f"/courier/orders/{oid}/accept", None, c1)[0] == 409)
av2 = [o for o in call("GET", "/courier/available", None, c2)[1] if o["id"] == oid][0]
ok("11) مندوب تاني بيشوف نفس الطلب بنفس الـ15", av2.get("offer_fee") == 15 and av2.get("taken") == 0)
ok("12) مندوب تاني يقبل مباشرة على 15 (قبول بدون مقاومة)", call("POST", f"/courier/orders/{oid}/accept", None, c2)[0] == 200 and sql("SELECT fare_status,fee,commission FROM delivery_orders WHERE id=?", oid)[0] == ("approved", 15, 4.0))
ok("13) العميل بيشوف الأجرة 15 معتمدة + اسم المندوب", mine(oid)["fee"] == 15 and mine(oid)["fare_status"] == "approved" and mine(oid)["courier_name"])
ok("14) المندوب بيكمّل المراحل", walk(c2, oid))
code = sql("SELECT delivery_code FROM delivery_orders WHERE id=?", oid)[0][0]
ok("15) التسليم بالكود بيقفل الطلب", call("POST", f"/courier/orders/{oid}/handover", {"code": code}, c2)[0] == 200)
ok("16) عمولة واحدة بس (4)", comm_rows(oid) == [(u2, -4.0)])
print("ALL PASS")
