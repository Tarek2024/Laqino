import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# Courier accept rules are enforced on the server, with distinct reasons: receiving switch off, stale connection, insufficient balance. No money/fee change.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_TEST_PRESENCE"] = "1"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
assert server.PRESENCE_ENFORCED is True
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8871), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:8871"; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 5}, at)
def mk(ph, topup):
    t = user(ph); i = call("GET", "/me", None, t)[1]["id"]; apply_docs(call, t); call("POST", f"/admin/couriers/{i}/review", {"status": "approved"}, at)
    if topup:
        call("POST", "/courier/topups", {"amount": topup, "transfer_ref": "R" + ph}, t)
        call("POST", f"/admin/topups/{[x for x in call('GET', '/admin/topups', None, at)[1] if x['transfer_ref'] == 'R' + ph][0]['id']}/review", {"status": "approved"}, at)
    return t, i
cust = user("01077777777")
A, ai = mk("01011111111", 100)   # funded
Z, zi = mk("01033333333", 0)     # no balance
for t in (A, Z): call("POST", "/courier/heartbeat", {"resume": True}, t)
oid = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "aaa", "dropoff_text": "bbb"}, cust)[1]["id"]
# switch closed (is_available=0)
call("POST", "/courier/online", {"online": False}, A)
code, body = call("POST", f"/courier/orders/{oid}/accept", {}, A)
ok("1. receiving switch off: accept -> 403 with the 'receiving paused' message", code == 403 and body["error"] == "استقبال الطلبات متوقف، فعّله الأول")
ok("1b. nothing assigned", q("SELECT status,courier_id FROM delivery_orders WHERE id=?", oid)[0] == ("searching", None))
ok("2. closed courier gets no offers (default shape stays [])", call("GET", "/courier/available", None, A) == (200, []))
c2, b2 = call("GET", "/courier/available?why=1", None, A)
ok("2b. ?why=1 returns the reason instead of a silent []", c2 == 200 and b2 == {"items": [], "reason": "receiving_off", "message": "استقبال الطلبات متوقف، فعّله الأول"})
ok("2c. closed courier is not a push target and has nothing pending", server.push_pending(server.db(), ai) == 0)
# stale heartbeat, switch on
call("POST", "/courier/online", {"online": True}, A); q("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 3600, ai)
code, body = call("POST", f"/courier/orders/{oid}/accept", {}, A)
ok("3. switch on but stale heartbeat: accept -> 403 with the 'connection lost' message", code == 403 and body["error"] == "الاتصال انقطع، افتح اللوحة")
# قرار المالك (7 ديسمبر 2026 — مرجعه cart.py:827-833): النبضة مؤشر للوحة الإدارة مش بوابة استقبال، فالمندوب المتاح
# بااتصال قديم بياخد العرض. قبل القرار كان السطر ده بيشترط {"items": [], "reason": "connection_lost"}. القبول لسه 403 (تست 3 فوق).
b3 = call("GET", "/courier/available?why=1", None, A)[1]
ok("3b. owner decision 7/12: stale heartbeat no longer hides the offer from a funded receiving courier (accept still 403 above)", oid in [x["id"] for x in b3])
# balance
code, body = call("POST", f"/courier/orders/{oid}/accept", {}, Z)
ok("4. online courier with no balance: accept -> 402 and nothing assigned", code == 402 and q("SELECT courier_id FROM delivery_orders WHERE id=?", oid)[0][0] is None)
ok("4b. unfunded courier gets no offer for the order", oid not in [x["id"] for x in call("GET", "/courier/available", None, Z)[1]])
# control: funded + connected + switch on still accepts, commission unchanged
call("POST", "/courier/heartbeat", {"resume": True}, A)
code, body = call("POST", f"/courier/orders/{oid}/accept", {}, A)
ok("5. funded, connected, switch on: accept still 200 (no regression)", code == 200 and q("SELECT courier_id,commission FROM delivery_orders WHERE id=?", oid)[0] == (ai, 5.0))
print("ALL OK")
