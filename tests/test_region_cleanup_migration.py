import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# ترحيل «حذف مناطق مركز الرياض الفرعية العشر» (region_cleanup.migrate) — قرار المالك 7 ديسمبر 2026: «شيل دول نهائي».
# المطلوب إثباته: بيحذف العشرة وأجورتها بس، ما يلمسش أي حاجة في «مركز الرياض» (3)، يتشغّل أكتر من مرة بأمان،
# وبيوقف من غير أي مسح لو لقى أي اعتمادية (محل/صيدلية/مندوب/عميل/طلب/روشتة/إعلان/دكتور/معمل/حملة/منطقة فرعية).
import os, sys, sqlite3, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, region_cleanup
from testutil import seed_zones
server.init("01000000000", "AdminPass123")
DB = os.environ["LAQINO_DB"]
F = []


def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)


def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r


def migrate():
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    try:
        rep = region_cleanup.migrate(c, server.audit); c.commit()
    finally:
        c.close()
    return rep


def reset_marker():
    sql("DELETE FROM settings WHERE key=?", region_cleanup.MARKER)


def zones():
    return [r[0] for r in sql("SELECT id FROM regions WHERE parent_id=3 ORDER BY id")]


def mk_user(phone, role, region=3):
    c = sqlite3.connect(DB)
    cur = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at,status) VALUES(?,?,?,?,?,?,?,'active')",
                    (phone, "u" + phone[-3:], "x", "y", role, region, int(time.time())))
    uid = cur.lastrowid; c.commit(); c.close(); return uid


def mk_shop(uid, region, name):
    c = sqlite3.connect(DB)
    tid = c.execute("SELECT id FROM shop_types ORDER BY id LIMIT 1").fetchone()[0]
    now = int(time.time())
    cur = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at)"
                    " VALUES(?,?,?,?,?,?,?,'approved',1,?,?)", (uid, tid, name, name, "شارع", "0100000000", region, now, now))
    sid = cur.lastrowid; c.commit(); c.close(); return sid


def mk_provider(uid, region):
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,status,created_at,distribution_enabled) VALUES(?,?,'pharmacy',?,'approved',?,1)",
              (uid, "صيدلية اختبار", region, int(time.time())))
    c.commit(); c.close()


def mk_courier(uid, region):
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,'approved',?,1,?)", (uid, region, int(time.time())))
    c.commit(); c.close()


# ---------- التهيئة: مركز الرياض فيه 5 محلات + صيدلية + مندوب، والعشرة تحتيه ----------
seed_zones()
Z = zones()
ok("العشرة متزرعين تحت مركز الرياض", len(Z) == 10)
# نفس شكل بيانات الإنتاج: 5 محلات + 9 صيدليات + 14 مندوب في «مركز الرياض» (3)
shops3 = [mk_shop(mk_user("0101000000%d" % i, "seller"), 3, "محل الرياض %d" % i) for i in range(5)]
for i in range(9):
    mk_provider(mk_user("0101000010%d" % i, "medical_provider"), 3)
for i in range(14):
    mk_courier(mk_user("0101000020%d" % i, "courier"), 3)
fees_before = sql("SELECT COUNT(*) FROM region_fees WHERE region_id IN (%s)" % ",".join(map(str, Z)))[0][0]
ok("العشرة ليهم 10 صفوف أجرة", fees_before == 10)
ok("قبل الترحيل: صفر تبعيات على العشرة", all(sql("SELECT COUNT(*) FROM %s WHERE region_id IN (%s)" % (t, ",".join(map(str, Z))))[0][0] == 0
                                        for t in ("shops", "providers", "couriers", "users")))

# ---------- 1) الترحيل العادي ----------
sql("INSERT INTO error_log(fingerprint,source,path,kind,message,region_id,count,first_seen,last_seen,status)"
    " VALUES('fp-test','server','/api/x','ValueError','خطأ قديم',?,1,?,?,'new')", Z[4], int(time.time()), int(time.time()))
