import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""الردود بترجّع اللغتين مع بعض لكل اسم (10 ديسمبر 2026): المحل ونوعه ومنطقته.
التطبيق بيختار وقت العرض، فتغيير اللغة يعيد رسم الشاشة من غير أي طلب سيرفر.
التوافق للخلف: حقل name يفضل زي ما هو (بيتحدد بـX-Lang) فمفيش عميل قديم بيتأثر."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8987; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
F = []
def call(m, p, d=None, t=None, hdr=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    if hdr: h.update(hdr)
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + ((" :: " + str(note)) if note and not c else ""), flush=True)
    if not c: F.append(n)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    call("POST", "/me/region", {"region_id": 3}, t)
    return t

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/shops-settings", {"enabled": True}, at)
st = user("01093000051")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الاسمين", "name_en": "Two Names Restaurant",
                                    "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)

# سطر المنطقة لازم يكون عنده name_en عشان نقدر نتأكد إن اللغتين راجعين
c = sqlite3.connect(DB)
c.execute("UPDATE regions SET name_en='El Majd 55' WHERE id=?", (Z2,))
c.execute("UPDATE shop_types SET name_en='Restaurant' WHERE id=1")   # نوع المحل كمان لازم يكون له إنجليزي عشان نتحقق من الحقلين
c.commit(); c.close()

def shop_of(rows):
    if isinstance(rows, dict):
        for k in ("shops", "items", "data"):
            if isinstance(rows.get(k), list): rows = rows[k]; break
    for x in (rows or []):
        if isinstance(x, dict) and x.get("id") == sid: return x
    return None

s, rows = call("GET", "/shops?region_id=%d" % Z2)
one = shop_of(rows)
ok("المحل ظاهر في القايمة", s == 200 and one is not None, (s, str(rows)[:200]))
if one:
    ok("الاسم بالعربي موجود", one.get("name_ar") == "مطعم الاسمين", one.get("name_ar"))
    ok("الاسم بالإنجليزي موجود", one.get("name_en") == "Two Names Restaurant", one.get("name_en"))
    ok("نوع المحل بالعربي", one.get("type_name_ar"), one.get("type_name_ar"))
    ok("نوع المحل بالإنجليزي", one.get("type_name_en") == "Restaurant", one.get("type_name_en"))
    ok("المنطقة بالعربي", one.get("region_name_ar") == "المجد 55", one.get("region_name_ar"))
    ok("المنطقة بالإنجليزي", one.get("region_name_en") == "El Majd 55", one.get("region_name_en"))
    ok("name زي ما هو (إنجليزي أولًا بلا هيدر) — توافق للخلف", one.get("name") == "Two Names Restaurant", one.get("name"))

# نفس الطلب بهيدر عربي: name بيتحول عربي، والحقلين التانيين ما بيتغيروش
s2, rows2 = call("GET", "/shops?region_id=%d" % Z2, None, None, {"X-Lang": "ar"})
one2 = shop_of(rows2)
ok("بهيدر عربي: name بقى عربي", bool(one2) and one2.get("name") == "مطعم الاسمين", one2 and one2.get("name"))
ok("بهيدر عربي: الحقلين لسه موجودين زي ما هم",
   bool(one2) and one2.get("name_ar") == "مطعم الاسمين" and one2.get("name_en") == "Two Names Restaurant", one2)
print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
