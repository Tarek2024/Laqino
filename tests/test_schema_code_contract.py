"""tests/test_schema_code_contract.py — عقد السكيما مع الكود.

الغرض: يمنع فئة العيب اللي ضربت الروشتات على البرودكشن (8 ديسمبر 2026):
ترحيل غيّر/شال اسم جدول أو عمود، والكود (أو trigger) لسه بيشير للاسم القديم
=> sqlite3.OperationalError (no such table / no such column) وقت التشغيل على مسار حقيقي.

الفكرة: بدل ما نستنى حد يفتح الشاشة، بنسأل SQLite نفسه.
SQLite بيحل أسماء الجداول والأعمدة وقت "التحضير" (prepare)، فـ EXPLAIN على أي جملة
بيرجّع no such table/no such column فورًا من غير ما ينفّذها.

ثلاث طبقات:
  A) كل جملة SQL مكتوبة في الكود (استخراج بـ AST من c.execute/executescript) بتتحضّر
     ضد السكيما النهائية (قاعدة مبنية من server.init على ملف فاضي).
  B) كل trigger في السكيما النهائية: بنجرّد NEW.x/OLD.x وبنحضّر كل جملة جوه الـbody.
  C) ترحيل الترقية: بنبني قاعدة "قديمة" (شكل الجداول قبل الترحيل + الـtriggers مثبّتة
     زي ما كانت على السيرفر)، بنشغّل server.init تاني عليها (زي أي restart بعد نشر)،
     وبنأكد: مفيش trigger ولا view بيشاور على اسم جدول مؤقت (rx_offers_old / *_legacy /
     *_new)، والصفوف محفوظة، والـtriggers بتشتغل فعلًا (canary INSERT).

بيتخطّى بوعي:
  - الجمل اللي بتشير لجدول مؤقت جوه ترحيل واحد (بتتغطى في الطبقة C).
  - الجمل اللي فيها اسم جدول/عمود متكوّن من متغير (%s / +) — بتترصد في الطبقة C
    وفي الاختبارات الوظيفية للمسار.
"""
import ast
import glob
import os
import re
import sqlite3
import sys
import tempfile

_R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, _R)
os.chdir(_R)

TMP = tempfile.mkdtemp(prefix="schema-contract-")
os.environ["LAQINO_DB"] = os.path.join(TMP, "contract.db")
os.environ["LAQINO_UPLOADS"] = os.path.join(TMP, "uploads")
os.environ["LAQINO_AUTO_BACKUP"] = "0"
os.environ["LAQINO_WA_VERIFY"] = "0"

import server  # noqa: E402
import client_extras  # noqa: E402  (جداوله lazy: بتتعمل عند أول استخدام)
import domains.prefs as prefs  # noqa: E402

DB = os.environ["LAQINO_DB"]
fails = []


def ok(label, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + label + ("" if cond else " :: " + str(extra)))
    if not cond:
        fails.append(label)


# ---------------------------------------------------------------- helpers
def subs(sql):
    """يستبدل placeholders بقيمة صالحة للتحضير: ? و%s و%(name)s و{expr} => NULL."""
    sql = re.sub(r"\{[^{}]*\}", "NULL", sql)
    out, i, q = [], 0, None
    while i < len(sql):
        ch = sql[i]
        if q:
            out.append(ch)
            if ch == q:
                if i + 1 < len(sql) and sql[i + 1] == q:
                    out.append(sql[i + 1]); i += 2; continue
                q = None
            i += 1; continue
        if ch in ("'", '"'):
            q = ch; out.append(ch); i += 1; continue
        if ch == "?":
            out.append("NULL"); i += 1; continue
        m = re.match(r"%\(([A-Za-z_]+)\)s|%s|%d", sql[i:])
        if ch == "%" and m:
            out.append("NULL"); i += len(m.group(0)); continue
        out.append(ch); i += 1
    s = "".join(out)
    while "NULLNULL" in s:
        s = s.replace("NULLNULL", "NULL")
    s = re.sub(r"NULL\d+", "NULL", s)   # ?1 ?2 (معاملات مسماة)
    return re.sub(r"\bIN\s*(NULL|\(%s\)|%s)", "IN (NULL)", s)


