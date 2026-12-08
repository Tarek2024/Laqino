import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""P1 من المراجعة العدائية (8 ديسمبر 2026) — ترحيل مناطق الرياض وجيران المناطق (region_neighbors):
فحص الاعتماديات كان بيبص على عمود region_id بس، والعمود الوحيد اللي بيشاور على regions باسم تاني هو
region_neighbors.neighbor_id. صف جيرة زي (3 ← منطقة فرعية) كان غير مرئي للفحص، فالـDELETE بيرمي
IntegrityError، والعشر بيفضلوا، والعلامة مبتتكتبش، وكل إقلاع بيسجّل خطأ ترحيل.
المطلوب بعد الإصلاح: صفوف الجيران اللي على العشر بتتحذف معاهم، صفوف الجيران التانية بتفضل، والإقلاع نضيف.
"""
import os, sys, sqlite3, tempfile, time

os.environ["LAQINO_DB"] = tempfile.mktemp(prefix="laqino-rcnb-", suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-rcnb-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"
import server, region_cleanup
from testutil import seed_zones

server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]
F = []


def ok(n, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + n + ("" if cond else " :: " + str(extra)), flush=True)
    if not cond:
        F.append(n)


def sql(q, *a):
    c = sqlite3.connect(DB); c.execute("PRAGMA foreign_keys=ON"); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


def migrate():
    """مش بنخلي استثناء الترحيل يوقّع الاختبار: بنرجّعه في التقرير عشان الفشل يطلع FAIL مفهوم."""
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    c.execute("PRAGMA foreign_keys=ON")  # نفس اتصال السيرفر: ده اللي بيخلي DELETE يرمي IntegrityError
    try:
        rep = region_cleanup.migrate(c, server.audit); c.commit()
    except Exception as e:  # noqa: BLE001
        c.rollback(); rep = {"status": "exception", "error": repr(e)}
    finally:
        c.close()
    return rep


def reset_marker():
    sql("DELETE FROM settings WHERE key=?", region_cleanup.MARKER)


def zones():
    return [r[0] for r in sql("SELECT id FROM regions WHERE parent_id=3 ORDER BY id")]


def link(a, b):
    c = sqlite3.connect(DB); c.execute("PRAGMA foreign_keys=ON"); c.execute("INSERT OR IGNORE INTO region_neighbors(region_id,neighbor_id) VALUES(?,?)", (a, b)); c.commit(); c.close()


# مركز تاني (جار للمركز 3) — صف جيرة عليه لازم يفضل بعد الترحيل
_other = sql("SELECT id FROM regions WHERE slug='eg-kfs-test-neighbor-mk'")
if _other:
    OTHER = _other[0][0]
else:
    c = sqlite3.connect(DB)
    OTHER = c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active,sort) VALUES(2,'markaz','eg-kfs-test-neighbor-mk','مركز جار للاختبار',1,99)").lastrowid
    c.commit(); c.close()

Z = list(seed_zones().values())
ok("0. العشرة متزرعين تحت مركز الرياض", len(zones()) == 10 and len(Z) == 10)

# ---------- أ) العيب اللي المراجع مسكه: صف جيرة بالعمود neighbor_id بس (region_id=3 بره العشر) ----------
link(3, Z[0])          # الرياض (3) ← فرج الكبرى — غير مرئي لفحص region_id
link(OTHER, Z[1])      # المركز الجار ← المثلث — كمان غير مرئي
link(3, OTHER)         # الرياض ← المركز الجار — مالوش علاقة بالعشر ولازم يفضل
reset_marker()
rep = migrate()
ok("أ.1 الترحيل خلص (done) وحذف العشرة رغم صفوف الجيرة (%s)" % (rep.get("error") or rep["status"],),
   rep["status"] == "done" and rep["deleted"] == 10)
ok("أ.2 حذف صفّي الجيرة اللي على العشر (neighbors_deleted=2)", rep.get("neighbors_deleted") == 2, rep.get("neighbors_deleted"))
ok("أ.3 مفيش صف جيرة فاضل بيشاور على منطقة محذوفة (العمودين)",
   sql("SELECT COUNT(*) FROM region_neighbors WHERE region_id IN (%s) OR neighbor_id IN (%s)"
       % (",".join(map(str, Z)), ",".join(map(str, Z))))[0][0] == 0)
ok("أ.4 صف الجيرة بين الرياض (3) والمركز الجار فضل زي ما هو",
   sql("SELECT COUNT(*) FROM region_neighbors WHERE region_id=3 AND neighbor_id=?", OTHER)[0][0] == 1)
ok("أ.5 العشرة اتشالوا من regions", zones() == [])
ok("أ.6 العلامة اتسجلت (مش هيعيد المحاولة كل إقلاع)",
   sql("SELECT COUNT(*) FROM settings WHERE key=?", region_cleanup.MARKER)[0][0] == 1)
ok("أ.7 مفيش صف جيرة يتيم في القاعدة",
   sql("SELECT COUNT(*) FROM region_neighbors WHERE region_id NOT IN (SELECT id FROM regions) OR neighbor_id NOT IN (SELECT id FROM regions)")[0][0] == 0)
rep2 = migrate()
ok("أ.8 التشغيل التاني ما بيعملش حاجة (already)", rep2["status"] == "already", rep2["status"])

# ---------- ب) صف جيرة بالعمود region_id (كان بيوقف الترحيل 'blocked' للأبد) ----------
Z2 = list(seed_zones().values())
link(Z2[2], 3)         # منطقة فرعية ← الرياض
link(Z2[3], Z2[4])     # بين منطقتين فرعيتين
reset_marker()
rep3 = migrate()
ok("ب.1 الترحيل كمّل بدل ما يتوقف (blocked) بسبب صفوف جيران المناطق",
   rep3["status"] == "done" and rep3["deleted"] == 10, rep3)
ok("ب.2 الاتنين اتمسحوا مع العشر", rep3.get("neighbors_deleted") == 2, rep3.get("neighbors_deleted"))
ok("ب.3 العشرة اتشالوا", zones() == [])

# ---------- ج) مسار الإقلاع الحقيقي: server.init لازم يخلّص بلا خطأ في السجل ----------
Z3 = list(seed_zones().values())
link(3, Z3[4])         # الشكل اللي كان بيوقع الترحيل في مسار الإقلاع
link(Z3[5], OTHER)
reset_marker()
sql("DELETE FROM error_log WHERE path='region_cleanup.migrate'")
try:
    server.init("01000000000", "AdminPass123")
    err = None
except Exception as e:  # noqa: BLE001
    err = e
ok("ج.1 الإقلاع كمّل (%r)" % (err,), err is None)
ok("ج.2 العشرة اتحذفوا من مسار الإقلاع نفسه", zones() == [])
ok("ج.3 مفيش صف في error_log من region_cleanup.migrate (خطأ كل إقلاع اتوقف)",
   sql("SELECT COUNT(*) FROM error_log WHERE path='region_cleanup.migrate'")[0][0] == 0,
   sql("SELECT message FROM error_log WHERE path='region_cleanup.migrate'"))
ok("ج.4 صفوف الجيرة على العشر اتمسحوا في مسار الإقلاع كمان",
   sql("SELECT COUNT(*) FROM region_neighbors WHERE neighbor_id IN (%s) OR region_id IN (%s)"
       % (",".join(map(str, Z3)), ",".join(map(str, Z3))))[0][0] == 0)
ok("ج.5 صف الجيرة مع المركز الجار فضل",
   sql("SELECT COUNT(*) FROM region_neighbors WHERE region_id=3 AND neighbor_id=?", OTHER)[0][0] == 1)

print(("ALL PASS" if not F else "FAILED: %s" % F), flush=True)
sys.exit(1 if F else 0)
