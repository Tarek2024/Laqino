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


def _png(w=8, h=8):
    """صورة PNG حقيقية 8×8: الصورة المصغّرة (1×1) بيرفضها السيرفر لأنه بيمسح الميتاداتا وبيعتبارها تالفة."""
    import struct, zlib
    raw = b''.join(b'\x00' + bytes([200, 10, 10]) * w for _ in range(h))
    def ch(t, d): return struct.pack('>I', len(d)) + t + d + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    return b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw)) + ch(b'IEND', b'')
PNG = base64.b64encode(_png()).decode()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/register", {"phone": "01095550000", "name": "صيدلية", "password": "password1"})
pt = call("POST", "/login", {"phone": "01095550000", "password": "password1"})[1]["token"]
# تقديم الصيدلية: المسار الحقيقي /api/providers/apply (بيرجع 201 من غير id)،
# والاعتماد بيتم على رقم المستخدم مش رقم الصيدلية — المسار القديم في التست كان غلط وردّ 404.
import sqlite3
_r = sqlite3.connect(os.environ["LAQINO_DB"]).execute("SELECT id FROM regions WHERE is_active=1 ORDER BY id LIMIT 1").fetchone()
RID = _r[0] if _r else 1
apid = call("GET", "/me", None, pt)[1].get("id")
ast = call("POST", "/providers/apply", {"name_ar": "صيدلية الاختبار", "address": "شارع 1", "region_id": RID}, pt)[0]
if ast not in (201, 409): print("APPLY_FAILED", ast)
if apid: call("POST", "/admin/providers/%d/review" % apid, {"status": "approved"}, at)
# رفع الصورة: مسار الصور هو /listings/images (نفس اللي شاشة الصيدلية بتستعمله)
fid = call("POST", "/listings/images", {"data": PNG}, pt)[1].get("id")
# تصنيف طبي: بيئة التست بتبدأ بلا تصنيفات طبية (بيتم تفعيلها من الإدارة)، فبنعمل واحد مباشرة
# بنفس طريقة tests/test_admin_category_images.py — المطلوب هنا صورة منتج، مش اختبار التصنيفات.
_dbc = sqlite3.connect(os.environ["LAQINO_DB"])
_dbc.execute("INSERT OR IGNORE INTO categories(section,slug,name_ar,is_active) VALUES('medical','medical','الطبي',1)")
_root = _dbc.execute("SELECT id FROM categories WHERE slug='medical'").fetchone()[0]
_dbc.execute("INSERT OR IGNORE INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,'img-skin','عناية بالبشرة',5,1)", (_root, 'medical'))
cat_id = _dbc.execute("SELECT id FROM categories WHERE slug='img-skin'").fetchone()[0]
_dbc.commit(); _dbc.close()
st, prod = call("POST", "/provider/products", {"title": "منتج بصورة", "category_id": cat_id, "price": 50, "image_file_ids": [fid] if fid else []}, pt)
if st != 200: print("PRODUCT_FAILED", st, str(prod)[:120], flush=True)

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
    pg.evaluate("() => gotoTab('products')")
    pg.wait_for_timeout(2500)
    body = pg.inner_text("body")
    ok("a product image that fails to load shows «مرفق غير متاح»", "مرفق غير متاح" in body, body[:300])
    ok("no script errors while the image failed", not errs, errs[:2])
    # نفس الفحص على شاشة الصيدلية نفسها (pharmacy.js) — الكود اتعدّل في الملفين
    ctx2 = br.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    ctx2.add_init_script("try{localStorage.setItem('t', %(t)s);localStorage.setItem('rg', '%(r)s')}catch(e){}" % {"t": json.dumps(pt), "r": RID})
    pg2 = ctx2.new_page()
    errs2 = []
    pg2.on("pageerror", lambda e: errs2.append(str(e)))
    pg2.route("**/api/medical/products/*/images/*", lambda r: r.fulfill(**FAILIMG))
    pg2.goto(BASE + "/pharmacy.html", wait_until="domcontentloaded")
    pg2.wait_for_timeout(3000)
    pg2.evaluate("() => ptab('p')")   # تبويب «المنتجات» في لوحة الصيدلية
    pg2.wait_for_timeout(3000)
    body2 = pg2.inner_text("body")
    ok("شاشة الصيدلية كذلك بتعرض «مرفق غير متاح»", "مرفق غير متاح" in body2, body2[:300])
    ok("no script errors on the pharmacy screen", not errs2, errs2[:2])
    br.close()

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F: print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
