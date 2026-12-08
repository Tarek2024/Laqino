import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""طلب دليفري بيفضل status=searching للأبد بعد نافذة البحث (عيب إنتاج: طلب #196 فضل searching ~11.5 ساعة).
السيناريو ده بيثبت إن الطلب بيتلغي بحالة (مش حذف) لما النافذة تخلص ومحدش قبل، وبيتبعت للعميل إشعار واضح،
وإن الحدث بيتسجّل في الـaudit — وإن طلب اتقبل قبل نهاية النافذة ما بيتلمسش خالص."""
import os, sys, json, threading, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]

def sql(q, a=()):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def one(q, a=()):
    r = sql(q, a); return r[0] if r else None
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

NOW = int(time.time())
REGION = 3

def user(phone, name, role="customer"):
    c = sqlite3.connect(DB)
    try:
        cur = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                        (phone, name, "x", "y", role, REGION, NOW))
        c.commit(); return cur.lastrowid
    finally: c.close()

CUST = user("01090000001", "عميل")
CUST2 = user("01090000002", "عميل 2")
COURIER = user("01090000003", "مندوب", "courier")
c = sqlite3.connect(DB)
c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,?,?,1,?)", (COURIER, "approved", REGION, NOW))
c.commit(); c.close()

def new_order(customer_id, status="searching", courier_id=None, age=600):
    """age: قد إيه من بداية البحث (ثانية). created_at و search_started_at الاتنين في الماضي."""
    c = sqlite3.connect(DB)
    try:
        cur = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,courier_id,status,created_at,updated_at,search_started_at) "
                        "VALUES(?,?,?,?,?,?,?,?,?,?,?)",
                        (customer_id, REGION, "صيدلية النور", "شارع الهرم 8", "تفاصيل", 25.0, courier_id, status, NOW - age, NOW - age, NOW - age))
        c.commit(); return cur.lastrowid
    finally: c.close()

_row = one("SELECT value FROM settings WHERE key='search_timeout'")
WIN = int(_row["value"]) if _row else 300
print("search window = %d s" % WIN)

# ---- 1) نافذة خلصت ومحدش قبل -> إلغاء بحالة + إشعار واضح + audit، وبلا حذف
stale = new_order(CUST, age=WIN + 120)
live = new_order(CUST2, age=30)
accepted = new_order(CUST, status="assigned", courier_id=COURIER, age=WIN + 120)

before = one("SELECT COUNT(*) n FROM delivery_orders")["n"]
done = server.expire_stuck_searches()
ok("stale searching order is cancelled (status not searching)", one("SELECT status FROM delivery_orders WHERE id=?", (stale,))["status"] == "cancelled")
ok("order inside its window is untouched", one("SELECT status FROM delivery_orders WHERE id=?", (live,))["status"] == "searching")
ok("order accepted before the window ended is untouched", one("SELECT status FROM delivery_orders WHERE id=?", (accepted,))["status"] == "assigned")
ok("no order was deleted", one("SELECT COUNT(*) n FROM delivery_orders")["n"] == before)
ok("exactly the stale order was reported", [r[0] for r in done] == [stale])
ev = one("SELECT * FROM order_events WHERE order_id=? ORDER BY id DESC", (stale,))
ok("order_events records searching->cancelled by the system (actor NULL)",
   bool(ev) and ev["from_status"] == "searching" and ev["to_status"] == "cancelled" and ev["actor_id"] is None)
n = one("SELECT * FROM notifications WHERE user_id=? AND kind='order.no_courier' AND ref_id=?", (CUST, stale))
ok("customer gets a clear notification that nobody accepted", bool(n) and "محدش قبل" in n["title"] and "تعيد الطلب" in n["body"])
ok("notification links to the customer's orders", bool(n) and n["link"] == "orders" and n["ref_type"] == "order")
ok("audit has order.search_expired for the order", bool(one("SELECT 1 FROM audit_log WHERE action='order.search_expired' AND target=?", (str(stale),))))
row = one("SELECT * FROM delivery_orders WHERE id=?", (stale,))
ok("fare and courier fields are untouched by the cancellation", float(row["fee"]) == 25.0 and row["courier_id"] is None)

# ---- 2) idempotent
server.expire_stuck_searches()
ok("second sweep adds no duplicate notification", one("SELECT COUNT(*) n FROM notifications WHERE user_id=? AND kind='order.no_courier' AND ref_id=?", (CUST, stale))["n"] == 1)
ok("second sweep adds no duplicate audit row", one("SELECT COUNT(*) n FROM audit_log WHERE action='order.search_expired' AND target=?", (str(stale),))["n"] == 1)
ok("second sweep leaves the cancelled order cancelled", one("SELECT status FROM delivery_orders WHERE id=?", (stale,))["status"] == "cancelled")

# ---- 3) النافذة بتيجي من الإعداد search_timeout
sql("INSERT OR REPLACE INTO settings(key,value) VALUES('search_timeout','60')")
short = new_order(CUST2, age=90)
server.expire_stuck_searches()
ok("window comes from the search_timeout setting (90s old > 60s window -> cancelled)", one("SELECT status FROM delivery_orders WHERE id=?", (short,))["status"] == "cancelled")
sql("INSERT OR REPLACE INTO settings(key,value) VALUES('search_timeout',?)", (str(WIN),))

# ---- 4) مسار الحلقة نفسها
sql("INSERT OR REPLACE INTO settings(key,value) VALUES('search_timeout','1')")
sql("INSERT OR REPLACE INTO settings(key,value) VALUES('push_repeat_secs','1')")
loop_order = new_order(CUST2, age=0)
_orig_targets, _orig_push = server.push_targets, server._push_to_users
server.push_targets = lambda cc, oid, **kw: ([COURIER], [COURIER]) if kw.get("split") else [COURIER]  # التوقيع الجديد: split=True بيرجّع (الكل، اللي عندهم جهاز)
server._push_to_users = lambda *a, **k: 0
try:
    server.push_new_order(loop_order)
    deadline = time.time() + 25
    while time.time() < deadline and one("SELECT status FROM delivery_orders WHERE id=?", (loop_order,))["status"] == "searching":
        time.sleep(0.5)
finally:
    server.push_targets, server._push_to_users = _orig_targets, _orig_push
ok("repeat-push loop cancels the order when the window ends (no manual sweep)",
   one("SELECT status FROM delivery_orders WHERE id=?", (loop_order,))["status"] == "cancelled")
ok("loop-path cancellation also notifies the customer",
   bool(one("SELECT 1 FROM notifications WHERE user_id=? AND kind='order.no_courier' AND ref_id=?", (CUST2, loop_order))))
ok("loop-path cancellation is audited", bool(one("SELECT 1 FROM audit_log WHERE action='order.search_expired' AND target=?", (str(loop_order),))))
sql("INSERT OR REPLACE INTO settings(key,value) VALUES('search_timeout',?)", (str(WIN),))

# ---- 5) الـworker الدوري
w_stop = threading.Event()
worker_order = new_order(CUST, age=WIN + 60)
t = threading.Thread(target=server.search_expiry_worker, kwargs={"stop_event": w_stop, "interval": 5}, daemon=True)
t.start()
deadline = time.time() + 20
while time.time() < deadline and one("SELECT status FROM delivery_orders WHERE id=?", (worker_order,))["status"] == "searching":
    time.sleep(0.5)
w_stop.set(); t.join(timeout=6)
ok("periodic worker cancels stale searching orders on its own",
   one("SELECT status FROM delivery_orders WHERE id=?", (worker_order,))["status"] == "cancelled")

print("ALL PASS")
