import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# قرار المالك (6 ديسمبر 2026): مفيش مستوى «قرية» تحت المركز — المركز يغطي نفسه، وأي تسجيل (مندوب/صيدلية/محل) على المركز.
# الاختبار بيثبت: (1) السيرفر بيرفض إنشاء/تعديل منطقة بمستوى village، (2) مخطط القاعدة نفسه بيرفضه،
# (3) باقي المستويات (محافظة/مركز/منطقة) لسه شغالة، (4) لوحة الإدارة مبقى فيها «قرية» في أي قايمة مستويات.
import os, json, tempfile, threading, urllib.request, urllib.error, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
import time; time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
gov = 2  # كفر الشيخ (محافظة) — المركز 3 (مركز الرياض) موجود من seed الأساسي

# ---- 1) القايمة المعتمدة في الكود
ok("REGION_LEVELS مفيش فيها village", server.REGION_LEVELS == ('country', 'governorate', 'markaz', 'zone'))

# ---- 2) السيرفر بيرفض إنشاء منطقة بمستوى village
s, r = call("POST", "/admin/regions", {"parent_id": 3, "level": "village", "slug": "v-test", "name_ar": "قرية اختبار", "is_active": True}, at)
ok("إنشاء منطقة village → 400 (%s %s)" % (s, (r or {}).get("error")), s == 400)
def one(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchone()[0]; c.close(); return r
ok("مفيش صف اتخلق", one("SELECT COUNT(*) FROM regions WHERE slug='v-test'") == 0)

# ---- 3) تعديل منطقة موجودة لمستوى village مرفوض
s2, r2 = call("POST", "/admin/regions", {"parent_id": 3, "level": "zone", "slug": "z-ok", "name_ar": "منطقة سليمة", "is_active": True}, at)
ok("إنشاء منطقة zone عادي → 201", s2 == 201 and r2.get("id"))
zid = r2["id"]
s3, r3 = call("POST", "/admin/regions/%d" % zid, {"level": "village"}, at)
ok("تعديل منطقة لمستوى village → 400 (%s %s)" % (s3, (r3 or {}).get("error")), s3 == 400)
lvl = one("SELECT level FROM regions WHERE id=?", zid)
ok("المستوى ما اتغيرش في القاعدة", lvl == "zone")

# ---- 4) مخطط القاعدة نفسه بيرفض village (حتى لو حد كتب SQL مباشر)
c = sqlite3.connect(DB)
try:
    c.execute("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(3,'village','v-raw','قرية مباشرة',1)"); c.commit(); bad = True
except sqlite3.IntegrityError: bad = False
finally: c.close()
ok("مخطط regions بيرفض level='village'", bad is False)

# ---- 5) باقي المستويات شغالة: محافظة تحت الدولة، مركز تحت المحافظة، منطقة تحت المركز
ok("محافظة تحت الدولة → 201", call("POST", "/admin/regions", {"parent_id": 1, "level": "governorate", "slug": "g-x", "name_ar": "محافظة اختبار", "is_active": True}, at)[0] == 201)
ok("مركز تحت المحافظة → 201", call("POST", "/admin/regions", {"parent_id": gov, "level": "markaz", "slug": "m-x", "name_ar": "مركز اختبار", "is_active": True}, at)[0] == 201)
ok("منطقة تحت المركز → 201", call("POST", "/admin/regions", {"parent_id": 3, "level": "zone", "slug": "z-x", "name_ar": "منطقة اختبار", "is_active": True}, at)[0] == 201)

# ---- 6) لوحة الإدارة: مفيش «قرية» في أي قايمة مستويات
js = open("static/js/admin.js", encoding="utf-8").read()
ok("admin.js مفيهوش 'village'", "village" not in js)
ok("RGLV بلا مستوى قرية", "village:'قرية'" not in js and "RGLV={country:'دولة',governorate:'محافظة',markaz:'مركز',zone:'منطقة'}" in js)
ok("RGNEXT: ابن المركز مش قرية", "markaz:'village'" not in js)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
