# -*- coding: utf-8 -*-
"""تست قبول دائم لتسريب النطاق: بيفشل قبل الإصلاح وبينجح بعده.
يغطي الفجوة اللي سابت التسريب: gsearch._related (النسخة الرابعة) وصف «مصر» الوطني.
تشغيل: python3 tests/test_phase131_region_scope_leaks.py   (rc=0 = كله نجح)
"""
import os as _o, sys as _s, sqlite3, tempfile, time
_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # جذر المستودع (الملف في tests/)
_o.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); _o.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
_o.environ["LAQINO_WA_VERIFY"] = "0"
import server, gsearch, products, shops, region_scope
server.init("01000000000", "AdminPass123")
DB = _o.environ["LAQINO_DB"]
F = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
sql("DELETE FROM regions")
for i, p, lvl, nm in [(1, None, "country", "مصر"), (2, 1, "governorate", "محافظة أ"), (3, 2, "markaz", "مركز أ"),
                      (4, 3, "zone", "حي 1"), (5, 3, "zone", "حي 2"), (6, 1, "governorate", "محافظة ب")]:
    sql("INSERT INTO regions(id,parent_id,level,name_ar,slug,is_active) VALUES(?,?,?,?,?,1)", i, p, lvl, nm, "r%d" % i)
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
S = region_scope.scope(c, 4)
ok("scope(حي 1) بلا صف الدولة", S == [2, 3, 4])
# الفجوة الحقيقية: gsearch._related كان نسخة رابعة بتضم صف الدولة
ok("gsearch._related == region_scope.scope (مش نسخة رابعة)", gsearch._related(c, 4) == S)
ok("gsearch._related ما بيدخلش صف الدولة (1)", 1 not in gsearch._related(c, 4))
ok("products.related_regions == scope", products.related_regions(c, 4) == S)
ok("shops._related == scope", shops._related(c, 4) == S)
ok("server.region_scope_governorate == scope", server.region_scope_governorate(c, 4) == S)
now = int(time.time())
def prov(uid, nm, rid):
    sql("INSERT INTO providers(user_id,name_ar,region_id,status,kind,created_at,distribution_enabled) VALUES(?,?,?,'approved','pharmacy',?,1)", uid, nm, rid, now)
    sql("INSERT INTO provider_stock(provider_id,name_norm,medicine_name,available,price,confirmed_at) VALUES(?,?,?,1,?,?)", uid, "بنادول", "بنادول", 10.0, now)
prov(901, "صيدلية الحي", 4); prov(902, "صيدلية المحافظة", 2); prov(903, "صيدلية مصر الوطنية", 1); prov(904, "صيدلية محافظة ب", 6)
ids = lambda rows: sorted(r["id"] for r in rows)
res = gsearch.search(c, "صيدلية", 4, 50)
ok("البحث من الحي: بيشوف الحي + المحافظة الأم (%s)" % ids(res["pharmacies"]), ids(res["pharmacies"]) == [901, 902])
ok("البحث ما بيسرّبش صف مصر الوطني (%s)" % ids(res["pharmacies"]), 903 not in ids(res["pharmacies"]))
ok("البحث ما بيسرّبش محافظة تانية (%s)" % ids(res["pharmacies"]), 904 not in ids(res["pharmacies"]))
res2 = gsearch.search(c, "بنادول", 4, 50)
names = [m.get("pharmacy") for m in res2["medicines"]]
ok("بحث الأدوية بيشوف مخزون الحي والمحافظة (%s)" % names, "صيدلية الحي" in names and "صيدلية المحافظة" in names)
ok("مخزون صف مصر الوطني ما بيظهرش في بحث الأدوية (%s)" % names, "صيدلية مصر الوطنية" not in names)
c.close()
print(("ALL PASSED" if not F else "FAILED %d: %s" % (len(F), F)))
_s.stdout.flush(); _o._exit(0 if not F else 1)
