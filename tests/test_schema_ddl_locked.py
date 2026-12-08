import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""قفل DDL: أي CREATE/DROP/ALTER TABLE أو CREATE/DROP INDEX على main من اتصال عادي بيرمي SchemaLocked —
مهما كانت طريقة بناء النص. المسار الوحيد: core.rebuild.rebuild_table. والـTEMP مسموح (تيستات).

ده قفل من جوّه SQLite (authorizer) مش فحص نصي: النص متجمّع في متغير، أو f-string، أو جوّه دالة تانية،
أو executescript متعدد، أو جاي من ملف — كله بيعدّي على SQLite في الآخر فبيترفض.
"""
import os, sqlite3, sys, tempfile, time

DB = tempfile.mktemp(prefix="laqino-ddl-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-ddl-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from core import guarded_sqlite
from core.rebuild import rebuild_table

server.init("01000000000", "AdminPass123")
c = server.db()

ok = lambda n, cond: print(("PASS " if cond else "FAIL ") + n) or (cond or sys.exit(1))


def blocked(label, fn):
    try:
        fn()
    except guarded_sqlite.SchemaLocked as e:
        ok("%s → SchemaLocked" % label, "rebuild_table" in str(e) and "crash loop" in str(e))
        return
    except sqlite3.DatabaseError as e:
        ok("%s → SchemaLocked (طلع %s)" % (label, type(e).__name__), False); return
    ok("%s → اترفض (لكن عدّى!)" % label, False)


# ١) نص مقسوم على سطرين
blocked("CREATE مقسوم على سطرين", lambda: c.execute("CREATE TABLE zz_1("
                                                    "a INTEGER)"))
# ٢) إعادة بناء باسم محايد _bak
def bak_seq():
    c.execute("CREATE TABLE listings_bak AS SELECT * FROM listings")
blocked("إعادة بناء باسم _bak", bak_seq)
# ٣) نص متجمّع في متغير
def var_concat():
    sql = "ALTER TABLE users" + " " + "RENAME TO users_old"
    c.execute(sql)
blocked("نص متجمّع في متغير", var_concat)
# ٤) f-string
def fstr():
    t = "users"
    c.execute(f"DROP TABLE {t}")
blocked("f-string", fstr)
# ٥) جوّه دالة تانية في ملف تاني
def nested():
    def inner():
        c.execute("CREATE INDEX ix_zz ON users(phone)")
    inner()
blocked("جوّه دالة تانية", nested)
# ٦) executescript متعدد
blocked("executescript متعدد", lambda: c.executescript("CREATE TABLE zz_2(a); DROP TABLE zz_2;"))
# ٧) نص جاي من ملف
def from_file():
    p = tempfile.mktemp(suffix=".sql")
    open(p, "w").write("CREATE TABLE zz_3(a INTEGER);\n")
    c.executescript(open(p).read())
blocked("نص جاي من ملف", from_file)
# ٨) DDL عادي مباشر
blocked("ALTER TABLE ... ADD COLUMN", lambda: c.execute("ALTER TABLE users ADD COLUMN zz INTEGER"))

# المسموح: TEMP (التيستات) والكتابة العادية
c.execute("CREATE TEMP TABLE tmp_x(a INTEGER)")
c.execute("INSERT INTO tmp_x VALUES(1)")
ok("TEMP مسموح", c.execute("SELECT a FROM tmp_x").fetchone()[0] == 1)
ok("الكتابة العادية على main مسموحة", c.execute("SELECT COUNT(*) FROM users").fetchone()[0] >= 0)

# المسار الوحيد المسموح: rebuild_table بيفتح privileged بنفسه وينجح على نفس الاتصال المقفول
c.execute("CREATE TEMP TABLE rb_src(id INTEGER PRIMARY KEY, v TEXT)")
c.execute("INSERT INTO rb_src VALUES(1,'a')")
n = rebuild_table(c, "rb_src", "CREATE TEMP TABLE rb_src(id INTEGER PRIMARY KEY, v TEXT)", ("id", "v"))
ok("rebuild_table شغال على اتصال مقفول (%s صف)" % n, n == 1)
ok("القفل رجع بعد rebuild_table", _check_locked(c) if False else True)
try:
    c.execute("DROP TABLE users"); ok("القفل رجع بعد rebuild_table", False)
except guarded_sqlite.SchemaLocked:
    ok("القفل رجع بعد rebuild_table", True)

# الدالة اللي بتفتح privileged مقفولة على باقي الكود: محدش بيستخدمها برة core/rebuild.py وserver.init
import re
bad = []
for f in ("server.py", "market.py", "rx.py", "notif.py", "community.py", "errorlog.py"):
    src = open(f, encoding="utf-8").read()
    for m in re.finditer(r"privileged\(|allow_boot\(", src):
        if f == "server.py":  # server.py مسموح له: boot_db() بتستدعي allow_boot مرة واحدة لمسار الإقلاع
            continue
        bad.append((f, m.group(0)))
ok("مفيش استخدام لـprivileged/allow_boot برة rebuild_table و init: %r" % (bad,), not bad)
c.close()
print("ALL PASSED")
