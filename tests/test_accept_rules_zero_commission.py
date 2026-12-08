import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# تحقق تجريبي (مؤقت) من قواعد قبول الطلب الثلاثة كما وصفها المالك:
#  1) زرار الاستقبال مقفول = مفيش طلب (حتى لو الرصيد كافي)
#  2) الرصيد لازم يغطي العمولة (نسبة أو رقم)
#  3) العمولة = صفر = الطلب يوصل حتى لو الرصيد صفر
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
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
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at)

def courier(ph):
    t = user(ph); i = call("GET", "/me", None, t)[1]["id"]
    apply_docs(call, t); call("POST", "/admin/couriers/%d/review" % i, {"status": "approved"}, at)
    call("POST", "/courier/heartbeat", {"resume": True}, t)
    return t, i

cust = user("01077770000")
C0, c0 = courier("01011110000")          # رصيد صفر
C1, c1 = courier("01022220000")          # رصيد صفر، استقبال مقفول
call("POST", "/courier/online", {"online": False}, C1); call("POST", "/courier/heartbeat", {"resume": True}, C1)
ok("رصيد المندوبين صفر فعلًا", sql("SELECT COALESCE(SUM(amount),0) FROM wallet_entries WHERE user_id IN (?,?)", c0, c1)[0][0] == 0)

def order(region=3):
    return call("POST", "/delivery/orders", {"region_id": region, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]

def avail(t): return [x["id"] for x in call("GET", "/courier/available", None, t)[1]]

# ---- 1) عمولة ثابتة = صفر: الطلب يوصل ويُقبل برصيد صفر
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 0}, at)
o1 = order()
ok("ثابتة 0: الطلب ظاهر للمندوب اللي رصيده صفر", o1 in avail(C0))
s, r = call("POST", "/courier/orders/%d/accept" % o1, {}, C0)
ok("ثابتة 0: القبول نجح 200 (%s %s)" % (s, r), s == 200)
ok("ثابتة 0: العمولة المسجلة على الطلب = 0", sql("SELECT commission FROM delivery_orders WHERE id=?", o1)[0][0] == 0)

# ---- 2) عمولة ثابتة = 40: رصيد صفر = مفيش عرض ولا قبول
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 40}, at)
o2 = order()
ok("ثابتة 40: مش ظاهر للمندوب برصيد صفر", o2 not in avail(C0))
ok("ثابتة 40: القبول 402", call("POST", "/courier/orders/%d/accept" % o2, {}, C0)[0] == 402)

# ---- 3) نسبة 10% وبلا أجرة معروضة: العمولة 0 فالقبول يعدي برصيد صفر
call("POST", "/admin/settings", {"commission_type": "percent", "commission_value": 10}, at)
o3 = order()
ok("نسبة 10%% وبلا أجرة: ظاهر للمندوب برصيد صفر", o3 in avail(C0))
ok("نسبة 10%% وبلا أجرة: القبول 200", call("POST", "/courier/orders/%d/accept" % o3, {}, C0)[0] == 200)

# ---- 4) زرار الاستقبال مقفول: مفيش عرض ولا قبول مهما كان الرصيد/العمولة
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 0}, at)
o4 = order()
ok("استقبال مقفول + عمولة 0: مفيش عرض", o4 not in avail(C1))
s4, r4 = call("POST", "/courier/orders/%d/accept" % o4, {}, C1)
ok("استقبال مقفول: القبول 403 (%s %s)" % (s4, (r4 or {}).get("error")), s4 == 403 and "استقبال الطلبات متوقف" in ((r4 or {}).get("error") or ""))
ok("استقبال مقفول: الطلب لسه searching", sql("SELECT status FROM delivery_orders WHERE id=?", o4)[0][0] == "searching")
print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
