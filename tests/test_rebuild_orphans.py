import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""إعادة بناء الجداول (core.rebuild) مع صفوف يتيمة قديمة + بقايا بأشكال مختلفة:
(أ) يتيم في order_offers  (ب) يتيم في rx_offers  (ج) الاتنين مع بعض
(د) بقايا _old بالشكل الأقدم (ناقصة state) + اسم _legacy متعارض، عبر ٣ إقلاعات ورا بعض، والتحذير في error_log."""
import os, sys, tempfile, time, sqlite3

ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or sys.exit(1))
now = int(time.time())
OO_OLD = ("CREATE TABLE order_offers(order_id INTEGER NOT NULL REFERENCES delivery_orders(id), courier_id INTEGER NOT NULL REFERENCES users(id), "
          "status TEXT NOT NULL DEFAULT 'offered' CHECK(status IN('offered','rejected','expired','accepted','lost')), offered_at INTEGER NOT NULL, "
          "responded_at INTEGER, rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id))")
RX_OLD = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), provider_id INTEGER NOT NULL REFERENCES providers(user_id), "
          "offered_at INTEGER NOT NULL, state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired')), PRIMARY KEY(prescription_id,provider_id))")


def fresh():
    db = tempfile.mktemp(prefix="laqino-orph-", suffix=".db")
    os.environ["LAQINO_DB"] = db
    os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-orph-up-")
    os.environ["LAQINO_WA_VERIFY"] = "0"
    import importlib
    for m in ("server",):
        if m in sys.modules:
            del sys.modules[m]
    import server
    server.DB = db
    server.init("01000000000", "AdminPass123")
    return server, db


def downgrade(db, oo_orphan, rx_orphan):
    c = sqlite3.connect(db); c.execute("PRAGMA foreign_keys=OFF")
    for t, ddl in (("order_offers", OO_OLD), ("rx_offers", RX_OLD)):
        c.execute("DROP TABLE %s" % t); c.execute(ddl)
    # صفوف سليمة + يتيمة (order/prescription مش موجود)
    if oo_orphan: c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(999001,999002,'offered',?)", (now,))
    if rx_orphan: c.execute("INSERT INTO rx_offers VALUES(999003,999004,?,'open')", (now,))
    c.commit(); c.close()


def boot(server, db):
    c = server.db()
    try: server.init("01000000000", "AdminPass123")
    finally: c.close()


def counts(db):
    c = sqlite3.connect(db)
    r = (c.execute("SELECT COUNT(*) FROM order_offers").fetchone()[0], c.execute("SELECT COUNT(*) FROM rx_offers").fetchone()[0],
         "admin_pulled" in c.execute("SELECT sql FROM sqlite_master WHERE name='order_offers'").fetchone()[0],
         "admin_direct" in c.execute("SELECT sql FROM sqlite_master WHERE name='rx_offers'").fetchone()[0])
    c.close(); return r


for name, oo, rxo in (("أ. يتيم في order_offers", True, False), ("ب. يتيم في rx_offers", False, True), ("ج. الاتنين مع بعض", True, True)):
    server, db = fresh()
    downgrade(db, oo, rxo)
    try:
        boot(server, db); err = None
    except Exception as e:
        err = e
    ok("%s: الإقلاع ما وقعش (%r)" % (name, err), err is None)
    n_oo, n_rx, a, b = counts(db)
    ok("%s: الجدولين اتحدّثوا والصف اليتيم اتحفظ" % name, a and b and n_oo == int(oo) and n_rx == int(rxo))
    c = sqlite3.connect(db)
    ok("%s: foreign_keys رجعت شغالة والاتصال العادي سليم" % name, server.db().execute("PRAGMA foreign_keys").fetchone()[0] == 1)
    c.close()

# ---- د. بقايا أقدم (rx_offers_old ناقصة state) + rx_offers_legacy بشكل مختلف، ٣ إقلاعات ورا بعض ----
server, db = fresh()
downgrade(db, False, False)
c = sqlite3.connect(db); c.execute("PRAGMA foreign_keys=OFF")
c.execute("INSERT INTO rx_offers VALUES(999010,999011,?,'open')", (now,))
c.execute("CREATE TABLE rx_offers_old(prescription_id INTEGER NOT NULL, provider_id INTEGER NOT NULL, offered_at INTEGER NOT NULL, PRIMARY KEY(prescription_id,provider_id))")
c.execute("INSERT INTO rx_offers_old VALUES(999020,999021,111)")
c.execute("INSERT INTO rx_offers_old VALUES(999022,999023,222)")
c.execute("CREATE TABLE rx_offers_legacy(x INTEGER)")  # اسم مؤقت متعارض بشكل ملوش علاقة
c.execute("INSERT INTO rx_offers_legacy VALUES(7)")
c.commit(); c.close()
for i in (1, 2, 3):
    boot(server, db)
    c = sqlite3.connect(db)
    tabs = {r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'")}
    ok("د.%d: لا _old ولا _legacy متبقي" % i, not ({"rx_offers_old", "rx_offers_legacy"} & tabs))
    ok("د.%d: rx_offers فيه 3 صفوف (1 أصلي + 2 مدموجين)" % i, c.execute("SELECT COUNT(*) FROM rx_offers").fetchone()[0] == 3)
    ok("د.%d: الصفوف المدموجة بقيمة state الافتراضية expired" % i,
       c.execute("SELECT state FROM rx_offers WHERE prescription_id=999020").fetchone() == ("expired",))
    ok("د.%d: الصيدلية مش بتشوف الصف القديم كعرض شغال (مفيش open للروشتة)" % i,
       not c.execute("SELECT 1 FROM rx_offers WHERE prescription_id IN(999020,999022) AND state='open'").fetchone())
    ok("د.%d: الصف المتعارض اتحفظ في جدول backup" % i,
       any(t.startswith("rx_offers_leftover_backup") for t in tabs) and
       c.execute("SELECT x FROM rx_offers_leftover_backup").fetchone() == (7,))
    c.close()
c = sqlite3.connect(db)
w = c.execute("SELECT message, count FROM error_log WHERE code='REBUILD_LEFTOVER' AND kind='warning'").fetchall()
ok("د. التحذير وصل لسجل الأدمن (error_log): %r" % (w,), any("rx_offers_old" in m for m, _ in w))
c.close()

# ---- هـ. جدول قديم بلا أي FK معلنة وفيه صف يتيم: الإقلاع يكمّل بتحذير (مش IntegrityError) ----
server, db = fresh()
c = sqlite3.connect(db); c.execute("PRAGMA foreign_keys=OFF")
c.execute("DROP TABLE order_offers")
c.execute("CREATE TABLE order_offers(order_id INTEGER NOT NULL, courier_id INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'offered' "
          "CHECK(status IN('offered','rejected','expired','accepted','lost')), offered_at INTEGER NOT NULL, responded_at INTEGER, "
          "rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id))")  # مفيش REFERENCES خالص
c.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(999101,999102,'offered',?)", (now,))
c.commit(); c.close()
try:
    boot(server, db); err = None
except Exception as e:
    err = e
ok("هـ. جدول قديم بلا FKs معلنة + صف يتيم: الإقلاع ما وقعش (%r)" % (err,), err is None)
c = sqlite3.connect(db)
ok("هـ. الصف اليتيم اتحفظ والجدول اتحدّث", c.execute("SELECT COUNT(*) FROM order_offers").fetchone()[0] == 1
   and "admin_pulled" in c.execute("SELECT sql FROM sqlite_master WHERE name='order_offers'").fetchone()[0])
ok("هـ. فيه تحذير في سجل الأدمن عن الصفوف اليتيمة",
   c.execute("SELECT COUNT(*) FROM error_log WHERE code='REBUILD_LEFTOVER' AND message LIKE '%order_offers%'").fetchone()[0] >= 1)
c.close()

# ---- و. بقايا فيها صف مش قادر يدخل (state مرفوضة في CHECK): تتحوّل جانبًا، مش تمسح ----
server, db = fresh()
c = sqlite3.connect(db); c.execute("PRAGMA foreign_keys=OFF")
c.execute("CREATE TABLE rx_offers_old(prescription_id INTEGER, provider_id INTEGER, offered_at INTEGER, state TEXT)")
c.execute("INSERT INTO rx_offers_old VALUES(999201,999202,?,'answered')", (now,))
c.commit(); c.close()
boot(server, db)
c = sqlite3.connect(db)
tabs = {r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table'")}
ok("و. البقايا اللي ما دخلتش اتحوّلت جانبًا (مفيش rx_offers_old ومفيش فقد)",
   "rx_offers_old" not in tabs and "rx_offers_leftover_backup" in tabs
   and c.execute("SELECT state FROM rx_offers_leftover_backup").fetchone() == ("answered",))
c.close()

print("ALL PASSED")
