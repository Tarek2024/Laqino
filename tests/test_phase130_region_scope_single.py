import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# نطاق المنطقة الواحد (قرار المالك: «منطق واحد عام، مش شاشة شاشة»).
# قبل التوحيد كانت نفس الخوارزمية مكتوبة 3 مرات (products.related_regions / shops._related / related() في server)
# وبنسختين سلوك: واحدة بتصعد لصف الدولة وواحدة لأ.
import os, sqlite3, tempfile
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server, products, shops, region_scope
server.init("01000000000", "AdminPass123")
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
DB = os.environ["LAQINO_DB"]
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
sql("DELETE FROM regions")
for i, p, lvl, nm in [(1, None, "country", "مصر"), (2, 1, "governorate", "محافظة أ"), (3, 2, "markaz", "مركز أ"),
                      (4, 3, "zone", "حي 1"), (5, 3, "zone", "حي 2"), (6, 1, "governorate", "محافظة ب")]:
    sql("INSERT INTO regions(id,parent_id,level,name_ar,slug,is_active) VALUES(?,?,?,?,?,1)", i, p, lvl, nm, "r%d" % i)
S = lambda rid: region_scope.scope(c, rid)
ok("الحي = نفسه + المركز + المحافظة + فروعه (بلا صف الدولة)", S(4) == [2, 3, 4])
ok("المركز = نفسه + المحافظة + كل الأحياء", S(3) == [2, 3, 4, 5])
ok("المحافظة = نفسها + مراكزها وأحياءها، ومش صف الدولة", S(2) == [2, 3, 4, 5])
ok("صف الدولة نفسه ما بيدخلش نطاق أي منطقة تحته", all(1 not in S(r) for r in (2, 3, 4, 5)))
ok("محافظة تانية ما بتشوفش محافظة غيرها", 2 not in S(6) and 6 not in S(2))
for rid in (2, 3, 4, 5, 6):
    ok("products.related_regions == scope(r%d)" % rid, products.related_regions(c, rid) == S(rid))
    ok("shops._related == scope(r%d)" % rid, shops._related(c, rid) == S(rid))
    ok("server.region_scope_governorate == scope(r%d)" % rid, server.region_scope_governorate(c, rid) == S(rid))
c.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
