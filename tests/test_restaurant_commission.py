import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# Restaurant delivery commission (fixed|percent, default unset = general commission), snapshotted on the order; fixed gates accept, percent gates the fare proposal; a refused first fare releases the order.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_TEST_PRESENCE"] = "1"; os.environ["LAQINO_PUSH_ALLOW_ANY"] = "1"
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
assert server.PRESENCE_ENFORCED is True
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8872), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8872"; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 30}, at)
def gen(t, v): assert call("POST", "/admin/settings", {"commission_type": t, "commission_value": v}, at)[0] == 200
gen("fixed", 0)
cust, cid = user("01092000001"); _n = [10]
_c=__import__("sqlite3").connect(os.environ["LAQINO_DB"]); _c.execute("UPDATE users SET region_id=? WHERE phone=?",(Z2,"01092000001")); _c.commit(); _c.close()  # عقد 8 ديسمبر: منطقة الحساب هي الحاكم
def mk(bal):
    _n[0] += 1; t, u = user("010920000%02d" % _n[0]); apply_docs(call, t); call("POST", f"/admin/couriers/{u}/review", {"status": "approved"}, at)
    if bal:
        call("POST", "/courier/topups", {"amount": bal, "transfer_ref": "REF%04d" % u}, t)
        for tp in call("GET", "/admin/topups", None, at)[1]:
            if tp["transfer_ref"] == "REF%04d" % u: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
    call("POST", "/courier/push/subscribe", {"endpoint": f"http://127.0.0.1:1/c{u}"}, t); call("POST", "/courier/online", {"online": True}, t); return t, u
