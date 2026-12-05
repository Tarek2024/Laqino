import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# إقلاع آمن لجدول medicine_inquiries: إعادة البناء (CHECK الجديد) بتتم بالأعمدة بالاسم ومرة واحدة بس،
# ومش بتلمس جدول فيه أعمدة مش معروفة أو ناقص أعمدة أساسية. كل حالة في عملية منفصلة بقاعدة خاصة.
# الطريقة: إقلاع أول ينشئ السكيما، بعدين نرجّع الجدول لشكله القديم (CHECK حالتين و/أو ترتيب مختلف و/أو عمود زيادة)،
# وبعدين إقلاع تاني — وهو اللي بيتأكد إن المايجريشن بتعدّي من غير ما ترمي أو تضيّع صفوف.
import os, sys, json, sqlite3, tempfile, subprocess

NEW_STATUSES = ("open", "closed", "cancelled", "expired")
ROWS = [(1, 7, 3, "دواء أ", "ملاحظة أ", "open", 111), (2, 7, 3, "دواء ب", None, "answered", 222)]

LEGACY = {
    # الاسم: (DDL، أعمدة الإدخال، قيم الإدخال)
    "old_check": ("""CREATE TABLE medicine_inquiries(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL, region_id INTEGER NOT NULL,
 medicine_name TEXT NOT NULL, note TEXT, status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','answered')), created_at INTEGER NOT NULL)""",
                  "(id,customer_id,region_id,medicine_name,note,status,created_at)",
                  [(1, 7, 3, "دواء أ", "ملاحظة أ", "open", 111), (2, 7, 3, "دواء ب", None, "answered", 222)]),
    "reordered": ("""CREATE TABLE medicine_inquiries(created_at INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','answered')),
 note TEXT, medicine_name TEXT NOT NULL, region_id INTEGER NOT NULL, customer_id INTEGER NOT NULL, id INTEGER PRIMARY KEY)""",
                  "(created_at,status,note,medicine_name,region_id,customer_id,id)",
                  [(333, "open", "ملاحظة ج", "دواء ج", 3, 7, 3)]),
    "extra_column": ("""CREATE TABLE medicine_inquiries(id INTEGER PRIMARY KEY, customer_id INTEGER NOT NULL, region_id INTEGER NOT NULL,
 medicine_name TEXT NOT NULL, note TEXT, status TEXT NOT NULL DEFAULT 'open' CHECK(status IN('open','answered')), created_at INTEGER NOT NULL, extra_note TEXT)""",
                  "(id,customer_id,region_id,medicine_name,note,status,created_at,extra_note)",
                  [(1, 7, 3, "دواء أ", "ملاحظة أ", "open", 111, "محفوظ")]),
}