reset_marker()
rep = migrate()
ok("الترحيل حذف 10 مناطق", rep["status"] == "done" and rep["deleted"] == 10)
ok("وحذف 10 صفوف أجرة معاهم", rep["fees_deleted"] == 10)
ok("العشرة اتشالوا من القاعدة", zones() == [] and sql("SELECT COUNT(*) FROM regions WHERE id IN (%s)" % ",".join(map(str, Z)))[0][0] == 0)
ok("مفيش صفوف أجرة فاضلة ليهم", sql("SELECT COUNT(*) FROM region_fees WHERE region_id IN (%s)" % ",".join(map(str, Z)))[0][0] == 0)
p3 = sql("SELECT id,name_ar,is_active,parent_id FROM regions WHERE id=3")
ok("مركز الرياض (3) لسه موجود ومفعّل", p3 == [(3, "مركز الرياض", 1, 2)])
ok("الـ5 محلات لسه في الرياض", sql("SELECT COUNT(*) FROM shops WHERE region_id=3 AND status='approved'")[0][0] == 5)
ok("الـ9 صيدليات لسه في الرياض", sql("SELECT COUNT(*) FROM providers WHERE region_id=3")[0][0] == 9)
ok("الـ14 مندوب لسه في الرياض", sql("SELECT COUNT(*) FROM couriers WHERE region_id=3")[0][0] == 14)
ok("مفيش صف يتيم بيشاور على منطقة مش موجودة",
   all(sql("SELECT COUNT(*) FROM %s WHERE region_id IS NOT NULL AND region_id NOT IN (SELECT id FROM regions)" % t)[0][0] == 0
       for t in ("shops", "providers", "couriers", "users", "region_fees")))
ok("اتسجل 10 صفوف في سجل التدقيق", sql("SELECT COUNT(*) FROM audit_log WHERE action='region.cleanup.remove_subzone'")[0][0] == 10)
ok("العلامة اتسجلت", sql("SELECT COUNT(*) FROM settings WHERE key=?", region_cleanup.MARKER)[0][0] == 1)
ok("سجل الأخطاء ما وقفش الترحيل وما اتمسحش", rep["logs_left"].get("error_log") == 1
   and sql("SELECT COUNT(*) FROM error_log WHERE fingerprint='fp-test'")[0][0] == 1)

# ---------- 2) تشغيل تاني: مفيش أي تغيير ----------
before = sql("SELECT COUNT(*) FROM regions")[0][0]
rep2 = migrate()
ok("التشغيل التاني ما بيعملش حاجة", rep2["status"] == "already" and rep2["deleted"] == 0)
ok("عدد المناطق ما اتغيرش في التشغيل التاني", sql("SELECT COUNT(*) FROM regions")[0][0] == before)

# ---------- 3) لو فيه اعتمادية: يوقف من غير أي مسح ----------
Z2 = seed_zones()  # إعادة زرع العشرة (أرقام جديدة)
Z2 = zones()
ok("العشرة رجعوا للاختبار", len(Z2) == 10)
blocked_shop = mk_shop(mk_user("01010000020", "seller"), Z2[3], "محل جوه منطقة فرعية")
reset_marker()
rep3 = migrate()
ok("وقف بسبب محل جوه منطقة فرعية", rep3["status"] == "blocked" and rep3["blocked"].get("shops") == 1)
ok("وممسحش ولا منطقة", sql("SELECT COUNT(*) FROM regions WHERE parent_id=3")[0][0] == 10)
ok("وممسحش ولا صف أجرة", sql("SELECT COUNT(*) FROM region_fees WHERE region_id IN (%s)" % ",".join(map(str, Z2)))[0][0] == 10)
ok("ومحطّش العلامة (فبيجرّب تاني بعد الإصلاح)", sql("SELECT COUNT(*) FROM settings WHERE key=?", region_cleanup.MARKER)[0][0] == 0)
sql("DELETE FROM shops WHERE id=?", blocked_shop)
rep4 = migrate()
ok("بعد شيل المحل، الترحيل كمّل", rep4["status"] == "done" and rep4["deleted"] == 10)

# ---------- 4) صف اتفعّل (مش حالة الإنتاج): بيتحذف برضه وبيتسجّل في التقرير ----------
Z3 = seed_zones(); Z3 = zones()
sql("UPDATE regions SET is_active=1 WHERE id=?", Z3[0])
reset_marker()
rep5 = migrate()
ok("الصف المفعّل ما بيوقفش الترحيل", rep5["status"] == "done" and rep5["deleted"] == 10)
ok("وبيتسجّل إنه كان مفعّل", Z3[0] in (rep5.get("active") or []))
ok("والعشرة اتشالوا", zones() == [])