call("POST", "/admin/shops-settings", {"enabled": True}, at); call("POST", "/admin/shop-delivery", {"enabled": True}, at)
def shop(type_id, ph):
    st, _ = user(ph); sid = call("POST", "/shops/apply", {"type_id": type_id, "name_ar": "m" + ph[-2:], "address": "شارع", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
    item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]; return sid, item
slug = {r[0]: r[1] for r in q("SELECT id,slug FROM shop_types")}; assert slug[1] == "restaurants" and slug[2] != "restaurants"
RS, RI = shop(1, "01092100001"); OS, OI = shop(2, "01092100002")
_k = [0]
def order(sid, item):
    _k[0] += 1; s_, r_ = call("POST", f"/shops/{sid}/order", {"items": [{"item_id": item, "qty": 1}], "dropoff_text": "عمارة 5", "request_key": "k%d" % _k[0]}, cust); assert s_ == 201, r_; return r_["id"]
row = lambda oid: q("SELECT status,courier_id,fee,commission,comm_type,comm_value,fare_status FROM delivery_orders WHERE id=?", oid)[0]
def tg(oid): c = server.db(); r = server.push_targets(c, oid); c.close(); return r
def av(t): return [x["id"] for x in call("GET", "/courier/available", None, t)[1]]
def cancel(oid): q("UPDATE delivery_orders SET status='cancelled' WHERE id=?", oid)
# admin settings validation
bad = lambda b: call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0, **b}, at)[0]
ok("0. unset by default: GET shows None/None", call("GET", "/admin/shop-delivery", None, at)[1].get("restaurant_commission_type") is None)
ok("0b. validation: bad type 400, percent>100 400, negative 400, non-numeric 400", bad({"restaurant_commission_type": "x", "restaurant_commission_value": 1}) == 400 and bad({"restaurant_commission_type": "percent", "restaurant_commission_value": 101}) == 400 and bad({"restaurant_commission_type": "fixed", "restaurant_commission_value": -1}) == 400 and bad({"restaurant_commission_type": "fixed", "restaurant_commission_value": "abc"}) == 400)
# 1) unset -> restaurants carry 0 (owner decision); zero-balance courier can still accept zero-commission orders
Z0, z0 = mk(0); o = order(RS, RI)
ok("1. unset + general 0: order commission 0, zero-balance courier gets it and accepts (nothing changed)", row(o)[3] == 0 and z0 in tg(o) and call("POST", f"/courier/orders/{o}/accept", {}, Z0)[0] == 200); cancel(o)
gen("fixed", 4); o = order(RS, RI); ok("1b. unset + general fixed 4: restaurant order carries 0 (fixed, 0), NOT the general commission; zero-balance courier can accept", row(o)[3:6] == (0.0, "fixed", 0.0) and call("POST", f"/courier/orders/{o}/accept", {}, mk(0)[0])[0] == 200)
o_ns = order(OS, OI); ok("1c. non-restaurant shop still gets the general commission (4, fixed)", row(o_ns)[3:6] == (4.0, "fixed", 4.0)); cancel(o_ns); cancel(o); gen("fixed", 0)
# 2) fixed 5 restaurant
ok("2. save fixed 5", call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0, "restaurant_commission_type": "fixed", "restaurant_commission_value": 5}, at)[0] == 200)
C2, c2 = mk(2); C10, c10 = mk(10); o = order(RS, RI)
ok("2a. fixed 5: snapshot commission=5, comm_type=fixed, comm_value=5", row(o)[3:6] == (5.0, "fixed", 5.0))
ok("2b. courier with 2 is not a push target, sees no offer, accept -> 402, nothing assigned", c2 not in tg(o) and c10 in tg(o) and o not in av(C2) and o in av(C10) and call("POST", f"/courier/orders/{o}/accept", {}, C2)[0] == 402 and row(o)[:2] == ("searching", None))
# snapshot survives a settings change (restaurant + general)
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0, "restaurant_commission_type": "fixed", "restaurant_commission_value": 9}, at); gen("percent", 50)
ok("2c. snapshot survives later settings change: still commission 5 / fixed 5", row(o)[3:6] == (5.0, "fixed", 5.0))
ok("2d. courier with 10 accepts (200), hold = 5 (free 5), order commission still 5", call("POST", f"/courier/orders/{o}/accept", {}, C10)[0] == 200 and row(o)[3] == 5.0 and server.wallet_free(server.db(), c10)[1] == 5.0)
cancel(o); gen("fixed", 0)
# non-restaurant shop is untouched by the restaurant setting
o = order(OS, OI); gen("fixed", 4); o_g = order(OS, OI); ok("2e. non-restaurant shop ignores the restaurant setting (9 fixed) and uses the general (4)", row(o_g)[3:6] == (4.0, "fixed", 4.0)); cancel(o_g); cancel(o); gen("fixed", 0)
# 3) percent 10 restaurant: accept not blocked (fare unknown), fare proposal is
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0, "restaurant_commission_type": "percent", "restaurant_commission_value": 10}, at)
C2b, c2b = mk(2); C10b, c10b = mk(10); o = order(RS, RI)
ok("3a. percent 10: snapshot percent/10, commission 0 until a fare exists", row(o)[3:6] == (0.0, "percent", 10.0))
ok("3b. courier with 2 can accept (fare unknown)", call("POST", f"/courier/orders/{o}/accept", {}, C2b)[0] == 200)
s_, b_ = call("POST", f"/courier/orders/{o}/fare", {"fee": 30}, C2b)
ok("3c. his fare 30 -> commission 3 > free 2: 402 with plain message, released flag", s_ == 402 and b_.get("released") is True and "تحرير" in b_["error"] and "3" in b_["error"])
ok("3d. order back to searching, no courier, no fare, fare_status none", row(o)[:2] == ("searching", None) and row(o)[6] == "none" and row(o)[2] == 0)
ok("3e. not re-offered to him (offer rejected), still offered to the funded one", o not in av(C2b) and o in av(C10b) and call("POST", f"/courier/orders/{o}/accept", {}, C2b)[0] == 409)
ok("3f. funded courier (10) accepts and proposes 30 -> 200, commission 3, hold 3", call("POST", f"/courier/orders/{o}/accept", {}, C10b)[0] == 200 and call("POST", f"/courier/orders/{o}/fare", {"fee": 30}, C10b) == (200, {"fee": 30.0, "fare_status": "proposed"}) and row(o)[3] == 3.0 and server.wallet_free(server.db(), c10b)[1] == 7.0)
# 4) raise refused when a fare is already proposed: fare stays, order stays assigned
C8, c8 = mk(8); o = order(RS, RI); call("POST", f"/courier/orders/{o}/accept", {}, C8); call("POST", f"/courier/orders/{o}/fare", {"fee": 30}, C8)
s_, b_ = call("POST", f"/courier/orders/{o}/fare", {"fee": 100}, C8)
ok("4. proposed fare 30 (commission 3), raise to 100 (10) with balance 8 -> 402, fare stays 30, still assigned to him", s_ == 402 and row(o)[:2] == ("assigned", c8) and row(o)[2:4] == (30.0, 3.0) and row(o)[6] == "proposed" and "released" not in b_)
ok("4b. lowering is accepted (30 -> 20: commission 2)", call("POST", f"/courier/orders/{o}/fare", {"fee": 20}, C8)[0] == 200 and row(o)[2:4] == (20.0, 2.0))
# 5) admin orders view shows the snapshot; clearing returns to the general commission
ao = [x for x in call("GET", "/admin/orders", None, at)[1] if x["id"] == o][0]
ok("5. admin orders view carries commission + comm_type/comm_value + origin_type", ao["commission"] == 2.0 and ao["comm_type"] == "percent" and ao["comm_value"] == 10.0 and ao["origin_type"] == "shop_order")
call("POST", "/admin/shop-delivery", {"enabled": True, "commission": 0, "restaurant_commission_type": "", "restaurant_commission_value": ""}, at)
ok("5b. clearing the setting returns to unset (restaurants then carry 0)", call("GET", "/admin/shop-delivery", None, at)[1].get("restaurant_commission_type") is None)
print("ALL OK")
