import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""المرفق اللي ما بيرجعش: «مرفق غير متاح» بدل أيقونة صورة مكسورة (10 ديسمبر 2026).

الصور المحمية في لوحة الإدارة ولوحة الصيدلية بتتحمّل بطلبات فيها توكن. لما الطلب يفشل
(500/403) كانت الأيقونة بتفضل مكسورة بصمت. الفحص ده بيوقّف مسار الصورة نفسه ويتأكد إن
المستخدم بيشوف نص واضح، وإن مفيش خطأ سكريبت.
"""
import os, sys, json, base64, tempfile, threading, time, socket, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser checks (playwright not installed)")
    sys.exit(0)

server.init("01000000000", "AdminPass123")
_s = socket.socket(); _s.bind(("127.0.0.1", 0)); PORT = _s.getsockname()[1]; _s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)
F, RESULTS = [], []


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c: F.append(n)


def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=10); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


PNG = base64.b64encode(bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c4890000000a49444154789c6360000002000100ffff03000006000557bfabd40000000049454e44ae426082")).decode()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/register", {"phone": "01095550000", "name": "صيدلية", "password": "password1"})
pt = call("POST", "/login", {"phone": "01095550000", "password": "password1"})[1]["token"]
pid = call("POST", "/medical/pharmacies/apply", {"name_ar": "صيدلية الاختبار", "address": "شارع 1", "region_id": 3, "phone": "01012345678"}, pt)[1].get("id")
if pid: call("POST", "/admin/medical/pharmacies/%d/review" % pid, {"status": "approved"}, at)
fid = call("POST", "/files", {"data": PNG}, pt)[1].get("id")
st, prod = call("POST", "/provider/products", {"title": "منتج بصورة", "category": "تجميل", "price": 50, "images": [fid] if fid else []}, pt)

FAILIMG = {"status": 500, "content_type": "application/json", "body": json.dumps({"error": "تعذّر", "code": "server_error"})}
with sync_playwright() as pw:
    br = pw.chromium.launch()
    ctx = br.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    ctx.add_init_script("try{sessionStorage.setItem('at', %s)}catch(e){}" % json.dumps(at))
    pg = ctx.new_page()
    errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.route("**/api/medical/products/*/images/*", lambda r: r.fulfill(**FAILIMG))
    pg.goto(BASE + "/admin.html", wait_until="domcontentloaded")
    pg.wait_for_timeout(2500)
    pg.evaluate("() => { try { go('products') } catch(e) { } }")
    pg.wait_for_timeout(2500)
    body = pg.inner_text("body")
    ok("a product image that fails to load shows «مرفق غير متاح»", "مرفق غير متاح" in body, body[:300])
    ok("no script errors while the image failed", not errs, errs[:2])
    br.close()

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F: print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
