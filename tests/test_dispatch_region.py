import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# المرحلة 25: الأجرة التفاوضية (مناطق ثابتة + أجرة افتراضية بحدّين + اقتراح المندوب + موافقة/رفض العميل + عمولة مرة واحدة)
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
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

# ---- توجيه الطلبات حسب منطقة المندوب (سؤال المستخدم 7:11)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
CITY = 3; V1 = Z["فرج الكبرى / الكوم"]; V2 = Z["المثلث / البرية (عزبة البط)"]
ok("المناطق موجودة (مدينة + قريتين)", CITY and V1 and V2)

# ---- 1) طلب الانضمام لازم منطقة
tA, uA = user("01033330001"); tB, uB = user("01033330002")
_png = __import__("imgutil").png()
fA = call("POST", "/files", {"data": _png}, tA)[1]["id"]; fA2 = call("POST", "/files", {"data": _png}, tA)[1]["id"]
fB = call("POST", "/files", {"data": _png}, tB)[1]["id"]; fB2 = call("POST", "/files", {"data": _png}, tB)[1]["id"]
ok("انضمام بدون منطقة مرفوض", call("POST", "/couriers/apply", {"id_front_file_id": fA, "id_back_file_id": fA2}, tA)[0] == 400)
ok("انضمام بمنطقة غير موجودة مرفوض", call("POST", "/couriers/apply", {"region_id": 99999, "id_front_file_id": fA, "id_back_file_id": fA2}, tA)[0] == 400)
ok("انضمام صحيح بالمنطقة (قرية 1)", call("POST", "/couriers/apply", {"region_id": V1, "id_front_file_id": fA, "id_back_file_id": fA2}, tA)[0] == 201)
ok("انضمام صحيح بالمنطقة (قرية 2)", call("POST", "/couriers/apply", {"region_id": V2, "id_front_file_id": fB, "id_back_file_id": fB2}, tB)[0] == 201)
ok("المنطقة اتخزنت على المندوب فعلًا", sql("SELECT region_id FROM couriers WHERE user_id=?", uA)[0][0] == V1 and sql("SELECT region_id FROM couriers WHERE user_id=?", uB)[0][0] == V2)
for t, u in ((tA, uA), (tB, uB)):
    call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "TOPUP%d" % u}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
for t in (tA, tB): call("POST", "/courier/online", {"online": True}, t)

cust2, cid2 = user("01033330003")
def order2(rid, **x): return call("POST", "/delivery/orders", {"region_id": rid, "pickup_text": "مخبز", "dropoff_text": "بيت", **x}, cust2)
def sees(t, oid): return any(o["id"] == oid for o in call("GET", "/courier/available", None, t)[1])