def split_stmts(sql):
    out, cur, q, i = [], [], None, 0
    while i < len(sql):
        ch = sql[i]
        if q:
            cur.append(ch)
            if ch == q:
                if i + 1 < len(sql) and sql[i + 1] == q:
                    cur.append(sql[i + 1]); i += 2; continue
                q = None
            i += 1; continue
        if ch in ("'", '"'):
            q = ch; cur.append(ch); i += 1; continue
        if ch == ";":
            out.append("".join(cur)); cur = []; i += 1; continue
        cur.append(ch); i += 1
    out.append("".join(cur))
    return [s.strip() for s in out if s.strip()]


DML = re.compile(r"^\s*(SELECT|WITH|INSERT|UPDATE|DELETE|REPLACE)\b", re.I)
TEMP_TABLE = re.compile(r"\b\w+_(old|legacy|new|tmp)\b", re.I)   # جداول مؤقتة داخل ترحيل
DYNAMIC = re.compile(r"(UPDATE\s+NULL|FROM\s+NULL|FROM\s+%s|WHERE\s+NULL|SET\s+NULL|SET\s+%s|ORDER\s+BY\s+NULL)")


def render(node, env):
    if isinstance(node, ast.Constant) and isinstance(node.value, str):
        return node.value
    if isinstance(node, ast.JoinedStr):
        return "".join(str(v.value) if isinstance(v, ast.Constant) else "NULL" for v in node.values)
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        return render(node.left, env) + render(node.right, env)
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Mod):
        return render(node.left, env)
    if isinstance(node, ast.Name) and node.id in env:
        return env[node.id]
    if isinstance(node, ast.Call):
        f = node.func
        if isinstance(f, ast.Attribute) and f.attr == "join":
            return "NULL"
        if isinstance(f, ast.Attribute) and f.attr == "format":
            return render(f.value, env)
    return "NULL"


def sql_statements(path):
    """كل جملة SQL في ملف بايثون: (سطر، نص) — مع استبدال الأجزاء المتغيّرة.
    بيحترم ترتيب الكود: الاسم بياخد آخر قيمة اتعيّنت قبل السطر، مش أي قيمة في الملف."""
    tree = ast.parse(open(path, encoding="utf-8").read())
    seen = set()
    for fn in ast.walk(tree):
        if not isinstance(fn, (ast.FunctionDef, ast.AsyncFunctionDef, ast.Module)):
            continue
        nodes = sorted((n for n in ast.walk(fn) if hasattr(n, "lineno")), key=lambda n: n.lineno)
        env, snaps = {}, [(0, {})]
        for n in nodes:
            if isinstance(n, ast.Assign) and len(n.targets) == 1 and isinstance(n.targets[0], ast.Name):
                try:
                    env[n.targets[0].id] = render(n.value, env)
                except Exception:
                    pass
                snaps.append((n.lineno, dict(env)))
        for n in nodes:
            if isinstance(n, ast.Call) and isinstance(n.func, ast.Attribute) \
                    and n.func.attr in ("execute", "executescript") and n.args:
                if (path, n.lineno) in seen:
                    continue
                seen.add((path, n.lineno))
                local = {}
                for ln, snap in snaps:
                    if ln < n.lineno:
                        local = snap
                yield n.lineno, render(n.args[0], local)


def build_fresh_db():
    server.init("01000000000", "AdminPass123")
    c = sqlite3.connect(DB)
    client_extras._ensure(c)          # الجداول lazy: بننشئها هنا كي يبقى الفحص كامل
    prefs._ensure(c)
    c.commit()
    return c


# ---------------------------------------------------------------- A) الكود ضد السكيما
c = build_fresh_db()
print("== A) كل جملة SQL في الكود تُحضَّر ضد السكيما النهائية")
bad, checked, skipped = [], 0, 0
for path in sorted(glob.glob(os.path.join(_R, "*.py")) + glob.glob(os.path.join(_R, "core", "*.py"))
                   + glob.glob(os.path.join(_R, "domains", "*.py"))):
    for lineno, text in sql_statements(path):
        for st in split_stmts(text):
            if not DML.match(st):
                continue
            s = subs(st)
            if TEMP_TABLE.search(st) or DYNAMIC.search(s) or re.search(r"\b(new|old)\.", st, re.I):
                skipped += 1   # أجسام triggers بتتفحّص في الطبقة B
                continue
            checked += 1
            try:
                c.execute("EXPLAIN " + s)
            except sqlite3.Error as e:
                if "no such table" in str(e) or "no such column" in str(e):
                    bad.append("%s:%s %s :: %s" % (os.path.relpath(path, _R), lineno, st[:120], e))
