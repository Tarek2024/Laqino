import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""رسالة أجرة التوصيل في checkout السلة (cart.py): لما المنطقة مفيهاش أجرة متعرّفة، الرد لازم يقول إنها
إعداد إداري (كود REGION_FEE_MISSING) مش «الدليفري غير متاح»، والطلب ما بيتعملش والسلة تفضل زي ما هي.
ولما الأجرة تتحدد، نفس الطلب يعدي عادي — يعني مفيش سلوك تاني اتغير."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
sql("DELETE FROM region_fees WHERE region_id IN (?, 3)", Z2)  # المنطقة مفعّلة بس مفيش أجرة متعرّفة (ولا في الأب)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)
ct, cuid = user("01090000003")
c1, u1 = user("01090000005")
apply_docs(call, c1); call("POST", "/admin/couriers/%d/review" % u1, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF0005"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, c1)
st, suid = user("01090000001")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأجرة", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف الأجرة", "price": 20}, st)[1]["id"]
ok("إضافة الصنف للسلة", call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, ct)[0] == 200)
orders_before = sql("SELECT COUNT(*) FROM cart_orders")[0][0]

# ---- 1) منطقة مفعّلة بلا أجرة: رسالة إعداد إداري + كود مميز، والطلب ما بيتعملش
s, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-fee-1"}, ct)
msg = (r or {}).get("error") or ""
ok("الرد 400 (%s)" % s, s == 400)
ok("كود REGION_FEE_MISSING (%s)" % (r or {}).get("code"), (r or {}).get("code") == "REGION_FEE_MISSING")
ok("الرسالة بتقول أجرة توصيل متعرّفة مش «غير متاح»", ("أجرة" in msg) and ("غير متاح" not in msg))
ok("الرسالة بتقول إنها إعداد إداري", "إداري" in msg)
ok("الرسالة مش بتوعد بإعادة المحاولة (الحالة مش مؤقتة)", "جرّب" not in msg and "بعد شوية" not in msg)
ok("مفيش طلب اتcreated", sql("SELECT COUNT(*) FROM cart_orders")[0][0] == orders_before)
cart = call("GET", "/cart", None, ct)[1]
ok("السلة زي ما هي (الصنف لسه فيها)", bool(cart.get("shops")) and int(cart.get("items_total") or 0) == 20)

# ---- 2) بعد تحديد الأجرة: نفس الطلب يعدي عادي (مفيش سلوك تاني اتغير)
ok("تحديد أجرة المنطقة", call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)[0] in (200, 201))
s2, r2 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "rk-fee-2"}, ct)
ok("الطلب اتعمل 201 (%s %s)" % (s2, r2), s2 == 201 and (r2 or {}).get("id"))
ok("الرد الناجح مفيهوش code", "code" not in (r2 or {}))
ok("الطلب محفوظ بأجرته", sql("SELECT COUNT(*) FROM cart_orders WHERE fee=25")[0][0] == 1)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