# ---- 2) دليفري عادي في قرية 1: مندوب القرية 1 بس
s, r = order2(V1); o1 = r["id"]
ok("طلب في قرية 1 → مندوب قرية 2 مش بيشوفه (مفيش جيران متظبطين)", not sees(tB, o1))
# ---- 3) طلب على مستوى المدينة (3): كل مناديب المدينة بيشوفوه
s, r = order2(CITY); o2 = r["id"]
ok("طلب على مستوى المدينة → مندوب قرية 1 بيشوفه", sees(tA, o2))
ok("طلب على مستوى المدينة → مندوب قرية 2 بيشوفه", sees(tB, o2))
# ---- 4) طلب في قرية 2: مندوب قرية 2 بس
s, r = order2(V2); o3 = r["id"]
ok("طلب في قرية 2 → مندوب قرية 2 بيشوفه", sees(tB, o3))
ok("طلب في قرية 2 → مندوب قرية 1 مش بيشوفه", not sees(tA, o3))
# ---- 5) طلب محل: منطقته = منطقة المحل
call("POST", "/admin/shops-settings", {"enabled": True}, at); call("POST", "/admin/shop-delivery", {"enabled": True}, at)
tS, uS = user("01033330004")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الجيران", "address": "شارع 1", "phone": "01011112222", "region_id": V1}, tS)[1]["id"]
call("POST", f"/admin/shops/{sid}/review", {"status": "approved"}, at); call("POST", f"/owner/shops/{sid}/open", {}, tS)
it = call("POST", f"/owner/shops/{sid}/items", {"name_ar": "بيتزا", "price": 100}, tS)[1]["id"]
s, so = call("POST", f"/shops/{sid}/order", {"items": [{"item_id": it, "qty": 1}], "dropoff_text": "بيت العميل"}, cust2); soid = so["id"]
ok("طلب محل في قرية 1 → منطقة الطلب = منطقة المحل", sql("SELECT region_id FROM delivery_orders WHERE id=?", soid)[0][0] == V1)
ok("طلب المحل → مندوب قرية 1 بيشوفه", sees(tA, soid))
ok("طلب المحل → مندوب قرية 2 مش بيشوفه", not sees(tB, soid))
# ---- 6) نقل مندوب لمنطقة تانية من الإدارة
ok("الإدارة تنقل مندوب قرية 2 لقرية 1", call("POST", f"/admin/couriers/{uB}/region", {"region_id": V1}, at)[0] == 200 and sql("SELECT region_id FROM couriers WHERE user_id=?", uB)[0][0] == V1)
ok("بعد النقل بقى بيشوف طلبات قرية 1", sees(tB, o1))
# ---- 7) التوسّع للجيران: لو مفيش مندوب متصل في المنطقة، الجيران يشوفوا بعد ما نضيف علاقة جيرة
sql("INSERT OR IGNORE INTO region_neighbors(region_id,neighbor_id) VALUES(?,?)", V2, V1)
call("POST", "/courier/online", {"online": False}, tA)
s, r = order2(V1); o4 = r["id"]
ok("مفيش مندوب متصل في قرية 1 → جار (قرية 2) بيشوف الطلب بالتوسّع", sees(tB, o4))
# ---- 8) العميل بيبعت موقعه (GPS) من غير ما يختار منطقة → الطلب يتوجه لمنطقة الموقع (مركز دسوق مثال «الجيزة»)
M2 = sql("SELECT id FROM regions WHERE slug='eg-kfs-desouk'")[0][0]  # مركز دسوق (بالـslug: الأرقام بتتغيّر مع ترتيب الزرع)
lat, lng = sql("SELECT lat,lng FROM regions WHERE id=?", M2)[0]
tC, uC = user("01033330006")
_p = __import__("imgutil").png(); fc1 = call("POST", "/files", {"data": _p}, tC)[1]["id"]; fc2 = call("POST", "/files", {"data": _p}, tC)[1]["id"]
call("POST", "/couriers/apply", {"region_id": M2, "id_front_file_id": fc1, "id_back_file_id": fc2}, tC)
call("POST", f"/admin/couriers/{uC}/review", {"status": "approved"}, at); call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "TOPUPC%d" % uC}, tC)
for tp in call("GET", "/admin/topups", None, at)[1]:
    if tp.get("status") != "approved": call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, tC)
for _o in (o1, o2, o3, o4, soid): call("POST", f"/delivery/orders/{_o}/cancel", None, cust2)
# تحديث العقد (8 ديسمبر 2026): مفيش تحويل صامت لمنطقة الموقع — منطقة الحساب هي الحاكمة،
# ولو GPS في منطقة تانية عن منطقة الطلب، الطلب يترفض بكود DELIVERY_GPS_OUT_OF_REGION.
s, r = call("POST", "/delivery/orders", {"dropoff_lat": lat, "dropoff_lng": lng, "pickup_text": "مخبز", "dropoff_text": "بيت"}, cust2)
ok("طلب بـGPS في منطقة تانية عن منطقة العميل → 400 DELIVERY_GPS_OUT_OF_REGION (%s %s)" % (s, (r or {}).get("code")),
   s == 400 and (r or {}).get("code") == "DELIVERY_GPS_OUT_OF_REGION")