def child(case):
    db = tempfile.mktemp(suffix=".db")
    os.environ["LAQINO_DB"] = db
    os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
    os.environ["LAQINO_WA_VERIFY"] = "0"
    import server  # noqa: E402  (يقرأ LAQINO_DB عند الاستيراد)
    server.init("01000000000", "AdminPass123")  # إقلاع 1: سكيما جديدة (CHECK الحالات الأربعة)
    ddl, cols, vals = LEGACY[case]
    c = sqlite3.connect(db)
    c.execute("PRAGMA foreign_keys=OFF")
    c.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,created_at) VALUES(7,'01000000007','u7','h','s',1)")
    c.execute("DROP TABLE medicine_inquiries")
    c.execute(ddl)
    c.executemany("INSERT INTO medicine_inquiries" + cols + " VALUES(" + ",".join("?" * len(vals[0])) + ")", vals)
    c.commit(); c.close()
    server.init("01000000000", "AdminPass123")  # إقلاع 2: لازم يعدّي من غير استثناء
    c = sqlite3.connect(db)
    cols_now = [r[1] for r in c.execute("PRAGMA table_info(medicine_inquiries)").fetchall()]
    rows = c.execute("SELECT id,customer_id,region_id,medicine_name,note,status,created_at FROM medicine_inquiries ORDER BY id").fetchall()
    sql_now = c.execute("SELECT sql FROM sqlite_master WHERE type='table' AND name='medicine_inquiries'").fetchone()[0]
    closed_ok = True
    try:
        c.execute("INSERT INTO medicine_inquiries(id,customer_id,region_id,medicine_name,note,status,created_at) VALUES (99,7,3,'x',NULL,'closed',1)"); c.commit()
    except sqlite3.Error:
        closed_ok = False
    extra = c.execute("SELECT extra_note FROM medicine_inquiries WHERE id=1").fetchone() if "extra_note" in cols_now else None
    # مسار الانتهاء الزمني (expire_inquiries) على نفس الجدول: قاعدة اتخطّت إعادة بنائها (CHECK قديم)
    # لازم تنتهي من غير ما ترمي — الـ500 هنا هو اللي بيقع في صفحة الاستفسارات.
    c.execute("INSERT INTO medicine_inquiries(id,customer_id,region_id,medicine_name,note,status,created_at) VALUES (98,7,3,'منتهي',NULL,'open',1)")
    c.commit()
    exp_err = None; exp_status = None
    c.row_factory = sqlite3.Row  # نفس نمط اتصال السيرفر (db()) — الكود بيقرأ الأعمدة بالاسم
    try:
        server.expire_inquiries(c, now=10 ** 9)  # created_at=1 أقدم من الحد، فالاستفسار لازم ينتهي
        exp_status = c.execute("SELECT status FROM medicine_inquiries WHERE id=98").fetchone()[0]
    except Exception as ex:
        exp_err = "%s: %s" % (type(ex).__name__, ex)
    c.close()
    print(json.dumps({"case": case, "cols": cols_now, "rows": rows, "closed_ok": closed_ok,
                      "check_all": all(("'%s'" % s) in sql_now for s in NEW_STATUSES), "extra": extra,
                      "exp_status": exp_status, "exp_err": exp_err}, ensure_ascii=False))


def parent():
    def ok(name, cond):
        print(("PASS " if cond else "FAIL ") + name)
        if not cond: exit(1)
    out = {}
    for case in ("old_check", "reordered", "extra_column"):
        p = subprocess.run([sys.executable, os.path.abspath(__file__), case], capture_output=True, text=True,
                           env=dict(os.environ, LAQINO_WA_VERIFY="0"))
        line = [l for l in p.stdout.splitlines() if l.startswith("{")]
        if p.returncode != 0 or not line:
            print("FAIL boot for case %s (server.init raised)" % case)
            print(p.stdout[-800:]); print(p.stderr[-1500:]); exit(1)
        out[case] = json.loads(line[-1])
    a, b, e = out["old_check"], out["reordered"], out["extra_column"]
    ok("قديم (CHECK حالتين): الإقلاع نجح والصفوف اتحفظت، وanswered اتحوّلت closed",
       a["rows"] == [[1, 7, 3, "دواء أ", "ملاحظة أ", "open", 111], [2, 7, 3, "دواء ب", None, "closed", 222]])
    ok("قديم: الـCHECK الجديد بقى بيقبل الحالات الأربعة", a["check_all"] and a["closed_ok"])
    ok("ترتيب أعمدة مختلف: الإقلاع نجح والقيم راحت لأعمدتها الصح", b["rows"] == [[3, 7, 3, "دواء ج", "ملاحظة ج", "open", 333]])
    ok("ترتيب مختلف: الـCHECK اتحدّث كذلك", b["check_all"] and b["closed_ok"])
    ok("عمود زيادة: مفيش إعادة بناء تدميرية — العمود والبيانات لسه موجودين",
       "extra_note" in e["cols"] and e["extra"] == ["محفوظ"] and e["rows"] == [[1, 7, 3, "دواء أ", "ملاحظة أ", "open", 111]])
    ok("قاعدة حديثة: الاستفسار المنتهي بيتحول expired", a["exp_err"] is None and a["exp_status"] == "expired")
    ok("ترتيب مختلف: الانتهاء كذلك expired", b["exp_err"] is None and b["exp_status"] == "expired")
    ok("قاعدة قديمة اتخطّى بناؤها (CHECK بدون expired): الانتهاء ما بيرميش 500",
       e["exp_err"] is None and e["exp_status"] in ("closed", "cancelled", "answered"))
    print("ALL MEDICINE INQUIRIES MIGRATION TESTS PASSED")


if __name__ == "__main__":
    if len(sys.argv) > 1: child(sys.argv[1])
    else: parent()