ok("جمل SQL محضّرة بلا اسم جدول/عمود ناقص (%d جملة، %d متخطّاة لأسماء مؤقتة/متغيّرة)" % (checked, skipped), not bad, bad[:5])

# ---------------------------------------------------------------- B) bodies الـtriggers
print("\n== B) كل trigger في السكيما النهائية: أسماء صحيحة جوه الـbody")
trig_bad = []
for name, tbl, sql in c.execute("SELECT name, tbl_name, sql FROM sqlite_master WHERE type='trigger'"):
    if not sql:
        continue
    m = re.search(r"\bBEGIN\b(.*)\bEND\s*$", sql, re.S | re.I)
    if not m:
        continue
    body = re.sub(r"\b(NEW|OLD)\.\w+", "NULL", m.group(1), flags=re.I)
    for st in split_stmts(body):
        if not DML.match(st) or TEMP_TABLE.search(st):
            continue
        try:
            c.execute("EXPLAIN " + subs(st))
        except sqlite3.Error as e:
            if "no such table" in str(e) or "no such column" in str(e):
                trig_bad.append("%s ON %s :: %s" % (name, tbl, e))
ok("أجسام الـtriggers سليمة", not trig_bad, trig_bad[:5])

# ---------------------------------------------------------------- C) ترحيل الترقية
print("\n== C) ترقية قاعدة قديمة: مفيش اسم جدول مؤقت يفضل في trigger/view، والصفوف والـtriggers شغالة")
TEMP_NAME = re.compile(r"\b(rx_offers_old|order_offers_legacy|medicine_inquiries_new|listings_new)\b")


def downgrade(dbpath):
    """يرجّع الشكل القديم للجداول اللي بتتعاد بناؤها في الترحيل، مع الـtriggers زي ما كانت على السيرفر."""
    d = sqlite3.connect(dbpath)
    # الـtriggers على السيرفر بتتعاد كتابتها كل boot (notif.install) قبل الترحيل، فبنعمل نفس الشيء:
    # نحفظها، نشيلها، نعدّل الجداول، ونرجّعها بأسمائها الطبيعية.
    trigs = [r[0] for r in d.execute("SELECT sql FROM sqlite_master WHERE type='trigger' AND sql IS NOT NULL")]
    for (name,) in d.execute("SELECT name FROM sqlite_master WHERE type='trigger'").fetchall():
        d.execute("DROP TRIGGER " + name)
    # 1) rx_offers: الـCHECK القديم (بلا withdrawn/admin_direct) — نفس حالة ما قبل م89
    d.execute("ALTER TABLE rx_offers RENAME TO _rx_tmp")
    d.execute("""CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id),
 provider_id INTEGER NOT NULL REFERENCES providers(user_id), offered_at INTEGER NOT NULL,
 state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired')),
 PRIMARY KEY(prescription_id,provider_id))""")
    d.execute("INSERT INTO rx_offers SELECT * FROM _rx_tmp")
    d.execute("DROP TABLE _rx_tmp")
    d.execute("CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id)")
    # 2) order_offers: الـCHECK القديم (بلا admin_pulled) + صف معلّق لمندوب
    d.execute("ALTER TABLE order_offers RENAME TO _oo_tmp")
    d.execute("""CREATE TABLE order_offers(order_id INTEGER NOT NULL REFERENCES delivery_orders(id),
 courier_id INTEGER NOT NULL REFERENCES users(id), status TEXT NOT NULL DEFAULT 'offered'
 CHECK(status IN('offered','rejected','expired','accepted','lost')), offered_at INTEGER NOT NULL,
 responded_at INTEGER, rounds INTEGER NOT NULL DEFAULT 1, PRIMARY KEY(order_id,courier_id))""")
    d.execute("INSERT INTO order_offers SELECT * FROM _oo_tmp")
    d.execute("DROP TABLE _oo_tmp")
    _uid = d.execute("SELECT id FROM users LIMIT 1").fetchone()[0]
    d.execute("INSERT INTO delivery_orders(id,customer_id,region_id,pickup_text,dropoff_text,fee,status,created_at,updated_at)"
              " VALUES(9001,?,1,'نقطة','عنوان',10,'searching',1,1)", (_uid,))
    d.execute("INSERT INTO order_offers(order_id,courier_id,status,offered_at) VALUES(9001,?,'offered',1)", (_uid,))
    # 3) listings: الشكل القديم (11 عمود، بلا 'hidden') + إعلان قائم
    d.execute("DROP TABLE listings")
    d.execute("""CREATE TABLE listings(id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL REFERENCES users(id),
 category_id INTEGER NOT NULL REFERENCES categories(id), region_id INTEGER NOT NULL REFERENCES regions(id),
 title TEXT NOT NULL, description TEXT, price REAL, data TEXT,
 status TEXT NOT NULL DEFAULT 'pending' CHECK(status IN('pending','approved','rejected')),
 reject_reason TEXT, created_at INTEGER NOT NULL)""")
    d.execute("INSERT INTO listings(id,user_id,category_id,region_id,title,price,status,created_at)"
              " VALUES(9101,?,1,1,'إعلان قديم',5,'approved',1)", (_uid,))
    # 4) medicine_inquiries: حالة answered القديمة (الـCHECK بلا closed/cancelled/expired)
    d.execute("DROP TABLE medicine_inquiries")
    d.execute("""CREATE TABLE medicine_inquiries(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL REFERENCES users(id),
 region_id INTEGER NOT NULL REFERENCES regions(id), medicine_name TEXT NOT NULL, note TEXT,
 status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','answered')), created_at INTEGER NOT NULL)""")
    d.execute("INSERT INTO medicine_inquiries(id,customer_id,region_id,medicine_name,status,created_at)"
              " VALUES(9102,?,1,'دواء','answered',1)", (_uid,))
    for t in trigs:
        d.execute(t)
    d.commit()
    d.close()


