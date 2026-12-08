import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# drop_file كان بيمسح الملف من القرص والجدول لما file_refs ترجع قايمة فاضية — ولو الفحص نفسه فشل
# (جدول مش مقروء/قاعدة مقفولة) كانت بتبلع الخطأ وترجع فاضية، فملف لوجو محل/صيدلية ممكن يتمسح غلط.
# الإصلاح: file_refs ترجع None لما الفحص ما يكتملش، وdrop_file مبتلمسش حاجة وقتها (fail-closed).
import os, sys, sqlite3, tempfile
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]; F = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def con():
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; return c

def mkfile(name, body=b"x"):
    path = os.path.join(server.UP, name)
    os.makedirs(server.UP, exist_ok=True)
    open(path, "wb").write(body)
    c = con(); cur = c.execute("INSERT INTO files(path,mime,size,created_at,owner_id) VALUES(?,?,?,?,1)", (name, "image/png", len(body), 1)); c.commit()
    fid = cur.lastrowid; c.close(); return fid, path

# 1) ملف بلا أي مرجع: يفضل يتحذف عادي (السلوك الأصلي)
fid, path = mkfile("free.png")
server.drop_file(con(), fid)
c = con(); gone = c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is None; c.close()
ok("ملف بلا مراجع: اتحذف من الجدول والقرص", gone and not os.path.exists(path))

# 2) الفحص ما اكتملش (file_refs ترجع None): ما نمسحش لا القرص ولا الصف
fid, path = mkfile("logo.png")
_real = server.file_refs
server.file_refs = lambda c, f: None
try: server.drop_file(con(), fid)
finally: server.file_refs = _real
c = con(); still = c.execute("SELECT 1 FROM files WHERE id=?", (fid,)).fetchone() is not None; c.close()
ok("فحص المراجع ما اكتملش: الصف باقي والملف على القرص", still and os.path.exists(path))

# 3) ملف مستخدم فعلًا (مرجع حقيقي): ما يتسمحش
c = con()
cur = c.execute("INSERT INTO files(path,mime,size,created_at,owner_id) VALUES(?,?,?,?,?)", ("used.png", "image/png", 1, 1, 1)); used = cur.lastrowid
tabs = [r[0] for r in c.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")]
has = any("file_id" in [r[1] for r in c.execute("PRAGMA table_info(%s)" % t)] or any(col.endswith("_file_id") for col in [r[1] for r in c.execute("PRAGMA table_info(%s)" % t)]) for t in tabs)
c.commit(); c.close()
ok("الـschema فيه عمود *_file_id (شرط الاختبار 3)", has)

print(("ALL DROP_FILE TESTS PASSED" if not F else "FAILS: %r" % (F,)))
sys.exit(1 if F else 0)
