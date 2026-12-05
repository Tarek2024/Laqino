import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قرار المالك: القرى والعزب تحت مركز الرياض (10 مناطق) مش جزء من كود السيرفر.
# الاختبار بيثبت إن server.py مبقاش فيه أي seed ولا أي اسم من الأسماء دي، وإن صفوف الداتابيز ما بتتخلقش تلقائيًا،
# وإن بيانات الاختبار نفسها (testutil.seed_zones) لسه شغالة للاختبارات اللي محتاجة منطقة فرعية.
import os, json, tempfile, threading, urllib.request, urllib.error, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones, RIYAD_ZONES
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8995; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]

# ---- 1) مفيش seed في الكود
src = open("server.py", encoding="utf-8").read()
ok("server.py has no RIYAD_ZONES seed", "RIYAD_ZONES" not in src and "seed_riyad_zones" not in src)
VILLAGES = ("فرج الكبرى", "المثلث / البرية", "الحصفة / الثابت", "أبو مصطفى", "منشأة سلامة", "الضبعة / الرصيف", "الوزارية", "العاقولة", "بقلولة / العمران", "المجد 55")
leaks = [v for v in VILLAGES if v in src]
ok("no village name is hardcoded in server.py", leaks == [])
ok("no seed function is exported by the server module", not hasattr(server, "seed_riyad_zones") and not hasattr(server, "RIYAD_ZONES"))

# ---- 2) قاعدة جديدة نضيفة: مركز الرياض بلا أي منطقة فرعية
z = call("GET", "/regions?parent_id=3")[1]
ok("fresh DB: no zones under Riyad markaz", z == [] and sql("SELECT COUNT(*) FROM regions WHERE parent_id=3")[0][0] == 0)
ok("fresh DB: no village rows at all", sql("SELECT COUNT(*) FROM regions WHERE level='zone'")[0][0] == 0)

# ---- 3) بيانات الاختبار (testutil) بتعملهم عند الطلب وبالأسماء والأسعار الصح
seed_zones(); seed_zones()  # idempotent: النداء التاني ما يكررش
rows = call("GET", "/regions?parent_id=3")[1]
ok("testutil.seed_zones creates exactly 10 zones once", len(rows) == 10 and sorted(r["name_ar"] for r in rows) == sorted(n for _, n, _, _, _ in RIYAD_ZONES))
fees = {f["name_ar"]: f["fee"] for f in call("GET", "/admin/settings", None, at)[1]["fees"]}
ok("testutil fees match the old seed values", all(fees[n] == fee for _, n, fee, _, _ in RIYAD_ZONES))
ok("zone fee row keeps min/max", sql("SELECT MIN(min_fee),MAX(max_fee) FROM region_fees WHERE region_id IN (SELECT id FROM regions WHERE parent_id=3)")[0] == (10, 150))

print("ALL NO-RIYAD-ZONE-SEED TESTS PASSED")
