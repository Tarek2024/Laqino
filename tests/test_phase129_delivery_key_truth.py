import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# مفتاح طلب التوصيل (server.py) — كان بيبلع التعديل في صمت: نفس المفتاح بمحتوى مختلف بيرجّع الطلب القديم 200 duplicate،
# فالعميل فاكر تعديله اتبعت. دلوقتي نفس قاعدة طلبات الصيدلية: نفس المحتوى = نفس الطلب، محتوى مختلف = 409 يحمل الطلب الأول.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8998; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z2 = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
cust, cuid = user("01298700011"); call("POST", "/me/region", {"region_id": Z2}, cust)
def DO(drop, key, details="باب العمارة"):
    return call("POST", "/delivery/orders", {"pickup_text": "مطعم النور", "dropoff_text": drop, "details": details, "request_key": key}, cust)
cnt = lambda: sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
st, a = DO("عمارة 5 شقة 3", "dk-1")
ok("الطلب الأول اتعمل", st == 201 and a["status"] == "searching")
st, b = DO("عمارة 5 شقة 3", "dk-1")
ok("نفس المحتوى بنفس المفتاح = duplicate", st == 200 and b.get("duplicate") is True and b["id"] == a["id"])
st, c3 = DO("عمارة 7 شقة 9", "dk-1")
ex = c3.get("existing") or {}
ok("محتوى مختلف (عنوان) بترفض 409 ومش بتتبلع في صمت", st == 409 and c3.get("duplicate") is not True)
ok("الرد بيسمّي الطلب الأول ورقمه", ex.get("id") == a["id"] and str(a["id"]) in c3.get("error", ""))
ok("كلام العميل ما فيهوش «مفتاح»", "مفتاح" not in c3.get("error", ""))
ok("مافيش طلب مكرر اتعمل", cnt() == 1)
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
