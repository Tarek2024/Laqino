import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""P0 من المراجعة العدائية (8 ديسمبر 2026) — ترحيل rx_offers وصف عرض يتيم:
(أ) قاعدة فيها CHECK قديم لـrx_offers + صف عرض يتيم واحد: الإقلاع لازم يكمّل (مفيش crash loop)،
    الصفوف السليمة واليتيمة بتتحفظ، والـCHECK الجديد بيتطبق، ومسار ntf_rx_access شغال بعدها.
(ب) حارس fk_safe: نسخ بيولّد مخالفة FK جديدة (عيب في النسخ نفسه) لازم يتراجع كله — مفيش صف بيضيع.
"""
import os, sys, tempfile, time, sqlite3

DB = tempfile.mktemp(prefix="laqino-rxorph-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rxorph-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time())
F = []


def ok(n, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + n + ("" if cond else " :: " + str(extra)), flush=True)
    if not cond:
        F.append(n)


OLD_DDL = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), "
           "provider_id INTEGER NOT NULL REFERENCES providers(user_id), offered_at INTEGER NOT NULL, "
           "state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired')), "
           "PRIMARY KEY(prescription_id,provider_id))")

c = sqlite3.connect(DB)
c.execute("PRAGMA foreign_keys=ON")  # زي مسار السيرفر
region = c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()[0]
admin = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()[0]


def add_user(phone, name, role):
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                     (phone, name, "x", "ab" * 8, role, region, now)).lastrowid


cust = add_user("01088000001", "عميل", "customer")
ph = add_user("01088000002", "صيدلية", "medical_provider")
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) "
          "VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (ph, "صيدلية يتيمة", region, "عنوان", now))
fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                (cust, "/tmp/x.png", "image/png", 10, now)).lastrowid
R1 = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
               (cust, region, fid, "n", now)).lastrowid
c.commit()
ok("0. القاعدة فيها روشتة واحدة بس (id=%s) — الـid ده مش هيتطابق مع provider_id في صف سليم" % R1,
   c.execute("SELECT COUNT(*) FROM prescriptions").fetchone()[0] == 1)

# ---- قاعدة إنتاج على الشكل القديم: CHECK قديم + صف سليم + صف عرض يتيم ----
# الصف اليتيم عمره ما كان ممكن يتكتب وFKs شغالة: ده بقايا فترة كانت FKs فيها مطفية (زي قاعدة الإنتاج)
c.execute("PRAGMA foreign_keys=OFF")
c.execute("DROP TABLE rx_offers")
c.execute(OLD_DDL)
c.execute("CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id)")
c.execute("INSERT INTO rx_offers VALUES(?,?,?,'open')", (R1, ph, now))          # سليم
c.execute("INSERT INTO rx_offers VALUES(999999,888888,?,'open')", (now,))       # يتيم: مفيش روشتة 999999 ولا صيدلية 888888
c.commit()
c.close()

# ---- (أ) إقلاع على قاعدة فيها الصف اليتيم ----
try:
    server.init("01000000000", "AdminPass123")
    err = None
except Exception as e:  # noqa: BLE001
    err = e
ok("أ.1 الإقلاع كمّل رغم الصف اليتيم (%r)" % (err,), err is None)
cc = sqlite3.connect(DB)
sql = cc.execute("SELECT sql FROM sqlite_master WHERE name='rx_offers'").fetchone()[0]
ok("أ.2 الـCHECK الجديد اتطبق (withdrawn/admin_direct)", "'withdrawn'" in sql and "'admin_direct'" in sql)
ok("أ.3 الصف السليم محفوظ بنفس الحالة",
   cc.execute("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", (R1, ph)).fetchone() == ("open",))
ok("أ.4 الصف اليتيم اتحفظ زي ما هو (مش اتمسح ومش وقّف الإقلاع)",
   cc.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=999999 AND provider_id=888888").fetchone()[0] == 1)
ok("أ.5 مفيش جدول مؤقت فاضل",
   not cc.execute("SELECT 1 FROM sqlite_master WHERE name IN('rx_offers_old','rx_offers_legacy')").fetchone())
ok("أ.6 عدد صفوف rx_offers = 2 (السليم + اليتيم)", cc.execute("SELECT COUNT(*) FROM rx_offers").fetchone()[0] == 2)
cc.close()
cc = server.db()
ok("أ.7 foreign_keys رجعت شغالة", cc.execute("PRAGMA foreign_keys").fetchone()[0] == 1)
cc.close()

# ---- مسار الإشعار اللي كان بيقع بـno such table بعد الترحيل: التحويل من الأدمن ----
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)


cc = server.db()
try:
    h = H({"provider_ids": [ph]})
    handled = rx.handle(h, cc, {"id": admin, "role": "admin"}, "POST", "/api/admin/prescriptions/%d/forward-many" % R1, {})
finally:
    cc.close()
ok("أ.8 التحويل من الأدمن بيرجع 200 بعد الإقلاع (مسار ntf_rx_access)", handled and h.out[0] == 200, getattr(h, "out", None))

# ---- الصف اليتيم المحفوظ بيتسجّل في سجل الأدمن بدل ما يفضل صامت ----
cc = sqlite3.connect(DB)
warn = cc.execute("SELECT message FROM error_log WHERE code='REBUILD_ORPHAN'").fetchall()
cc.close()
ok("أ.9 التحذير وصل لسجل الأدمن (REBUILD_ORPHAN لـrx_offers)", any("rx_offers" in m[0] for m in warn), warn)

# ---- (ب) حارس fk_safe: نسخ بيولّد مخالفة FK جديدة يتراجع ----
from core.rebuild import rebuild_table  # noqa: E402

BAD_DDL = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), "
           "provider_id INTEGER NOT NULL REFERENCES prescriptions(id), "  # FK غلط مقصود: صيدلية مش روشتة
           "offered_at INTEGER NOT NULL, state TEXT NOT NULL, PRIMARY KEY(prescription_id,provider_id))")
cc = sqlite3.connect(DB)
before = sorted(cc.execute("SELECT prescription_id,provider_id,offered_at,state FROM rx_offers").fetchall())
raised = None
try:
    rebuild_table(cc, "rx_offers", BAD_DDL, ("prescription_id", "provider_id", "offered_at", "state"))
except Exception as e:  # noqa: BLE001
    raised = e
ok("ب.1 النسخ اللي بيولّد مخالفة FK جديدة اترفض (%r)" % (raised,), isinstance(raised, sqlite3.IntegrityError))
after = sorted(cc.execute("SELECT prescription_id,provider_id,offered_at,state FROM rx_offers").fetchall())
ok("ب.2 مفيش صف ضاع بعد التراجع (نفس الصفوف بالحرف)", after == before)
ok("ب.3 الجدول رجع لشكله القديم (CHECK الأصلي لسه مكانه)",
   "'withdrawn'" in cc.execute("SELECT sql FROM sqlite_master WHERE name='rx_offers'").fetchone()[0])
ok("ب.4 مفيش جدول مؤقت فاضل بعد التراجع",
   not cc.execute("SELECT 1 FROM sqlite_master WHERE name IN('rx_offers_old','rx_offers_legacy')").fetchone())
cc.close()

print(("ALL PASS" if not F else "FAILED: %s" % F), flush=True)
sys.exit(1 if F else 0)
