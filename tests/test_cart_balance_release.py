import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""(بند ٤ من عيوب A-to-Z — نسخة طلبات السلة): مندوب اترفض لأن رصيده قليل مايتقفلش عليه الطلب للأبد.
نفس عيب مسار التوصيل العادي، في cart.py: لما أول أجرة تترفض بسبب الرصيد، الكود كان بيسجل rejected في
cart_offers، والقايمة بتستبعده للأبد. بعد الإصلاح: الطلب يتحرر، مفيش صف rejected، والحدث يفضل في audit،
وأول ما يشحن الرصيد الطلب يرجع يظهر له ويقدر يقبله ويبعت أجرته."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_TEST_PRESENCE"] = "1"
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8991; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + ((" :: " + str(note)) if note and not c else ""), flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": 3}, t)
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 10}, at)  # بلا أجرة = عمولة 0 فالقبول يعدي
cust, cid = user("01093000033")
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st, _su = user("01093000031")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم تحرير الرصيد", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "وجبة", "price": 100}, st)[1]["id"]
call("POST", "/admin/cart", {"enabled": True}, at)

CT, ci = user("01094000001")
apply_docs(call, CT); call("POST", "/admin/couriers/%d/review" % ci, {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, CT)
# رصيد صغير يغطي عمولة أجرة المنطقة (25 ج × 10% = 2.5) عشان القبول يعدي، لكنه ما يغطيش أجرة عالية
# (200 ج × 10% = 20) — ده بالظبط اللي بيوصل لمسار «أول أجرة مرفوضة للرصيد».
call("POST", "/courier/topups", {"amount": 5, "transfer_ref": "REFCART0"}, CT)
_tp0 = [x for x in call("GET", "/admin/topups", None, at)[1] if x.get("amount") == 5][0]
call("POST", "/admin/topups/%d/review" % _tp0["id"], {"status": "approved"}, at)
ok("رصيد المندوب 5 ج", sql("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id=?", ci)[0][0] == 5)

ok("إضافة صنف للسلة", call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, cust)[0] == 200)
s, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "BALREL1"}, cust)
ok("الطلب اتعمل", s == 201, (s, co))
oid = co["id"]
def avail(): return [x["id"] for x in (call("GET", "/cart/courier/available", None, CT)[1] or [])]
ok("الطلب ظاهر للمندوب", oid in avail())
s, _ = call("POST", "/cart/courier/%d/accept" % oid, {}, CT); ok("القبول نجح", s == 200, s)
s, r = call("POST", "/cart/courier/%d/fare" % oid, {"fee": 200}, CT)  # عمولة 20 ج والرصيد 5
ok("الأجرة اترفضت 402 بسبب الرصيد", s == 402, (s, r))
stt = sql("SELECT status,courier_id,fare_status FROM cart_orders WHERE id=?", oid)[0]
ok("الطلب رجع searching ومش مسند", stt[0] == "searching" and stt[1] is None, stt)
ok("مفيش صف rejected للمندوب على طلب السلة (ده اللي كان بيقفله للأبد)",
   sql("SELECT COUNT(*) FROM cart_offers WHERE cart_order_id=? AND courier_id=? AND status='rejected'", oid, ci)[0][0] == 0)
ok("الحدث لسه متسجل في audit_log", sql("SELECT COUNT(*) FROM audit_log WHERE action='cart.fare_refused_balance' AND target=?", str(oid))[0][0] >= 1)

call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFCART1"}, CT)
tp = [x for x in call("GET", "/admin/topups", None, at)[1] if x.get("amount") == 300][0]
ok("اعتماد الشحن 200", call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)[0] == 200)
ok("بعد الشحن الطلب ظهر له تاني", oid in avail())
s, _ = call("POST", "/cart/courier/%d/accept" % oid, {}, CT); ok("وبيقدر يقبله تاني", s == 200, s)
s, r = call("POST", "/cart/courier/%d/fare" % oid, {"fee": 200}, CT); ok("وبيقدر يبعت أجرته بعد الشحن", s == 200, (s, r))
print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
