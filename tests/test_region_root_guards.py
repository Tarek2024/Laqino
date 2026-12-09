import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""جذر المنطقة — حراستين على السيرفر بس:
1) POST /api/me/region: بيرفض صف الدولة (level='country') ويرفض أي رقم مش صحيح موجب (النص "3" والـfloat 3.0 كانوا بيقبلوا)،
   ويسيب المركز والمنطقة القديمة وأي مستوى فرعي مفعّل زي ما هو.
2) GET /api/me: لو users.region_id بيشاور على صف مش موجود في regions بيرجّع null بدل قيمة ميتة؛
   ولو الصف موجود ومقفول (is_active=0) بيسيبه زي ما هو.
قاعدة مؤقتة بالكامل، بلا أي اتصال خارجي."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

F = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); b = x.read()
        try: return x.status, json.loads(b)
        except Exception: return x.status, b
    except urllib.error.HTTPError as e:
        b = e.read()
        try: return e.code, json.loads(b)
        except Exception: return e.code, b

def sql(q, *a):
    """اتصال عادي (FK مقفول زي pysqlite الافتراضي): بيسمح بتجهيز حالات بيانات قديمة زي صف منطقة اتمسح."""
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def new_user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

def set_region(uid, rid):
    sql("UPDATE users SET region_id=? WHERE id=?", rid, uid)

