import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""البحث الشامل بيرجّع المنتج مع اسم الصيدلية ورقمها (pharmacy_id) — مفيش قسم منتجات عام.
حماية من أي refactor جاي: العقد ده لازم يفضل ثابت."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error, urllib.parse
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, market
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8998; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

F = []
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

def ok(n, c, extra=""):
    print(("PASS " if c else "FAIL ") + n + (("  << " + str(extra)) if (not c and extra) else ""), flush=True)
    if not c: F.append(n)

def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
s, r = call("POST", "/admin/regions", {"parent_id": ROOT, "level": "governorate", "slug": "sp-gov", "name_ar": "محافظة المنتجات", "is_active": True}, at)
REG = r["id"]
sql("INSERT INTO settings(key,value) VALUES('products_enabled','1') ON CONFLICT(key) DO UPDATE SET value='1'")

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

pt, puid = user("01550003333")
call("POST", "/providers/apply", {"name_ar": "صيدلية البحث", "region_id": REG, "address": "شارع البحث"}, pt)
call("POST", "/admin/providers/%d/review" % puid, {"status": "approved"}, at)
call("POST", "/admin/products/seed-categories", {}, at)  # يبذر تصنيفات المنتجات الطبية لو مش موجودة
import products as _p
_c = sqlite3.connect(DB); _c.row_factory = sqlite3.Row
cat = None
for _r in _c.execute("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id").fetchall():
    if _p._med_category(_c, _r["id"]): cat = int(_r["id"]); break
_c.close()
ok("فيه تصنيف منتجات طبي صالح", cat is not None, cat)
s, prod = call("POST", "/provider/products", {"title": "بانادول ادفانس", "brand": "جلاكسو", "description": "مسكن", "category_id": cat, "price": 108}, pt)
ok("إنشاء منتج للصيدلية", s in (200, 201) and isinstance(prod, dict) and prod.get("id"), (s, prod))
pid_offer = prod.get("id")
s, _ = call("POST", "/admin/products/%d/review" % pid_offer, {"status": "approved"}, at)
ok("اعتماد المنتج", s == 200, s)
sql("UPDATE product_offers SET available=1, confirmed_at=? WHERE id=?", int(time.time()), pid_offer)

s, r = call("GET", "/search?q=" + urllib.parse.quote("بانادول") + "&region_id=" + str(REG))
items = (r.get("products") or []) if isinstance(r, dict) else []
hit = [x for x in items if x.get("id") == pid_offer]
ok("البحث بيرجّع المنتج", s == 200 and len(hit) == 1, (s, items[:2]))
ok("المنتج جاي مع pharmacy_id", bool(hit) and hit[0].get("pharmacy_id") == puid, hit[:1])
ok("المنتج جاي مع اسم الصيدلية", bool(hit) and hit[0].get("pharmacy") == "صيدلية البحث", hit[:1])
ok("مفيش قسم منتجات عام (مفتاح products_global_list مش مفعّل)", not sql("SELECT 1 FROM settings WHERE key='products_global_list' AND value='1'"))

print("FAILS:", F if F else "لا شيء", flush=True)
sys.exit(1 if F else 0)
