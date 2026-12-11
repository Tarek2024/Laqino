import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""حارس فئة: أي ترحيل بيسيب اسم جدول/عمود مش موجود (زي rx_offers_old في 8 ديسمبر 2026) يوقف النشر قبل ما يوصل البرودكشن.

الفحص بيتم بعد تشغيل كل الترحيلات على قاعدة قديمة (rx_offers بالـCHECK القديم — نفس حالة البرودكشن)، وبعدها:
  1) كل trigger/view في السكيما: كل جدول بيشاور عليه في جسمه لازم يكون موجود.
  2) كل اسم جدول مكتوب في استعلامات الكود (.py) لازم يكون موجود في السكيما النهائية.
  3) كل «جدول.عمود» في استعلامات الكود لازم يكون العمود موجود في نفس الجدول.
(1) بيمسك العيب الحالي بالحرف؛ (2) و(3) بيمسكوا نفس الفئة لو ترحيل شال/غيّر اسم جدول أو عمود والكود فضل بيشاور عليه.
"""
import ast, glob, os, re, sqlite3, sys, tempfile, time

DB = tempfile.mktemp(prefix="laqino-schemarefs-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-schemarefs-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
rx = server.rx

OLD_DDL = ("CREATE TABLE rx_offers(prescription_id INTEGER NOT NULL REFERENCES prescriptions(id), "
           "provider_id INTEGER NOT NULL REFERENCES providers(user_id), offered_at INTEGER NOT NULL, "
           "state TEXT NOT NULL CHECK(state IN('open','accepted','taken','declined','expired')), "
           "PRIMARY KEY(prescription_id,provider_id))")

# ---- 1) قاعدة «قديمة»: نفس شكل ما كانت البرودكشن قبل م89، وبعدها كل الترحيلات بتشتغل ----
server.init("01000000000", "AdminPass123")
c = server.boot_db()
now = int(time.time())
region = c.execute("SELECT id FROM regions ORDER BY id LIMIT 1").fetchone()[0]
admin = c.execute("SELECT id FROM users WHERE role='admin' LIMIT 1").fetchone()[0]
ph = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) "
                "VALUES('01070000001','صيدلية','x','ab','medical_provider',?,?)", (region, now)).lastrowid
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) "
          "VALUES(?,?,'pharmacy',?,?,'approved',?,1)", (ph, "صيدلية", region, "ع", now))
c.execute("DROP TABLE rx_offers")
c.execute(OLD_DDL)
c.execute("CREATE INDEX IF NOT EXISTS ix_rx_offers_open ON rx_offers(state,prescription_id)")
c.commit(); c.close()
c = server.boot_db(); server.notif.install(c); rx.install(c); c.close()   # إقلاع كامل = كل الترحيلات

conn = sqlite3.connect(DB)
ok = lambda n, cond, extra="": print(("PASS " if cond else "FAIL ") + n + ("" if cond else " -> " + str(extra))) or (cond or None)
fails = []

KW = {"select", "values", "set", "if", "not", "exists", "table", "view", "temp", "temporary", "main", "with", "recursive", "on", "of"}
SKIP_TABLES = {"sqlite_master", "sqlite_sequence", "sqlite_temp_master"}
# استثناء ضيق بالأسماء بالظبط (مش أي حاجة بتبدأ بـpragma_): دي دوال جدولية مدمجة في SQLite بتقرا
# وصف السكيما، مش جداول. server.py بيستخدم pragma_table_info في استعلام واحد بدل استعلام لكل جدول
# (قايمة نقاط التعليق ١٠ ديسمبر ٢٠٢٦). أي اسم تاني — حتى لو بيبدأ بـpragma_ — يفضل محكوم عليه بالفحص.
PRAGMA_FUNCS = {"pragma_table_info", "pragma_table_list", "pragma_index_list",
                "pragma_foreign_key_list", "pragma_database_list"}
TABLE_REF = re.compile(r"\b(?:FROM|JOIN|INTO|UPDATE|REFERENCES|TABLE)\s+[\"'`\[]?([A-Za-z_][A-Za-z0-9_]*)", re.I)
CTE_DEF = re.compile(r"([A-Za-z_][A-Za-z0-9_]*)\s*(?:\([^()]*\))?\s+AS\s*\(", re.I)
COL_REF = re.compile(r"\b([A-Za-z_][A-Za-z0-9_]*)\.([A-Za-z_][A-Za-z0-9_]*)\b")

tables = {r[0] for r in conn.execute("SELECT name FROM sqlite_master WHERE type IN('table','view')")}
def cols_of(t):
    return {r[1] for r in conn.execute('PRAGMA table_info("%s")' % t)}

def refs_in(sql):
    """أسماء الجداول اللي الاستعلام بيشاور عليها (مع استثناء أسماء الـCTE والكلمات المفتاحية)."""
    ctes = {m.lower() for m in CTE_DEF.findall(sql)}
    out = set()
    for m in TABLE_REF.findall(sql):
        n = m.lower()
        if n in KW or n in ctes or len(n) == 1: continue  # حرف واحد = alias (r/s/t/a)، مش اسم جدول
        if n in PRAGMA_FUNCS: continue  # 11 ديسمبر 2026: دوال جدولية مدمجة في SQLite، مش جداول في السكيما
        out.add(n)
    return out

# ---- 2) الفحص (1): مفيش trigger/view بيشاور على جدول مش موجود ----
dangling = []
for name, typ, sql in conn.execute("SELECT name,type,sql FROM sqlite_master WHERE type IN('trigger','view') AND sql IS NOT NULL"):
    for ref in refs_in(sql):
        if ref in SKIP_TABLES: continue
        if ref not in tables: dangling.append("%s %s -> %s" % (typ, name, ref))
ok("1. كل trigger/view بيشاور على جدول موجود (مفيش اسم قديم/محذوف في السكيما)", not dangling, dangling)
if dangling: fails.append(("schema-dangling", dangling))
ok("2. مفيش أي كائن في السكيما فيه اسم جدول مؤقت من ترحيل (rx_offers_old وأمثاله)",
   not [r for r in conn.execute("SELECT name,sql FROM sqlite_master WHERE sql LIKE '%rx_offers_old%'")],
   list(conn.execute("SELECT name FROM sqlite_master WHERE sql LIKE '%rx_offers_old%'")))

# ---- 3) الفحص (2)+(3): أسماء الجداول/الأعمدة اللي الكود بيستخدمها موجودة في السكيما ----
def sql_strings(path):
    try:
        tree = ast.parse(open(path, encoding="utf-8").read())
    except SyntaxError:
        return []
    out = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str):
            out.append(node.value)
        elif isinstance(node, ast.JoinedStr):  # f-string: خُد الأجزاء الثابتة بس
            out.append("".join(v.value for v in node.values if isinstance(v, ast.Constant) and isinstance(v.value, str)))
    return [s for s in out if re.search(r"\b(SELECT|INSERT|UPDATE|DELETE)\b", s, re.I)]

# جداول بتُنشأ عند أول استخدام جوه الوحدة نفسها (CREATE TABLE IF NOT EXISTS) — مش جزء من سكيما الإقلاع
CREATE_DEF = re.compile(r"CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?[\"'`\[]?([A-Za-z_][A-Za-z0-9_]*)", re.I)
files = sorted(glob.glob("*.py") + glob.glob("core/*.py") + glob.glob("domains/*.py"))
files = [f for f in files if not os.path.basename(f).startswith("test_")]
code_defined = set()
for f in files:
    for node in ast.walk(ast.parse(open(f, encoding="utf-8").read())) if True else []:
        pass
for f in files:
    try: tree = ast.parse(open(f, encoding="utf-8").read())
    except SyntaxError: continue
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, str):
            code_defined |= {m.lower() for m in CREATE_DEF.findall(node.value)}
missing_tables, missing_cols = set(), set()
checked_tables = checked_cols = 0
for f in files:
    for s in sql_strings(f):
        for t in refs_in(s):
            if t in SKIP_TABLES or t.endswith(("_new", "_old", "_legacy")): continue
            checked_tables += 1
            if t not in tables and t not in code_defined: missing_tables.add("%s: %s" % (f, t))
        for t, col in COL_REF.findall(s):
            t, col = t.lower(), col.lower()
            if t not in tables or col == "*" or t.endswith(("_new", "_old", "_legacy")): continue
            checked_cols += 1
            if col not in cols_of(t): missing_cols.add("%s: %s.%s" % (f, t, col))

ok("3. كل جدول في استعلامات الكود موجود في السكيما النهائية (%d مرجع في %d ملف)" % (checked_tables, len(files)),
   not missing_tables, sorted(missing_tables))
if missing_tables: fails.append(("code-table", sorted(missing_tables)))
ok("4. كل «جدول.عمود» في استعلامات الكود موجود (%d مرجع)" % checked_cols, not missing_cols, sorted(missing_cols))
if missing_cols: fails.append(("code-column", sorted(missing_cols)))

# ---- 4) التحويل نفسه شغال بعد كل الترحيلات (نفس مسار الواجهة) ----
fid = conn.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (admin, "/tmp/x.png", "image/png", 1, now)).lastrowid
R = conn.execute("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at) VALUES(?,?,?,?,'pending',?)",
                 (admin, region, fid, "n", now)).lastrowid
conn.commit(); conn.close()
class H:
    def __init__(s, b=None): s.b = b or {}; s.out = None
    def body(s): return s.b
    def send(s, code, obj): s.out = (code, obj)
cc = server.db()
h = H({"provider_ids": [ph]})
rx.handle(h, cc, {"id": admin, "role": "admin"}, "POST", "/api/admin/prescriptions/%d/forward-many" % R, {})
cc.close()
ok("5. forward-many بيرجع 200 بعد كل الترحيلات (كان 500 no such table)", h.out and h.out[0] == 200, h.out)

if fails:
    print("\nFINDINGS:")
    for kind, items in fails:
        print(" -", kind)
        for i in (items if isinstance(items, list) else [items])[:40]: print("     ", i)
    sys.exit(1)
print("ALL PASSED")
