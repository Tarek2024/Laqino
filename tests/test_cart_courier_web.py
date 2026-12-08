import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# طلب السلة على صفحة المندوب في الويب: بيظهر في نفس قسم «طلبات متاحة» ونفس قسم «طلباتي الحالية» بتاع طلبات التوصيل،
# وبيتعامل بنفس الدورة (قبول ← اقتراح أجرة ← استلام المحطات ← في الطريق ← وصلت ← كود التسليم) عبر مسارات /api/cart/courier/*.
# التشغيل: سيرفر حقيقي + سكربت static/courier.html الحقيقي في node (test_ui_harness.js) — نفس أسلوب test_phase9_courier_ui.py.
import os, json, threading, urllib.request, urllib.error, tempfile, time, subprocess, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"  # نفس حاجز الظهور الحقيقي (is_online) — بنختبر إن السلة بتخضع لنفس شرط التوصيل
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8791; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def ui(token, steps):
    r = subprocess.run(["node", os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_harness.js"), BASE, token, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    if r.returncode: print(r.stderr[:800])
    return json.loads(r.stdout)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
cust = user("01093000003"); cr = user("01093000005"); cr_id = call("GET", "/me", None, cr)[1]["id"]
apply_docs(call, cr); call("POST", f"/admin/couriers/{cr_id}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFWEB1"}, cr)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, cr)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st = user("01093000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم النصر", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2, "lat": 30.79, "lng": 31.0}, st)[1]["id"]
call("POST", f"/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/%d/open" % sid, {}, st)
item = call("POST", f"/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
stc, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "dropoff_lat": 30.80, "dropoff_lng": 31.02, "request_key": "rk-web"}, cust)
assert stc == 201, co
OID, CODE = co["id"], co["delivery_code"]
stop_id = sql("SELECT id FROM cart_stops WHERE cart_order_id=?", OID)[0][0]

# ---- 1) نفس الـendpoint اللي الصفحة بتناديه: الحقول اللي الكارت محتاجها (محطات، مبلغ، عمولة، مسافة، منطقة)
stt, av = call("GET", "/cart/courier/available", None, cr)
ok("available returns the cart order for an online approved courier", stt == 200 and [o["id"] for o in av] == [OID])
o = av[0]
ok("card data: stops with shop name + status", [s["shop_name"] for s in o["stops"]] == ["مطعم النصر"] and o["stops"][0]["stop_status"] == "new")
ok("card data: items total + reference fee", o["items_total"] == 100 and o["reference_fee"] == 25)
ok("card data: courier commission matches the balance gate", o["commission"] == 4)
ok("card data: trip distance in km (shops + dropoff coordinates)", isinstance(o.get("distance_km"), float) and o["distance_km"] > 0)
ok("card data: region name", o.get("region_name") == "المجد 55")
ok("no customer address before the fare is approved", o.get("dropoff_text") is None)

# ---- 2) الصفحة الحقيقية: طلب السلة في قسم «طلبات متاحة» بنفس كارت التوصيل + زر القبول
r = ui(cr, [])
ok("cart order shown in the courier page available section", "طلب سلة #%d" % OID in r["final"] and "مطعم النصر" in r["final"])
ok("cart card shows amount, commission and distance", "100 ج" in r["final"] and "عمولتك: 4 ج" in r["final"] and "كم" in r["final"])
ok("cart card has the same accept button pattern", ("cacc(%d)" % OID) in r["final"] and "قبول الطلب واقتراح أجرة" in r["final"])

