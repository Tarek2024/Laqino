import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قرار المالك بعد عطل 12:04 (فوليوم /data امتلى 100% والقاعدة بقت disk I/O error):
# النسخ الاحتياطي يرفض يبدأ لو المساحة الحرة أقل من الحد (100MB افتراضيًا) قبل ما يكتب أي بايت،
# وبيقلم النسخ القديمة على آخر --keep عشان الفوليوم ما يتملاش تاني.
import os, sqlite3, tempfile
import backup_restore as br

ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
tmp = tempfile.mkdtemp()
db = os.path.join(tmp, "laqino.db")
c = sqlite3.connect(db); c.execute("CREATE TABLE t(x)"); c.execute("INSERT INTO t VALUES (1)"); c.commit(); c.close()
up = os.path.join(tmp, "uploads"); os.makedirs(up, exist_ok=True)
br.DB, br.UP, br.COM = db, up, os.path.join(tmp, "community_private")
out = os.path.join(tmp, "backups")

def run(keep=3, min_free_mb=None):
    try: br.do_backup(out, keep, min_free_mb)
    except SystemExit as e: return e.code
    return 0

def archives(): return sorted(f for f in os.listdir(out) if f.endswith(".tgz")) if os.path.isdir(out) else []

# ---- 1) مساحة غير كافية: رفض صريح قبل الكتابة
code = run(min_free_mb=10 ** 9)
ok("refuses with exit 3 when free space is below the requirement", code == 3)
ok("refused run writes no archive at all", archives() == [])
ok("refused run leaves no .part file behind", not [f for f in (os.listdir(out) if os.path.isdir(out) else []) if f.endswith(".part")])

# ---- 2) مساحة كافية: النسخة تتعمل
code = run(min_free_mb=1)
ok("backs up normally when there is enough free space", code == 0 and len(archives()) == 1)

# ---- 3) التقليم: --keep يمنع التراكم
for _ in range(3): run(keep=1, min_free_mb=1)
ok("keep=1 leaves exactly one archive", len(archives()) == 1)

# ---- 4) الحد الافتراضي 100MB ومقروء من البيئة
ok("default minimum is 100MB", br.MIN_FREE_MB == 100)
os.environ["LAQINO_BACKUP_MIN_FREE_MB"] = "7"
import importlib; importlib.reload(br)
ok("minimum can be set from LAQINO_BACKUP_MIN_FREE_MB", br.MIN_FREE_MB == 7)
os.environ.pop("LAQINO_BACKUP_MIN_FREE_MB", None)

print("ALL BACKUP SPACE GUARD TESTS PASSED")