ok("ومفيش طلب اتسجل من المحاولة دي", sql("SELECT COUNT(*) FROM delivery_orders WHERE customer_id=? AND region_id=?", cust2, M2)[0][0] == 0)
ok("حساب العميل اتنقل لمنطقة الموقع", call("POST", "/me/region", {"region_id": M2}, cust2)[0] == 200)
s, r = call("POST", "/delivery/orders", {"dropoff_lat": lat, "dropoff_lng": lng, "pickup_text": "مخبز", "dropoff_text": "بيت"}, cust2)
ok("بعد ما حسابه بقى في نفس منطقة الموقع → 201 والطلب على منطقة الموقع", s == 201 and sql("SELECT region_id FROM delivery_orders WHERE id=?", r["id"])[0][0] == M2)
ok("الطلب ده بيوصل لمندوب منطقة الموقع", any(o["id"] == r["id"] for o in call("GET", "/courier/available", None, tC)[1]))
ok("ومش بيوصل لمندوب منطقة تانية (الرياض)", not any(o["id"] == r["id"] for o in call("GET", "/courier/available", None, tA)[1]))
call("POST", "/me/region", {"region_id": 3}, cust2)  # رجوع لمنطقة الاختبار الأصلية لباقي الأقسام

# ---- 9) طلب محل: إرسال متوازي — مندوب يقبل قبل ما المحل يقبل
tS2, uS2 = user("01033330005")
# قرار 8 ديسمبر 2026: الطلب من محل في منطقة تانية مرفوض — العميل يبقى في منطقة المحل للجزء ده.
sql("UPDATE users SET region_id=? WHERE phone=?", M2, "01033330003")
sid2 = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم التوازي", "address": "شارع 2", "phone": "01011113333", "region_id": M2}, tS2)[1]["id"]
call("POST", f"/admin/shops/{sid2}/review", {"status": "approved"}, at); call("POST", f"/owner/shops/{sid2}/open", {}, tS2)
it2 = call("POST", f"/owner/shops/{sid2}/items", {"name_ar": "بيتزا", "price": 80}, tS2)[1]["id"]
call("POST", "/courier/online", {"online": True}, tC)
s, so2 = call("POST", f"/shops/{sid2}/order", {"items": [{"item_id": it2, "qty": 1}], "dropoff_text": "بيت العميل 2"}, cust2)
assert "id" in (so2 or {}), ("shop order rejected", s, so2)
o9 = so2["id"]
sql("UPDATE users SET region_id=3 WHERE phone=?", "01033330003")  # رجوع لمنطقة 3 لباقي التست
ok("طلب المحل بيظهر لمندوب المنطقة فورًا قبل قبول المحل", any(o["id"] == o9 for o in call("GET", "/courier/available", None, tC)[1]))
acc = call("POST", f"/courier/orders/{o9}/accept", None, tC)
ok("المندوب يقدر يقبل قبل ما المحل يقبل", acc[0] == 200)
ok("حالة المحل لسه مش accepted", sql("SELECT shop_status FROM shop_delivery_links WHERE order_id=?", o9)[0][0] != "accepted")
adv = call("POST", f"/courier/orders/{o9}/status", {"to": "heading_pickup"}, tC)
print("SHOP_PARALLEL", acc[0], "shop_status=", sql("SELECT shop_status FROM shop_delivery_links WHERE order_id=?", o9)[0][0], "advance=", adv)
# ---- 10) سباق: المحل يرفض بعد ما المندوب قبل
rej = call("POST", f"/owner/shops/{sid2}/orders/{o9}/reject", {}, tS2)
print("REJ", rej)
ok("المحل يرفض بعد قبول المندوب → الطلب يتلغي", rej[0] == 200 and sql("SELECT status FROM delivery_orders WHERE id=?", o9)[0][0] == "cancelled")
ok("المندوب اتحرر (مش متسجل على الطلب)", sql("SELECT courier_id FROM delivery_orders WHERE id=?", o9)[0][0] is None)
ok("مفيش عمولة اتخصمت على الطلب الملغي", sql("SELECT COUNT(*) FROM wallet_entries WHERE kind='commission' AND ref_id=?", o9)[0][0] == 0)
ok("المندوب رجع يستقبل طلبات عادي", call("POST", "/courier/online", {"online": True}, tC)[0] == 200)
print("ALL PASS")