def my_region(t):
    return call("GET", "/me", None, t)[1]["region_id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
COUNTRY = sql("SELECT id,level,is_active FROM regions WHERE level='country'")[0]
GOV = sql("SELECT id FROM regions WHERE slug='eg-kfs'")[0]["id"]
MK = sql("SELECT id FROM regions WHERE slug='eg-kfs-riyad'")[0]["id"]
MK2 = sql("SELECT id FROM regions WHERE slug='eg-kfs-bella'")[0]["id"]
ok("صف الدولة مفعّل ومستواه country (%d)" % COUNTRY["id"], COUNTRY["level"] == "country" and COUNTRY["is_active"] == 1)

t1, u1 = new_user("01000000001")

# ---------- 1) صف الدولة مرفوض ----------
s, b = call("POST", "/me/region", {"region_id": COUNTRY["id"]}, t1)
ok("صف الدولة: 400 (%s %s)" % (s, b), s == 400)
ok("صف الدولة: كود REGION_LEVEL", isinstance(b, dict) and b.get("code") == "REGION_LEVEL")
ok("صف الدولة: رسالة عربية واضحة", isinstance(b, dict) and "error" in b and len(str(b.get("error"))) > 5)
ok("صف الدولة: منطقة الحساب ما اتغيّرتش", my_region(t1) is None)
ok("صف الدولة: مفيش صف منطقة اتسجّل في users", sql("SELECT region_id FROM users WHERE id=?", u1)[0]["region_id"] is None)

# ---------- 2) أرقام مش صحيحة موجبة ----------
for bad in ["3", 3.0, 3.5, 0, -5, -1, True, False, None, "abc", "", [], {}, "٣"]:
    s, b = call("POST", "/me/region", {"region_id": bad}, t1)
    ok("رقم غير صالح %r: 400 REGION_INVALID (%s %s)" % (bad, s, b), s == 400 and isinstance(b, dict) and b.get("code") == "REGION_INVALID")
s, b = call("POST", "/me/region", {}, t1)
ok("بدون region_id خالص: 400 REGION_INVALID (%s %s)" % (s, b), s == 400 and b.get("code") == "REGION_INVALID")
ok("بعد كل الأرقام الغلط: منطقة الحساب لسه فاضية", my_region(t1) is None)

# ---------- 3) المركز والمنطقة القديمة والمحافظة زي ما هما ----------
s, b = call("POST", "/me/region", {"region_id": MK}, t1)
ok("مركز: 200 {'ok':True} (%s %s)" % (s, b), s == 200 and b == {"ok": True})
ok("مركز: /me بيرجّعه", my_region(t1) == MK)
s, b = call("POST", "/me/region", {"region_id": GOV}, t1)
ok("محافظة: 200 (%s %s)" % (s, b), s == 200 and b == {"ok": True})
ok("محافظة: /me بيرجّعها", my_region(t1) == GOV)
Z = legacy_zone(MK, "eg-kfs-riyad-test-zone", "منطقة اختبار قديمة", active=1)
s, b = call("POST", "/me/region", {"region_id": Z}, t1)
ok("صف منطقة قديم (level=zone) مفعّل: 200 (%s %s)" % (s, b), s == 200 and b == {"ok": True})
ok("صف منطقة قديم: /me بيرجّعه", my_region(t1) == Z)

# ---------- 4) المقفول والمش موجود زي ما هما ----------
sql("UPDATE regions SET is_active=0 WHERE id=?", MK2)
s, b = call("POST", "/me/region", {"region_id": MK2}, t1)
ok("منطقة مقفولة: 400 REGION_INACTIVE زي قبل كده (%s %s)" % (s, b), s == 400 and b.get("code") == "REGION_INACTIVE")
s, b = call("POST", "/me/region", {"region_id": 999999}, t1)
ok("منطقة مش موجودة: 400 REGION_INACTIVE زي قبل كده (%s %s)" % (s, b), s == 400 and b.get("code") == "REGION_INACTIVE")
s, b = call("POST", "/me/region", {"region_id": 10 ** 12}, t1)
ok("رقم كبير مش موجود: 400 من غير كراش (%s)" % s, s == 400)

# ---------- 5) /api/me: منطقة ميتة تبقى null ----------
t2, u2 = new_user("01000000002")
DEAD = legacy_zone(MK, "eg-kfs-riyad-dead-zone", "منطقة هتتشال", active=1)
set_region(u2, DEAD)
ok("قبل المسح: /me بيرجّع الصف", my_region(t2) == DEAD)
sql("DELETE FROM regions WHERE id=?", DEAD)
ok("الصف اتمسح فعلاً من regions", not sql("SELECT 1 FROM regions WHERE id=?", DEAD))
ok("بعد المسح: /me بيرجّع null مش رقم ميت", my_region(t2) is None)
ok("بعد المسح: القيمة الميتة لسه في users (مفيش أي كتابة/ترحيل)", sql("SELECT region_id FROM users WHERE id=?", u2)[0]["region_id"] == DEAD)

# ---------- 6) /api/me: صف مقفول موجود يفضل زي ما هو ----------
t3, u3 = new_user("01000000003")
set_region(u3, MK2)  # MK2 مقفول فوق
ok("صف مقفول موجود: /me بيرجّع نفس الرقم زي ما هو", my_region(t3) == MK2)

# ---------- 7) /api/me: شكل الرد ما اتغيّرش ----------
r = call("GET", "/me", None, t3)[1]
ok("شكل /me زي ما هو: %s" % sorted(r), sorted(r) == ["id", "name", "phone", "region_id", "role"])
t4, u4 = new_user("01000000004")
r = call("GET", "/me", None, t4)[1]
ok("حساب جديد: region_id = null", r["region_id"] is None)
set_region(u4, COUNTRY["id"])  # حساب قديم على صف الدولة قبل الإصلاح
ok("حساب قديم على صف الدولة: /me لسه بيرجّع الصف (البوابة شغل كلاينت، مش تغيير هنا)", my_region(t4) == COUNTRY["id"])

# ---------- 8) الزائر/التسجيل مش متأثرين ----------
s, b = call("POST", "/location/resolve", {"lat": 31.3, "lng": 30.9})
ok("location/resolve لسه شغال بلا تسجيل (%s)" % s, s == 200 and isinstance(b, dict) and "state" in b)
s, b = call("GET", "/regions")
ok("قايمة المناطق العامة لسه شغالة (%s)" % s, s == 200 and isinstance(b, list) and b)

print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