# ---- 3) القبول ثم اقتراح الأجرة من نفس الصفحة
r = ui(cr, [{"call": "cacc", "args": [OID], "snap": "acc"}])
ok("accepted cart order moves to «طلباتي الحالية»", "طلباتي الحالية" in r["acc"] and "طلب سلة #%d — تم قبول الطلب" % OID in r["acc"])
ok("fare box + release like a delivery order", ("cfare(%d)" % OID) in r["acc"] and ("crel(%d)" % OID) in r["acc"] and ("cadv(%d" % OID) not in r["acc"])
ok("server: order assigned with a draft fare", sql("SELECT status,fare_status FROM cart_orders WHERE id=?", OID)[0] == ("assigned", "draft"))
r = ui(cr, [{"set": {"cfe%d" % OID: "35"}, "call": "cfare", "args": [OID], "snap": "fare"}])
ok("fare proposed from the page", sql("SELECT fare_status,fee FROM cart_orders WHERE id=?", OID)[0] == ("proposed", 35) and "بانتظار موافقة العميل" in r["fare"])
ok("no pickup button before the customer approves the fare", ("cpick(%d" % OID) not in r["fare"])

# ---- 4) موافقة العميل على الأجرة ← استلام المحطة ← في الطريق ← وصلت ← كود التسليم (نفس دورة التوصيل)
call("POST", f"/cart/orders/{OID}/fare/approve", {"fee": 35}, cust)
r = ui(cr, [{"snap": "ok"}])
ok("approved fare shows the customer address + map link + pickup button", "عمارة 5 شقة 3" in r["ok"] and "خريطة" in r["ok"] and ("cpick(%d,%d,'shop')" % (OID, stop_id)) in r["ok"])
r = ui(cr, [{"call": "cpick", "args": [OID, stop_id, "shop"], "snap": "pick"}])
ok("picked stop recorded and the delivery step appears", sql("SELECT stop_status FROM cart_stops WHERE id=?", stop_id)[0][0] == "picked" and ("cadv(%d,'heading_customer')" % OID) in r["pick"])
r = ui(cr, [{"call": "cadv", "args": [OID, "heading_customer"], "snap": "road"}])
ok("heading to the customer", ("cadv(%d,'arrived')" % OID) in r["road"] and sql("SELECT status FROM cart_orders WHERE id=?", OID)[0][0] == "heading_customer")
r = ui(cr, [{"call": "cadv", "args": [OID, "arrived"], "snap": "arr"}])
ok("arrived: delivery-code box like the delivery card", ("chov(%d)" % OID) in r["arr"] and "كود التسليم" in r["arr"])
r = ui(cr, [{"set": {"chc%d" % OID: CODE}, "call": "chov", "args": [OID], "snap": "done"}])
ok("handover with the code completes the cart order", sql("SELECT status FROM cart_orders WHERE id=?", OID)[0][0] == "completed")
ok("completed order leaves «طلباتي الحالية»", "طلب سلة #%d" % OID not in r["done"])

# ---- 5) البوابة الباقية: «استقبال الطلبات» (is_available) — والنبضة اتشالت بقرار المالك 7 ديسمبر (مؤشر للإدارة بس)
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
stc, co2 = call("POST", "/cart/checkout", {"dropoff_text": "عنوان تاني", "request_key": "rk-web2"}, cust); assert stc == 201, co2
sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 600, cr_id)  # نبضة قديمة (45 ثانية عدّت)
adm = {x["user_id"]: x for x in call("GET", "/admin/couriers/online", None, at)[1]}
ok("admin panel keeps the online indicator and reads the stale heartbeat", adm[cr_id]["online"] is False and adm[cr_id]["receiving"] is True)
ok("stale heartbeat: the cart order is still listed by the endpoint the page calls", [o["id"] for o in call("GET", "/cart/courier/available", None, cr)[1]] == [co2["id"]])
r = ui(cr, [])
ok("stale heartbeat: the cart order still shows on the page (owner decision 7 Dec)", "طلب سلة #%d" % co2["id"] in r["final"])
ok("the page heartbeat keeps the admin indicator alive", {x["user_id"]: x for x in call("GET", "/admin/couriers/online", None, at)[1]}[cr_id]["online"] is True)
call("POST", "/courier/online", {"online": False}, cr)
r = ui(cr, [])
ok("receiving switch off: cart order not shown (standing courier choice, kept)", "طلب سلة #%d" % co2["id"] not in r["final"])
call("POST", "/courier/online", {"online": True}, cr)