# ---------- 5) عميل جوه منطقة فرعية: يوقف ----------
Z4 = seed_zones(); Z4 = zones()
cust = mk_user("01010000030", "customer", region=Z4[7])
reset_marker()
rep7 = migrate()
ok("وقف بسبب عميل في منطقة فرعية", rep7["status"] == "blocked" and rep7["blocked"].get("users") == 1)
ok("وممسحش حاجة", sql("SELECT COUNT(*) FROM regions WHERE parent_id=3")[0][0] == 10)
sql("UPDATE users SET region_id=3 WHERE id=?", cust)
rep8 = migrate()
ok("بعد ما نقلت العميل، الترحيل كمّل", rep8["status"] == "done" and rep8["deleted"] == 10)

# ---------- 6) categories.parent_id تصنيف أب مش منطقة: مايمنعش الترحيل ----------
# عطل مسكه المراجع: الفحص كان بيعدّ parent_id في كل جدول مرجع منطقة، فأي تصنيف فرعي في الإنتاج كان هيوقف التنضيف للأبد.
Z6 = seed_zones(); Z6 = zones()
reset_marker()
_c = sqlite3.connect(DB)
_parent_cat = _c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,is_active) VALUES(NULL,'medical','proof-parent-cat','تصنيف أب',1)").lastrowid
_c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,is_active) VALUES(?, 'medical','proof-child-cat','تصنيف ابن',1)", (Z6[4],))
_c.commit(); _c.close()
rep10 = migrate()
ok("تصنيف فرعي تحت تصنيف أب مايمنعش الترحيل", rep10["status"] == "done" and rep10["deleted"] == 10)
ok("والتصنيفات ما اتلمستش", sql("SELECT COUNT(*) FROM categories WHERE slug LIKE 'proof-%'")[0][0] == 2)

# ---------- 7) محل على منطقة فرعية (region_id حقيقي): يوقف ----------
Z7 = seed_zones(); Z7 = zones()
reset_marker()
_owner = mk_user("01010000040", "seller", region=Z7[2])
_c = sqlite3.connect(DB)
_tid = _c.execute("SELECT id FROM shop_types ORDER BY id LIMIT 1").fetchone()[0]
_c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',?,?)",
           (_owner, _tid, "محل تجربة", "shop-proof", "شارع", "0100", Z7[2], int(time.time()), int(time.time())))
_c.commit(); _c.close()
rep11 = migrate()
ok("محل على منطقة فرعية بيمنع الترحيل", rep11["status"] == "blocked" and rep11["blocked"].get("shops") == 1)
ok("وممسحش حاجة", len(zones()) == 10)
sql("UPDATE shops SET region_id=3 WHERE name_norm='shop-proof'")
sql("UPDATE users SET region_id=3 WHERE id=?", _owner)
rep12 = migrate()
ok("وبعد نقل المحل، الترحيل كمّل", rep12["status"] == "done" and rep12["deleted"] == 10)

# ---------- 8) فشل الترحيل مايمنعش إقلاع السيرفر (حقن فشل في مسار التشغيل الحقيقي) ----------
# العطل اللي المراجع التاني مسكه: لو migrate رمت استثناء جوه init، السيرفر كان بيرمي ويقع في crash loop على البرودكشن.
Z5 = seed_zones(); Z5 = zones()
reset_marker()
_real_migrate = region_cleanup.migrate

def _boom(*a, **k):
    raise RuntimeError("حقن فشل في الترحيل")

region_cleanup.migrate = _boom
try:
    server.init("01000000000", "AdminPass123")  # لازم يكمل من غير استثناء
    booted, boot_err = True, None
except Exception as e:
    booted, boot_err = False, e
finally:
    region_cleanup.migrate = _real_migrate
ok("فشل الترحيل مايمنعش الإقلاع: init كمّل (%s)" % (boot_err,), booted)
ok("وبيسجّل الفشل في سجل الأخطاء", sql("SELECT COUNT(*) FROM error_log WHERE path='region_cleanup.migrate'")[0][0] >= 1)
ok("والعشرة لسه مكانهم (مفيش مسح نصّي)", len(zones()) == 10)
ok("وأجورهم لسه مكانها", sql("SELECT COUNT(*) FROM region_fees WHERE region_id IN (%s)" % ",".join(str(i) for i in Z5))[0][0] == 10)
rep9 = migrate()
ok("وبعد ما الفشل اتشال، الترحيل بيكمّل عادي", rep9["status"] == "done" and rep9["deleted"] == 10)

print(("ALL PASS" if not F else "FAILED: %s" % F), flush=True)
sys.exit(1 if F else 0)
