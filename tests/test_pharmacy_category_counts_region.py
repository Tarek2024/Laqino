import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# عدّاد أقسام الصيدلية لازم يخضع لنفس بوابة منطقة صفحة الصيدلية:
# مستخدم مسجّل برّا النطاق = 403 OUT_OF_REGION، واللي جوه = 200، والزائر بمنطقة = 200 وبلا منطقة = 403 REGION_REQUIRED.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)  # بورت حر: التست ما يتصادمش مع غيره
PORT = _srv.server_address[1]; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3)
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def setting(k, v): sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, v)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, slug, nm):
    s, r = call("POST", "/admin/regions", {"parent_id": pid, "level": "governorate", "slug": slug, "name_ar": nm, "is_active": True}, at)
    assert s == 201, (s, r); return r["id"]
GA = region(ROOT, "cc-region-a", "محافظة العدّاد أ")
GB = region(ROOT, "cc-region-b", "محافظة العدّاد ب")
call("POST", "/admin/products/seed-categories", {}, at)
cats = [r[0] for r in sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")]
setting("products_enabled", "1")
pt = user("01093000011"); puid = call("GET", "/me", None, pt)[1]["id"]
# صاحبة الصيدلية بقت محتاجة منطقة على حسابها كمان (8 ديسمبر: مفيش «مسموح» لحساب بلا منطقة) —
# ده واقعي: صاحبة صيدلية في GB حسابها على GB.
call("POST", "/me/region", {"region_id": GB}, pt)
call("POST", "/providers/apply", {"name_ar": "صيدلية البوابة", "region_id": GB, "address": "شارع"}, pt)
call("POST", "/admin/providers/%d/review" % puid, {"status": "approved"}, at)
for ttl in ("كريم مرطب", "شامبو اطفال"):
    s, r = call("POST", "/provider/products", {"title": ttl, "category_id": cats[0], "price": 10}, pt)
    assert s in (200, 201), (s, r)
    call("POST", "/admin/products/%d/review" % r["id"], {"status": "approved"}, at)
cin = user("01093000012"); call("POST", "/me/region", {"region_id": GB}, cin)
cout = user("01093000013"); call("POST", "/me/region", {"region_id": GA}, cout)
cno = user("01093000014")
CC = "/medical/pharmacies/%d/category-counts" % puid
PG = "/medical/pharmacies/%d" % puid

s1, r1 = call("GET", CC, None, cin)
ok("جوه النطاق: العدّاد 200 والإجمالي ٢", s1 == 200 and r1.get("total") == 2)
s2, r2 = call("GET", CC, None, cout)
ok("برّا النطاق: العدّاد 403", s2 == 403)
ok("برّا النطاق: كود OUT_OF_REGION ومنطقة الصيدلية", isinstance(r2, dict) and r2.get("code") == "OUT_OF_REGION" and r2.get("region_id") == GB)
s3, r3 = call("GET", CC + "?region_id=%d" % GB)
ok("الزائر بمنطقة الصيدلية: العدّاد 200", s3 == 200 and r3.get("total") == 2)
s3b, r3b = call("GET", CC)
ok("الزائر بلا منطقة: 403 REGION_REQUIRED", s3b == 403 and isinstance(r3b, dict) and r3b.get("code") == "REGION_REQUIRED")
s4, r4 = call("GET", CC, None, cno)
# تحديث العقد (8 ديسمبر): الحساب المسجّل بلا منطقة مش «مسموح» — بياخد REGION_REQUIRED زي الزائر،
# لأن الحالة القديمة كانت بتخلي أي حساب جديد يقرا محتوى أي منطقة.
ok("مستخدم مسجّل بلا منطقة: 403 REGION_REQUIRED", s4 == 403 and isinstance(r4, dict) and r4.get("code") == "REGION_REQUIRED")
s5, r5 = call("GET", CC, None, at)
ok("الإدارة: 200", s5 == 200 and r5.get("total") == 2)
s6, r6 = call("GET", CC, None, pt)
ok("صاحبة الصيدلية نفسها: 200", s6 == 200)

# نفس البوابة على صفحة الصيدلية (الدالة المشتركة ما غيّرتش سلوكها)
p1, q1 = call("GET", PG, None, cin)
ok("صفحة الصيدلية: جوه 200", p1 == 200 and q1.get("id") == puid)
p2, q2 = call("GET", PG, None, cout)
ok("صفحة الصيدلية: برّا 403 OUT_OF_REGION", p2 == 403 and isinstance(q2, dict) and q2.get("code") == "OUT_OF_REGION")
p3, q3 = call("GET", PG + "?region_id=%d" % GB)
ok("صفحة الصيدلية: الزائر بمنطقة الصيدلية 200", p3 == 200 and q3.get("id") == puid)
p3b, q3b = call("GET", PG)
ok("صفحة الصيدلية: الزائر بلا منطقة 403 REGION_REQUIRED", p3b == 403 and isinstance(q3b, dict) and q3b.get("code") == "REGION_REQUIRED")
p4, q4 = call("GET", PG, None, at)
ok("صفحة الصيدلية: الإدارة 200", p4 == 200)

s7, r7 = call("GET", "/medical/pharmacies/999999/category-counts", None, cout)
ok("صيدلية مش موجودة: 404 قبل فحص المنطقة (مفيش تسريب)", s7 == 404)
print(("ALL PASS" if not F else "FAILED: %s" % F))
_s.exit(0 if not F else 1)
