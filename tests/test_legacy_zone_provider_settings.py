import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""صيدلية قديمة مربوطة بصف «قرية/زون» قديم: حفظ إعداداتها من لوحة الإدارة لازم يعدّي 200.

قرار المالك 6 ديسمبر شال مستوى «قرية» والزون من المستويات المسموحة عند الربط، فكان أي حفظ
(حتى تعديل الاسم الإنجليزي أو قلب سويتش التوزيع) بيرجع 400 ويقفل الصيدلية القديمة عن التعديل.
القاعدة الجديدة: القيمة المحفوظة نفسها مسموحة؛ أي تغيير لازم يكون لمستوى مسموح (محافظة/مركز)."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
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
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
Z = seed_zones()                       # صفوف zone قديمة تحت مركز الرياض
_z = sorted(Z.values()); ZONE1, ZONE2 = _z[0], _z[1]
MK = sql("SELECT id FROM regions WHERE slug='eg-kfs-riyad'")[0][0]
sql("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES('01093000001','صيدلية قديمة','x','y','medical_provider',?,?)", ZONE1, int(time.time()))
PUID = sql("SELECT id FROM users WHERE phone='01093000001'")[0][0]
sql("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.1,31.1)", PUID, "صيدلية قديمة", "pharmacy", ZONE1, "شارع قديم", int(time.time()))

# 1) نفس المنطقة المحفوظة (زون قديم) + تعديل الاسم الإنجليزي → 200
st, body = call("POST", "/admin/providers/%d/settings" % PUID, {"region_id": ZONE1, "name_en": "Old Pharmacy"}, at)
ok("حفظ صيدلية على نفس صف الزون القديم → 200 (%s %s)" % (st, body), st == 200)
ok("الاسم الإنجليزي اتحفظ فعلًا", sql("SELECT name_en FROM providers WHERE user_id=?", PUID)[0][0] == "Old Pharmacy")
ok("المنطقة ما اتغيرتش", sql("SELECT region_id FROM providers WHERE user_id=?", PUID)[0][0] == ZONE1)

# 2) نفس الحفظ من غير ما تبعت region_id خالص (الفورم القديم) → 200
st2, _ = call("POST", "/admin/providers/%d/settings" % PUID, {"distribution_enabled": 0}, at)
ok("حفظ من غير region_id (بياخد المحفوظ) → 200 (%s)" % st2, st2 == 200)

# 3) نقل لزون تاني (مش نفس المحفوظ وغير مسموح) → 400
st3, b3 = call("POST", "/admin/providers/%d/settings" % PUID, {"region_id": ZONE2}, at)
ok("نقل لزون تاني → 400 (%s %r)" % (st3, (b3 or {}).get("error")), st3 == 400)
ok("المنطقة ما اتغيرتش بعد الرفض", sql("SELECT region_id FROM providers WHERE user_id=?", PUID)[0][0] == ZONE1)

# 4) نقل لمركز (مسموح) → 200
st4, _ = call("POST", "/admin/providers/%d/settings" % PUID, {"region_id": MK}, at)
ok("نقل لمركز → 200 (%s)" % st4, st4 == 200)
ok("المنطقة بقت المركز", sql("SELECT region_id FROM providers WHERE user_id=?", PUID)[0][0] == MK)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
