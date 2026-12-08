import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# نطاق /api/search: كان بياخد region_id من الكويري مباشرة، فأي عميل مسجّل يقدر يبصّ على محتوى منطقة تانية
# بمجرد ما يحط الرقم في اللينك. الإصلاح: النطاق من region_scope.list_region زي كل القوايم — منطقة الحساب
# للعميل المسجّل، والهيدر/region_id للزائر والأدمن بس.
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
from urllib.parse import quote
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
def call(m, p, d=None, t=None, hd=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **(hd or {}), **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=8) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

now = int(time.time())
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
c.execute("INSERT INTO regions(id,name_ar,name_en,slug,level,parent_id,is_active) VALUES(201,'مركز الرياض','Riyadh Center','srch-a','markaz',1,1)")
c.execute("INSERT INTO regions(id,name_ar,name_en,slug,level,parent_id,is_active) VALUES(202,'مركز سيدي سالم','Sidi Salem Center','srch-b','markaz',1,1)")
c.execute("INSERT INTO specialties(id,name_ar,name_norm,name_en) VALUES(1,'باطنة','باطنه','Internal medicine')")
docB = c.execute("INSERT INTO doctors(name_ar,name_norm,name_en,specialty_id,region_id,phone,is_published,created_at,updated_at) VALUES('د. سمير الفلاح','د سمير الفلاح','Dr Samir',1,202,'01055556666',1,?,?)", (now, now)).lastrowid
c.commit(); c.close()

tA, uA = user("01090000011")
s, _ = call("POST", "/me/region", {"region_id": 201}, tA)
ok("تحديد منطقة الحساب 201", s in (200, 201))

def ids(res):
    return [r["id"] for r in ((res or {}).get("doctors") or [])]

# 1) عميل منطقة 201 يبحث وبيحط region_id=202 في الكويري: الطبيب في 202 ما يظهرش
s, res = call("GET", "/search?q=" + quote("سمير") + "&region_id=202", None, tA)
ok("region_id في الكويري بيتجاهل للعميل المسجّل (طبيب منطقة تانية مش ظاهر) (%s)" % s, s == 200 and docB not in ids(res))
# 2) نفس البحث من غير region_id: برضه مش ظاهر
s, res = call("GET", "/search?q=" + quote("سمير"), None, tA)
ok("بحث بدون region_id: برضه نطاق الحساب (%s)" % s, s == 200 and docB not in ids(res))
# 3) بعد ما العميل ينقل لمنطقة 202: الطبيب يظهر
s, _ = call("POST", "/me/region", {"region_id": 202}, tA)
ok("نقل الحساب لمنطقة 202", s in (200, 201))
s, res = call("GET", "/search?q=" + quote("سمير"), None, tA)
ok("بعد تغيير منطقة الحساب الطبيب ظاهر (%s)" % s, s == 200 and docB in ids(res))
# 4) الزائر لسه بيستخدم region_id اللي بيبعته (مفيش حساب يتحسب عليه)
s, res = call("GET", "/search?q=" + quote("سمير") + "&region_id=202")
ok("الزائر بـregion_id=202: الطبيب ظاهر (%s)" % s, s == 200 and docB in ids(res))
s, res = call("GET", "/search?q=" + quote("سمير") + "&region_id=201")
ok("الزائر بـregion_id=201: الطبيب مش ظاهر (%s)" % s, s == 200 and docB not in ids(res))

print(("ALL SEARCH SCOPE TESTS PASSED" if not F else "FAILS: %r" % (F,)))
sys.exit(1 if F else 0)
