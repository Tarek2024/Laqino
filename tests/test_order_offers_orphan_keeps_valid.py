import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""P0 من المراجعة العدائية (8 ديسمبر 2026) — ترحيل order_offers وصف عرض مندوب يتيم:
قبل الإصلاح كان INSERT..SELECT كل-أو-لا-شيء: صف يتيم واحد كان بيسيب الجدول **فاضي** وكل الصفوف
(الصحيحة كمان) مركونة في order_offers_legacy. المطلوب: بعد الإقلاع order_offers فيها الصفوف السليمة.
"""
import os, sys, tempfile, time, sqlite3

DB = tempfile.mktemp(prefix="laqino-oo-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-oo-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
server.init("01000000000", "AdminPass123")
now = int(time.time())
F = []


def ok(n, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + n + ("" if cond else " :: " + str(extra)), flush=True)
    if not cond:
        F.append(n)


OLD_DDL = ("CREATE TABLE order_offers(order_id INTEGER NOT NULL REFERENCES delivery_orders(id), courier_id INTEGER NOT NULL REFERENCES users(id), "
           "status TEXT NOT NULL DEFAULT 'offered' CHECK(status IN('offered','rejected','expired','accepted','lost')), offered_at INTEGER NOT NULL, "
           "responded_at INTEGER, rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id))")

c = server.db()
region = c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()[0]


def add_user(phone, name, role):
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                     (phone, name, "x", "ab" * 8, role, region, now)).lastrowid


cust = add_user("01088000101", "عميل", "customer")
cour = add_user("01088000102", "مندوب", "courier")
O1 = c.execute("INSERT INTO delivery_orders(customer_id,region_id,pickup_text,dropoff_text,details,fee,status,commission,created_at,updated_at)"
               " VALUES(?,?,?,?,?,?, 'searching',0,?,?)", (cust, region, "من", "إلى", "ط", 20.0, now, now)).lastrowid
c.commit()
c.close()

# ---- قاعدة إنتاج على الشكل القديم: CHECK قديم + صف عرض سليم + صف يتيم ----
c = sqlite3.connect(DB)
c.execute("DROP TABLE order_offers")
c.execute(OLD_DDL)
c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at,rounds) VALUES(?,?,'offered',?,NULL,2)",
          (O1, cour, now))
c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at,responded_at,rounds) VALUES(999001,999002,'offered',?,NULL,1)",
          (now,))
c.commit()
c.close()

# ---- الإقلاع ----
try:
    server.init("01000000000", "AdminPass123")
    err = None
except Exception as e:  # noqa: BLE001
    err = e
ok("1. الإقلاع كمّل رغم صف عرض المندوب اليتيم (%r)" % (err,), err is None)
cc = sqlite3.connect(DB)
sql = cc.execute("SELECT sql FROM sqlite_master WHERE name='order_offers'").fetchone()[0]
ok("2. الـCHECK الجديد اتطبق (admin_pulled)", "admin_pulled" in sql)
row = cc.execute("SELECT status,rounds FROM order_offers WHERE order_id=? AND courier_id=?", (O1, cour)).fetchone()
ok("3. الصف السليم موجود في order_offers بعد الإقلاع (status/rounds زي ما هو)", row == ("offered", 2), row)
ok("4. الصف اليتيم اتحفظ زي ما هو",
   cc.execute("SELECT COUNT(*) FROM order_offers WHERE order_id=999001 AND courier_id=999002").fetchone()[0] == 1)
ok("5. عدد صفوف order_offers = 2 (مفيش صف مركون بره الجدول)", cc.execute("SELECT COUNT(*) FROM order_offers").fetchone()[0] == 2)
ok("6. مفيش order_offers_legacy فاضل",
   not cc.execute("SELECT 1 FROM sqlite_master WHERE name='order_offers_legacy'").fetchone())
cc.close()

# ---- الصف اليتيم المحفوظ بيتسجّل في سجل الأدمن بدل ما يفضل صامت ----
cc = sqlite3.connect(DB)
warn = cc.execute("SELECT message FROM error_log WHERE code='REBUILD_ORPHAN'").fetchall()
cc.close()
ok("6ب. التحذير وصل لسجل الأدمن (REBUILD_ORPHAN لـorder_offers)", any("order_offers" in m[0] for m in warn), warn)

# ---- التطبيق نفسه بيشوف العرض: مسار عروض المندوب (اللي كان بيقرا جدول فاضي) ----
cc = server.db()
try:
    seen = cc.execute("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", (O1, cour)).fetchone()
finally:
    cc.close()
ok("7. استعلام التطبيق على العرض بيرجع الصف (مش جدول فاضي)", tuple(seen or ()) == ("offered",), seen)

# ---- تشغيل تاني: مفيش تغيير ولا فقدان ----
server.init("01000000000", "AdminPass123")
cc = sqlite3.connect(DB)
ok("8. الإقلاع التاني بلا تغيير (لسه صفين والصف السليم مكانه)",
   cc.execute("SELECT COUNT(*) FROM order_offers").fetchone()[0] == 2
   and cc.execute("SELECT status FROM order_offers WHERE order_id=? AND courier_id=?", (O1, cour)).fetchone() == ("offered",))
cc.close()

print(("ALL PASS" if not F else "FAILED: %s" % F), flush=True)
sys.exit(1 if F else 0)
