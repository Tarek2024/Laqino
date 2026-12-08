import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# -*- coding: utf-8 -*-
"""مناطق التجربة على مستوى الـAPI (قرار المالك 8 ديسمبر 2026).

1) POST /api/location/resolve: نقطة القاهرة ما ترجعش «الدقي - تجربة»، وبترجع uncovered + اسم المحافظة.
2) GET /api/regions: الزائر ما يشوفش صفوف تجربة؛ الأدمن بـall=1 بيشوفها (عشان يقفلها/يصلّحها).
3) GET /api/regions: الاسم بيتبع لغة الطلب (X-Lang: ar/en).
4) POST /api/me/region: بيرفض منطقة تجربة بكود REGION_TEST، ولسه بيقبل مركز حقيقي.
"""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
PORT = 8995
BASE = "http://127.0.0.1:%d" % PORT
DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(.3)

F = []


def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c:
        F.append(n)


def call(m, p, d=None, t=None, headers=None):
    hdr = {"Content-Type": "application/json"}
    if t:
        hdr["Authorization"] = "Bearer " + t
    if headers:
        hdr.update(headers)
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, hdr, method=m)
    try:
        x = urllib.request.urlopen(r)
        b = x.read()
        try:
            return x.status, json.loads(b)
        except Exception:
            return x.status, b
    except urllib.error.HTTPError as e:
        b = e.read()
        try:
            return e.code, json.loads(b)
        except Exception:
            return e.code, b


def sql(q, *a):
    c = sqlite3.connect(DB)
    c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall()
    c.commit()
    c.close()
    return r


# ---- شجرة تجربة مطابقة للبرودكشن: الجيزة - تجربة ← الدقي - تجربة (إحداثيات الدقي الحقيقية) ----
sql("INSERT INTO regions(id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng,sort) VALUES(26,1,'governorate','eg-giz-test','الجيزة - تجربة','giza-test',1,NULL,NULL,0)")
sql("INSERT INTO regions(id,parent_id,level,slug,name_ar,name_en,is_active,lat,lng,sort) VALUES(29,26,'markaz','eg-giz-dokki-test','الدقي - تجربة','dokki-test',1,30.0381,31.2119,0)")
MK = sql("SELECT id FROM regions WHERE slug='eg-kfs-riyad'")[0]["id"]

# ---------- 1) resolve ----------
s, b = call("POST", "/location/resolve", {"lat": 30.0444, "lng": 31.2357})
ok("resolve القاهرة: 200", s == 200)
ok("resolve القاهرة ما رجّعش «الدقي - تجربة» (%s)" % (b.get("region") or {}).get("name_ar"), b["region"] is None)
ok("resolve القاهرة: state=uncovered", b["state"] == "uncovered")
ok("resolve القاهرة: محافظة القاهرة (%s)" % (b.get("governorate") or {}).get("slug"), (b.get("governorate") or {}).get("slug") == "eg-cai")
ok("resolve القاهرة: اسم المحافظة عربي", (b.get("governorate") or {}).get("name_ar") == "القاهرة")

s, b = call("POST", "/location/resolve", {"lat": 31.3148, "lng": 30.9281})
ok("resolve الرياض لسه clear على مركز الرياض", b["state"] == "clear" and b["region"]["id"] == MK)

s, b = call("POST", "/location/resolve", {"lat": 31.04, "lng": 31.38})
ok("resolve المنصورة: مش مركز بيلا (%s)" % ((b.get("region") or {}).get("name_ar")), b["region"] is None and b["state"] == "uncovered")
ok("resolve المنصورة: محافظة الدقهلية", (b.get("governorate") or {}).get("slug") == "eg-dak")

# ---------- 2) /api/regions ----------
s, b = call("GET", "/regions?parent_id=1")
ids = {r["id"] for r in b}
ok("قايمة المناطق العامة ما فيهاش «الجيزة - تجربة»", 26 not in ids)
s, b = call("GET", "/regions?parent_id=26")
ok("فروع منطقة تجربة مش ظاهرة للزائر (%r)" % (b,), b == [])

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
s, b = call("GET", "/regions?parent_id=1&all=1", None, at)
ids = {r["id"] for r in b}
ok("الأدمن بـall=1 لسه بيشوف «الجيزة - تجربة» عشان يقفلها", 26 in ids)

# ---------- 3) الاسم بلغة الطلب ----------
s, b = call("GET", "/regions?parent_id=1&all=1", None, at, {"X-Lang": "ar"})
row = [r for r in b if r["id"] == 26][0]
ok("X-Lang=ar: الاسم عربي (%s)" % row["name"], row["name"] == "الجيزة - تجربة")
s, b = call("GET", "/regions?parent_id=1&all=1", None, at, {"X-Lang": "en"})
row = [r for r in b if r["id"] == 26][0]
ok("X-Lang=en: الاسم إنجليزي (%s)" % row["name"], row["name"] == "giza-test")
s, b = call("GET", "/regions?parent_id=1", None, None, {"X-Lang": "ar"})
row = [r for r in b if r["id"] == 2][0]
ok("X-Lang=ar على محافظة بلا name_en: الاسم العربي (%s)" % row["name"], row["name"] == "كفر الشيخ")

# ---------- 4) /api/me/region ----------
call("POST", "/register", {"phone": "01000000077", "name": "t", "password": "password1"})
tok = call("POST", "/login", {"phone": "01000000077", "password": "password1"})[1]["token"]
s, b = call("POST", "/me/region", {"region_id": 29}, tok)
ok("منطقة تجربة مرفوضة على /me/region (%s %s)" % (s, b.get("code")), s == 400 and b.get("code") == "REGION_TEST")
s, b = call("POST", "/me/region", {"region_id": MK}, tok)
ok("مركز الرياض الحقيقي مقبول على /me/region", s == 200 and b.get("ok"))

print(("FAILED: %s" % F) if F else "ALL PASSED")
sys.exit(1 if F else 0)