# ---- 6) السلة مقفولة (المحلات متقفلة): الصفحة ما تتكسرش وطلبات التوصيل زي ما هي
call("POST", "/admin/shops-settings", {"enabled": False}, at)
r = ui(cr, [])
ok("cart module off: page still renders with no cart crash", "الحالة" in r["final"] and "طلب سلة #%d" % co2["id"] not in r["final"])
# ---- 7) مهلة تحرير الطلب المسند بلا أجرة (ملاحظة المراجعة): 10 دقائق ثم يرجع searching وما يتعرضش على نفس المندوب
call("POST", "/admin/shops-settings", {"enabled": True}, at)
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
stc, co3 = call("POST", "/cart/checkout", {"dropoff_text": "عنوان تالت", "request_key": "rk-web3"}, cust); assert stc == 201, co3
OID3 = co3["id"]
ok("courier accepts the third order", call("POST", "/cart/courier/%d/accept" % OID3, None, cr)[0] == 200)
sql("UPDATE cart_orders SET updated_at=? WHERE id=?", int(time.time()) - 700, OID3)  # عدّت المهلة (افتراضي 600 ثانية)
call("GET", "/cart/courier/available", None, cr)  # أي نداء بيمرّ على _sweep/_release_stale_assignments
ok("assigned without a fare for 10+ minutes goes back to searching", sql("SELECT status,courier_id,fare_status FROM cart_orders WHERE id=?", OID3)[0] == ("searching", None, "none"))
ok("the courier who sat on it is not offered it again", sql("SELECT status FROM cart_offers WHERE cart_order_id=? AND courier_id=?", OID3, cr_id)[0][0] == "rejected")
ok("timeout event + customer note recorded", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND event='assignment_timeout'", OID3)[0][0] == 1 and sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='cart.fare_released'", call("GET", "/me", None, cust)[1]["id"])[0][0] >= 1)

# ---- 8) حلقة تنبيه متكررة لطلب السلة بنفس مفاتيح التوصيل + بتقف عند القبول
src = open("cart.py", encoding="utf-8").read()
ok("cart push uses the delivery repeat keys and repeats until accepted", "push_repeat_secs" in src and "_push_new(oid)" in src and '_push_stop(oid)' in src)
ok("cart page maps the pharmacy stop to the rx-stops endpoint", "'rx-stops'" in open("static/js/courier.js", encoding="utf-8").read())
# ---- 9) رفض طلب السلة من الصفحة: نفس منطق التوصيل — تسجيل rejected وبس، من غير أي تغيير في الطلب
call("POST", "/admin/shops-settings", {"enabled": True}, at)
assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
stc, co4 = call("POST", "/cart/checkout", {"dropoff_text": "عنوان رابع", "request_key": "rk-web4"}, cust); assert stc == 201, co4
OID4 = co4["id"]
r = ui(cr, [{"snap": "av"}])
ok("reject button sits next to accept in the cart card", ("crej(%d)" % OID4) in r["av"] and ("cacc(%d)" % OID4) in r["av"])
r = ui(cr, [{"call": "crej", "args": [OID4], "snap": "rej"}])
ok("rejected cart order disappears from the courier's available list", ("طلب سلة #%d" % OID4) not in r["rej"] and [o["id"] for o in call("GET", "/cart/courier/available", None, cr)[1]] != [OID4])
ok("reject changes nothing in the order itself", sql("SELECT status,courier_id,fare_status FROM cart_orders WHERE id=?", OID4)[0] == ("searching", None, "none"))
ok("reject is recorded on cart_offers only", sql("SELECT status FROM cart_offers WHERE cart_order_id=? AND courier_id=?", OID4, cr_id)[0][0] == "rejected")
ok("rejecting an order that is no longer searching is refused", call("POST", "/cart/courier/%d/reject" % OID, None, cr)[0] == 409)
print("DONE")
