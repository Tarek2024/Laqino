import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# المهمة 7: تحرير الطلب من مندوب انقطع اتصاله (نبضة قديمة) — قبل الاستلام يرجع للبحث، بعد الاستلام يبقى معه ويُصعَّد مرة واحدة
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
BASE = "http://127.0.0.1:8847"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8847), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
Z1 = Z["فرج الكبرى / الكوم"]
cust, cid = user("01033330001"); ct, cu = user("01033330002")
apply_docs(call, ct); call("POST", f"/admin/couriers/{cu}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "RT7"}, ct)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, ct)
def order(st="assigned"):
    """طلب بإسناد مباشر: هذا الاختبار يخص منطق التحرير لا مسار القبول."""
    c = sqlite3.connect(DB); now = int(time.time())
    cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,fee,commission,created_at,updated_at,search_started_at,status,courier_id,fare_status) VALUES(?,?,?,?,?,?,?,?,?,?,?,'none')", (cid, Z1, "مخبز النور", "شارع المدرسة", 30, 4, now, now, now, st, cu))
    oid = cur.lastrowid; c.commit(); c.close(); return oid
def row(oid): return sql("SELECT status,courier_id,fare_status FROM delivery_orders WHERE id=?", oid)[0]
def sweep_now():
    """نفس مسار الإنتاج: sweep() تُنادى على الطلبات الحقيقية، وهي التي تلتزم (commit) وتُرسل التنبيهات."""
    c = server.db()
    try:
        out = server.release_stale_courier_orders(c, int(time.time()))
        c.commit()
        return out
    finally:
        c.close()

# 1) قبل الاستلام: نبضة قديمة -> الطلب يرجع للبحث بلا مندوب
o1 = order()
ok("accepted order is assigned to him", row(o1)[0] == "assigned" and row(o1)[1] == cu)
sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 3600, cu)
r = sweep_now()
ok("stale courier releases the order back to searching", row(o1)[0] == "searching" and row(o1)[1] is None and row(o1)[2] == "none")
ok("release recorded as an order event", sql("SELECT COUNT(*) FROM order_events WHERE order_id=? AND from_status='assigned' AND to_status='searching'", o1)[0][0] == 1)
ok("release audited", sql("SELECT COUNT(*) FROM audit_log WHERE action='order.stale_release' AND target=?", str(o1))[0][0] == 1)
ok("nothing to release twice", [x for x in sweep_now() if x[0] == o1] == [])

# 2) بعد الاستلام: البضاعة في يده -> يبقى الإسناد ويُصعَّد مرة واحدة فقط
o2 = order("picked_up")
sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 3600, cu)
r2 = sweep_now()
ok("picked-up order keeps its courier (goods are with him)", row(o2)[0] == "picked_up" and row(o2)[1] == cu)
ok("escalation recorded once", [x for x in r2 if x[0] == o2][0][1] == "escalated")
sweep_now(); sweep_now()
ok("no repeat escalation for the same status", sql("SELECT COUNT(*) FROM order_events WHERE order_id=? AND to_status='stale_escalated'", o2)[0][0] == 1)

# 3) نبضة حديثة: لا شيء يتغيّر
o3 = order(); sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()), cu)
ok("fresh heartbeat leaves the order alone", [x for x in sweep_now() if x[0] == o3] == [] and row(o3)[0] == "assigned")

# 4) الحد قابل للضبط: stale_release_minutes=0 يطفي الميزة
sql("INSERT INTO settings(key,value) VALUES('stale_release_minutes','0') ON CONFLICT(key) DO UPDATE SET value='0'")
sql("UPDATE couriers SET last_seen=? WHERE user_id=?", int(time.time()) - 3600, cu)
ok("0 disables the release", [x for x in sweep_now() if x[0] == o3] == [] and row(o3)[0] == "assigned")
print("ALL TASK7 TESTS PASSED")
