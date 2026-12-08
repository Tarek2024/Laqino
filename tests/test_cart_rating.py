import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# تقييم طلبات السلة (قرار المالك 6:18م): نفس تقييم الطلب العادي — بعد التسليم فقط، مرة واحدة، 1..5، ويظهر في
# بيانات الطلب (rated/courier_id/grand_total) وفي إحصاءات المندوب وقائمة تقييماته وبروفايله.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"; os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 9002; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except Exception: return e.code, {}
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
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at); call("POST", "/admin/cart", {"enabled": True}, at)
cust, cid = user("01098000003"); other, oid_ = user("01098000004")
st, uid1 = user("01098000001"); sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم التقييم", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", f"/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", f"/owner/shops/%d/open" % sid, {}, st)
item = call("POST", f"/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
ct, cu = user("01098000009"); apply_docs(call, ct); call("POST", f"/admin/couriers/{cu}/review", {"status": "approved"}, at)
sql("INSERT INTO wallet_entries(user_id,kind,amount,ref_type,ref_id,created_at) VALUES(?,?,?,?,?,?)", cu, "topup", 300, "test", 1, int(time.time()))
call("POST", "/courier/online", {"online": True}, ct)
def new_order(rk):
    assert call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200
    st_, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": rk}, cust)
    assert st_ == 201, co
    return co
def run_to(oid, code, stop_at="completed"):
    assert call("POST", f"/cart/courier/{oid}/accept", None, ct)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/fare", {"fee": 40}, ct)[0] == 200
    assert call("POST", f"/cart/orders/{oid}/fare/approve", {"fee": 40}, cust)[0] == 200
    ST = sql("SELECT id FROM cart_stops WHERE cart_order_id=? ORDER BY seq", oid)[0][0]
    assert call("POST", f"/cart/courier/{oid}/stops/{ST}/picked", {}, ct)[0] == 200
    if stop_at == "picked": return
    assert call("POST", f"/cart/courier/{oid}/advance", {"to": "heading_customer"}, ct)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/advance", {"to": "arrived"}, ct)[0] == 200
    assert call("POST", f"/cart/courier/{oid}/handover", {"code": code}, ct)[0] == 200

# ---- 1) قبل التسليم: مفيش تقييم
co = new_order("rt-1"); oid = co["id"]; run_to(oid, co["delivery_code"], stop_at="picked")
ok("rating before delivery: 404", call("POST", f"/cart/orders/{oid}/rate", {"stars": 5}, cust)[0] == 404)
v = call("GET", f"/cart/orders/{oid}", None, cust)[1]
ok("in-progress order: rated false + courier_id + grand_total", v["rated"] is False and v["courier_id"] == cu and v["grand_total"] == round(v["items_total"] + v["fee"], 2))
ok("a stranger cannot rate someone else's order", call("POST", f"/cart/orders/{oid}/rate", {"stars": 5}, other)[0] in (404, 403))

# ---- 2) بعد التسليم: قواعد التقييم زي الطلب العادي
ok("heading then arrived", call("POST", f"/cart/courier/{oid}/advance", {"to": "heading_customer"}, ct)[0] == 200 and call("POST", f"/cart/courier/{oid}/advance", {"to": "arrived"}, ct)[0] == 200)
ok("delivered", call("POST", f"/cart/courier/{oid}/handover", {"code": co["delivery_code"]}, ct)[0] == 200)
ok("stars 0 refused", call("POST", f"/cart/orders/{oid}/rate", {"stars": 0}, cust)[0] == 400)
ok("stars 6 refused", call("POST", f"/cart/orders/{oid}/rate", {"stars": 6}, cust)[0] == 400)
ok("stars 'x' refused", call("POST", f"/cart/orders/{oid}/rate", {"stars": "x"}, cust)[0] == 400)
ok("stars true refused (not a number)", call("POST", f"/cart/orders/{oid}/rate", {"stars": True}, cust)[0] == 400)
ok("missing stars refused", call("POST", f"/cart/orders/{oid}/rate", {}, cust)[0] == 400)
s, r = call("POST", f"/cart/orders/{oid}/rate", {"stars": 5, "comment": "سريع ومحترم"}, cust)
ok("rating saved: 201", s == 201 and r.get("ok") is True)
ok("duplicate rating: 409", call("POST", f"/cart/orders/{oid}/rate", {"stars": 4}, cust)[0] == 409)
ok("row stored once with the comment trimmed to 300 max", sql("SELECT stars,comment FROM cart_ratings WHERE cart_order_id=?", oid) == [(5, "سريع ومحترم")])
ok("order view now shows rated true", call("GET", f"/cart/orders/{oid}", None, cust)[1]["rated"] is True)
ok("order list also shows rated", [o["rated"] for o in call("GET", "/cart/orders", None, cust)[1] if o["id"] == oid] == [True])
ok("rating event recorded", sql("SELECT COUNT(*) FROM cart_events WHERE cart_order_id=? AND event='rated'", oid)[0][0] == 1)
ok("courier notified in-app", sql("SELECT COUNT(*) FROM notifications WHERE user_id=? AND kind='cart.rated'", cu)[0][0] == 1)

# ---- 3) المندوب: الإحصاءات والتقييمات والبروفايل تشمل طلبات السلة
stt = call("GET", "/courier/stats", None, ct)[1]
ok("stats: one completed cart order counted", stt["completed"] == 1 and stt["accepted"] == 1)
ok("stats: cart rating counted (avg 5, count 1)", stt["rating_avg"] == 5.0 and stt["rating_count"] == 1)
rl = call("GET", "/courier/ratings", None, ct)[1]
ok("ratings list: one cart row with kind=cart", len(rl) == 1 and rl[0]["kind"] == "cart" and rl[0]["stars"] == 5)
ok("ratings list still hides the customer identity", "customer" not in json.dumps(rl))
pr = call("GET", f"/couriers/{cu}/profile", None, cust)
ok("profile opens for the customer of a cart order", pr[0] == 200)
pr = pr[1]
ok("profile: rating avg/count include the cart rating", pr["rating_avg"] == 5.0 and pr["rating_count"] == 1 and pr["completed"] == 1)
ok("profile: the cart comment is listed", len(pr["comments"]) == 1 and pr["comments"][0]["comment"] == "سريع ومحترم")

# ---- 4) طلب عادي بعد كده: الحساب بيجمع الاتنين
co2 = new_order("rt-2"); oid2 = co2["id"]; run_to(oid2, co2["delivery_code"])
ok("second cart order delivered", sql("SELECT status FROM cart_orders WHERE id=?", oid2)[0][0] == "completed")
ok("rating without a comment is allowed", call("POST", f"/cart/orders/{oid2}/rate", {"stars": 3}, cust)[0] == 201)
stt = call("GET", "/courier/stats", None, ct)[1]
ok("stats: two ratings now (avg 4.0)", stt["rating_count"] == 2 and stt["rating_avg"] == 4.0 and stt["completed"] == 2)
rl2 = call("GET", "/courier/ratings", None, ct)[1]
ok("ratings list: two rows, both cart", len(rl2) == 2 and sorted(r["stars"] for r in rl2) == [3, 5] and {r["kind"] for r in rl2} == {"cart"})
print("ALL CART RATING TESTS PASSED")
