import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""عيب 8 ديسمبر 2026 (500: no such table: main.rx_offers_old):
ترحيل rx_offers (_migrate_offer_states) لازم ما يكسروش ntf_rx_access، ويشتغل مرتين ورا بعض، وبلا فقدان صفوف،
والتحويل من الأدمن يفضل شغال بعد الترحيل."""
import os, sys, tempfile, time, sqlite3

DB = tempfile.mktemp(prefix="laqino-rxmig-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rxmig-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
rx = server.rx
server.init("01000000000", "AdminPass123")
now = int(time.time())

OLD_DDL = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), "
           "provider_id INTEGER NOT NULL REFERENCES providers(user_id), offered_at INTEGER NOT NULL, "
           "state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired')), "
           "PRIMARY KEY(prescription_id,provider_id))")

c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
region = c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()[0]
admin = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()[0]

def add_user(phone, name, role):
    return c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?)",
                     (phone, name, "x", "ab" * 8, role, region, now)).lastrowid

cust = add_user("01077000001", "عميل", "customer")
P = []
for i in range(2):
    pid = add_user("0107700001%d" % i, "صيدلية %d" % i, "medical_provider")
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) "
              "VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (pid, "صيدلية %d" % i, region, "عنوان", now))
    P.append(pid)
fid = c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)",
                (cust, "/tmp/x.png", "image/png", 10, now)).lastrowid
R1 = c.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
               (cust, region, fid, "n", now)).lastrowid
c.commit()

# ---- قاعدة إنتاج قديمة: rx_offers بالـCHECK القديم وفيه صفوف ----
c.execute("DROP TABLE rx_offers")
c.execute(OLD_DDL)
c.execute("CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id)")
c.execute("INSERT INTO rx_offers VALUES(?,?,?,'open')", (R1, P[0], now))
c.execute("INSERT INTO rx_offers VALUES(?,?,?,'expired')", (R1, P[1], now - 100))
c.commit()
before = sorted(tuple(r) for r in c.execute("SELECT prescription_id,provider_id,offered_at,state FROM rx_offers").fetchall())
c.close()

ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or sys.exit(1))
def trig():
    cc = sqlite3.connect(DB); r = cc.execute("SELECT sql FROM sqlite_master WHERE type='trigger' AND name='ntf_rx_access'").fetchone(); cc.close()
    return r[0] if r else ""

# ---- إعادة تشغيل زي ما server.init بيعمل بالظبط: notif.install قبل rx.install ----
c = server.boot_db()
server.notif.install(c)
rx.install(c)
ok("1. جسم ntf_rx_access ما اتغيّرش لـrx_offers_old", "rx_offers_old" not in trig())
ok("2. CHECK الجديد (withdrawn/admin_direct) اتطبق", "'admin_direct'" in c.execute("SELECT sql FROM sqlite_master WHERE name='rx_offers'").fetchone()[0])
ok("3. كل صفوف rx_offers اتنسخت زي ما هي", sorted(tuple(r) for r in c.execute("SELECT prescription_id,provider_id,offered_at,state FROM rx_offers").fetchall()) == before)
ok("4. مفيش جدول مؤقت فاضل", not c.execute("SELECT 1 FROM sqlite_master WHERE name='rx_offers_legacy'").fetchone())
c.close()

# ---- التحويل من الأدمن عبر نفس مسار الواجهة ----
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)
def admin_call(path, body):
    cc = server.boot_db()
    try:
        h = H(body)
        assert rx.handle(h, cc, {"id": admin, "role": "admin"}, "POST", path, {}), path
        return h.out
    finally: cc.close()

st, body = admin_call("/api/admin/prescriptions/%d/forward-many" % R1, {"provider_ids": [P[0]]})
ok("5. forward-many = 200 بعد الترحيل (كان 500)", st == 200)
cc = sqlite3.connect(DB)
ok("6. الصلاحية اتسجلت للصيدلية", cc.execute("SELECT COUNT(*) FROM prescription_access WHERE prescription_id=? AND provider_id=?", (R1, P[0])).fetchone()[0] == 1)
ok("7. إشعار التوجيه اتبعت للصيدلية", cc.execute("SELECT COUNT(*) FROM notifications WHERE user_id=? AND ref_type='prescription' AND ref_id=?", (P[0], R1)).fetchone()[0] >= 1)
ok("8. التوجيه المباشر (pin) اتسجل", cc.execute("SELECT provider_id FROM rx_direct WHERE prescription_id=?", (R1,)).fetchone() == (P[0],))
cc.close()

# ---- الترحيل مرتين ورا بعض على نفس القاعدة ----
for i in (1, 2):
    cc = server.boot_db()
    server.notif.install(cc); rx.install(cc); rx.install(cc)
    cc.close()
cc = sqlite3.connect(DB)
ok("9. تشغيل install مرتين ورا بعض بلا استثناء وبلا تكرار صفوف",
   cc.execute("SELECT COUNT(*) FROM rx_offers WHERE prescription_id=?", (R1,)).fetchone()[0] == 2)
ok("10. الصفوف القديمة زي ما هي (نفس المفتاح ونفس offered_at)",
   sorted((a, b) for a, b, _t, _s in cc.execute("SELECT prescription_id,provider_id,offered_at,state FROM rx_offers WHERE prescription_id=?", (R1,)).fetchall()) ==
   sorted((a, b) for a, b, _t, _s in before))
cc.close()
ok("11. التحويل لسه شغال بعد التكرار", admin_call("/api/admin/prescriptions/%d/forward-many" % R1, {"provider_ids": [P[1]]})[0] == 200)

# ---- بقايا محاولة فاشلة قديمة (rx_offers_legacy متبقي) ----
cc = sqlite3.connect(DB)
R2 = cc.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
                (cust, region, fid, "n2", now)).lastrowid
cc.execute(OLD_DDL.replace("rx_offers(", "rx_offers_legacy(", 1))
cc.execute("INSERT INTO rx_offers_legacy VALUES(?,?,?,'open')", (R2, P[0], 12345))  # صف مش موجود في الجدول الجديد
cc.commit(); cc.close()
cc = server.boot_db(); server.notif.install(cc); rx.install(cc); cc.close()
cc = sqlite3.connect(DB)
ok("12. بقايا rx_offers_legacy اندمجت واتمسحت", not cc.execute("SELECT 1 FROM sqlite_master WHERE name='rx_offers_legacy'").fetchone()
   and cc.execute("SELECT offered_at FROM rx_offers WHERE prescription_id=? AND provider_id=?", (R2, P[0])).fetchone()[0] == 12345)
cc.close()
# ---- البقايا بالاسم اللي العيب الأصلي خلّفه: rx_offers_old (صفّين) ----
cc = sqlite3.connect(DB)
R3 = cc.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
                (cust, region, fid, "n3", now)).lastrowid
R4 = cc.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
                (cust, region, fid, "n4", now)).lastrowid
cc.execute(OLD_DDL.replace("rx_offers(", "rx_offers_old(", 1))
cc.execute("INSERT INTO rx_offers_old VALUES(?,?,?,'open')", (R3, P[0], 111))
cc.execute("INSERT INTO rx_offers_old VALUES(?,?,?,'expired')", (R4, P[1], 222))
cc.commit(); cc.close()
cc = server.boot_db(); server.notif.install(cc); rx.install(cc); cc.close()   # init بعد إعادة تشغيل
cc = sqlite3.connect(DB)
ok("13. بقايا rx_offers_old (صفّين) اندمجت والجدول اتمسح",
   not cc.execute("SELECT 1 FROM sqlite_master WHERE name='rx_offers_old'").fetchone()
   and cc.execute("SELECT offered_at FROM rx_offers WHERE prescription_id=? AND provider_id=?", (R3, P[0])).fetchone()[0] == 111
   and cc.execute("SELECT state FROM rx_offers WHERE prescription_id=? AND provider_id=?", (R4, P[1])).fetchone()[0] == "expired")
ok("14. مفيش أي جدول مؤقت متبقي (rx_offers_old/rx_offers_legacy)",
   not cc.execute("SELECT 1 FROM sqlite_master WHERE name IN('rx_offers_old','rx_offers_legacy')").fetchone())
cc.close()
print("ALL PASSED")