downgrade(DB)
c.close()
server.init("01000000000", "AdminPass123")   # أي restart بعد نشر: نفس مسار الترقية
c = sqlite3.connect(DB)
c.row_factory = sqlite3.Row

leftover = []
for name, sql in c.execute("SELECT name, sql FROM sqlite_master WHERE type IN ('trigger','view') AND sql IS NOT NULL"):
    if TEMP_NAME.search(sql):
        leftover.append(name)
ok("مفيش trigger/view بيشاور على جدول مؤقت بعد الترقية", not leftover, leftover[:5])

try:
    c.execute("INSERT INTO prescription_access(prescription_id,provider_id) VALUES(1,1)")
    c.rollback()
    canary = None
except sqlite3.Error as e:
    canary = str(e)
ok("trigger ntf_rx_access بيشتغل بعد الترقية (canary INSERT على prescription_access)", canary is None, canary)

ok("عروض المناديب (order_offers) محفوظة بعد الترقية",
   c.execute("SELECT COUNT(*) FROM order_offers WHERE order_id=9001").fetchone()[0] == 1)
ok("جدول order_offers_legacy مش موجود",
   not c.execute("SELECT 1 FROM sqlite_master WHERE name='order_offers_legacy'").fetchone())

ok("إعلان السوق محفوظ بعد ترحيل listings",
   c.execute("SELECT COUNT(*) FROM listings WHERE id=9101").fetchone()[0] == 1)
ok("جدول listings_new مش موجود",
   not c.execute("SELECT 1 FROM sqlite_master WHERE name='listings_new'").fetchone())
ok("استفسار الدواء محفوظ وحالته answered اتترجمت closed",
   c.execute("SELECT status FROM medicine_inquiries WHERE id=9102").fetchone()[0] == "closed")
ok("جدول medicine_inquiries_new مش موجود",
   not c.execute("SELECT 1 FROM sqlite_master WHERE name='medicine_inquiries_new'").fetchone())

c.close()
print("\n" + ("ALL SCHEMA/CODE CONTRACT TESTS PASSED" if not fails else "FAILED: %d" % len(fails)))
sys.exit(1 if fails else 0)
