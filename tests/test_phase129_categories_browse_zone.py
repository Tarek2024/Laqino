import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# تصنيفات السوق في وضع التصفح (/api/categories?browse=1) كانت بتفلتر بـCOVER (نزول فقط)،
# فساكن حي إعلانات التصنيف كله على المركز اللي فوقه كان التصنيف يختفي من عنده.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8999; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z2 = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}["المجد 55"]; MARKAZ = 3
call("POST", "/register", {"phone": "01298700012", "name": "بائع", "password": "password1"})
seller = call("GET", "/me", None, call("POST", "/login", {"phone": "01298700012", "password": "password1"})[1]["token"])[1]["id"]
now = int(time.time())
sql("INSERT INTO categories(parent_id,section,name_ar,slug,is_active) VALUES(NULL,'souq','أثاث','athat',1)")
root = sql("SELECT id FROM categories WHERE name_ar='أثاث' ORDER BY id DESC")[0][0]
sql("INSERT INTO categories(parent_id,section,name_ar,slug,is_active) VALUES(?,'souq','كنب','konob',1)", root)
child = sql("SELECT id FROM categories WHERE name_ar='كنب' ORDER BY id DESC")[0][0]
sql("INSERT INTO listings(user_id,category_id,region_id,title,status,created_at) VALUES(?,?,?,'كنبة مستعملة','approved',?)", seller, child, MARKAZ, now)
def cats(rid): return call("GET", "/categories?browse=1&region_id=%d" % rid)[1]
ok("ساكن الحي بيشوف تصنيف إعلاناته على المركز اللي فوقه", child in [x["id"] for x in cats(Z2)])
ok("والمركز نفسه لسه شايفه", child in [x["id"] for x in cats(MARKAZ)])
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
