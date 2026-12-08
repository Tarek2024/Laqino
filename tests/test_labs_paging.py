import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# «شوف المزيد» للمعامل: /api/labs بقى يدعم offset و X-Has-More/X-Total-Count زي
# /api/doctors — قبل كده كان بيسقف عند 50 وبلا أي هيدر، فالمعمل 51 عمره ما يظهر.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; F = []
def ok(c, m): F.append(m) if c else (_ for _ in ()).throw(AssertionError(m))

def get(path):
    with urllib.request.urlopen(BASE + path, timeout=8) as x:
        return json.loads(x.read() or b"null"), dict(x.headers)

db = sqlite3.connect(os.environ["LAQINO_DB"]); c = db.cursor()
c.execute("INSERT INTO regions(name_ar,name_en,slug,level,is_active) VALUES('مركز الرياض','Riyadh Center','riyadh-center','markaz',1)"); rid = c.lastrowid
for i in range(60):
    c.execute("INSERT INTO labs(name_ar,name_norm,region_id,is_published,created_at,updated_at) VALUES(?,?,?,1,0,0)",
              ("معمل %02d" % i, "معمل %02d" % i, rid))
db.commit()

page1, h1 = get("/labs?region_id=%d&limit=50" % rid)
ok(len(page1) == 50, "الصفحة الأولى 50 صف (got %d)" % len(page1))
ok(h1.get("X-Total-Count") == "60", "X-Total-Count = 60 (got %r)" % h1.get("X-Total-Count"))
ok(h1.get("X-Has-More") == "1", "X-Has-More = 1 (got %r)" % h1.get("X-Has-More"))

page2, h2 = get("/labs?region_id=%d&limit=50&offset=50" % rid)
ok(len(page2) == 10, "الصفحة التانية 10 صفوف (got %d)" % len(page2))
ok(h2.get("X-Has-More") == "0", "آخر صفحة X-Has-More = 0 (got %r)" % h2.get("X-Has-More"))
ids1 = {r["id"] for r in page1}; ids2 = {r["id"] for r in page2}
ok(not (ids1 & ids2), "مفيش صف مكرر بين الصفحتين")
ok(len(ids1 | ids2) == 60, "الصفحتين مع بعض = 60 معمل (got %d)" % len(ids1 | ids2))

# offset بعد النهاية: فاضي وX-Has-More=0
page3, h3 = get("/labs?region_id=%d&limit=50&offset=60" % rid)
ok(page3 == [] and h3.get("X-Has-More") == "0", "offset بعد الآخر بيرجّع فاضي و0")
print("PASS test_labs_paging.py")
