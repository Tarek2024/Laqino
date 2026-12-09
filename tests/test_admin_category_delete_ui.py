import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# زرار «حذف» التصنيفات في /admin.html كان ميت: window.delc بيستخدم CNT (const جوه
# async cats) → ReferenceError قبل أي تأكيد أو طلب، فرسالة الـ409 الحلوة عمرها ما
# كانت بتوصل للأدمن. التست ده بيدوس الزرار فعلًا في متصفح ويتأكد إن الرسالة ظاهرة.
import json, os, tempfile, threading, time, urllib.request, urllib.error
DB = tempfile.mktemp(prefix="laqino-delc-", suffix=".db"); os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-delc-up-"); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
ok = lambda n, c, x=None: print(("PASS " if c else "FAIL ") + n + ("" if c else " :: %r" % (x,))) or (c or exit(1))

def api(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, None

api("POST", "/register", {"phone": "01099990088", "name": "صيدلية", "password": "password1"})
_, lj = api("POST", "/login", {"phone": "01099990088", "password": "password1"})
ptok = lj["token"]; _, me = api("GET", "/me", None, ptok); pid = me["id"]
c = server.db(); now = int(time.time())
g = c.execute("INSERT INTO regions(name_ar,slug,level,is_active,sort) VALUES('محافظة ح','del-g','governorate',1,1)").lastrowid
c.execute("UPDATE users SET region_id=?, role='medical_provider' WHERE id=?", (g, pid))
c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,'صيدلية الحذف','pharmacy',?,'شارع','approved',?,1)", (pid, g, now))
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('products_enabled','1')")
root = c.execute("SELECT id FROM categories WHERE section='medical' AND parent_id IS NULL ORDER BY id LIMIT 1").fetchone()
if not root:
    root = (c.execute("INSERT INTO categories(section,slug,name_ar,is_active) VALUES('medical','medical','الطبي',1)").lastrowid,)
root = root[0]
full = c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,'del-full','قسم فيه منتجات',9,1)", (root, 'medical')).lastrowid
empty = c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,?,'del-empty','قسم فاضي',9,1)", (root, 'medical')).lastrowid
c.execute("INSERT INTO product_offers(provider_id,category_id,title,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,'كريم',50,1,'approved',?,?,?)", (pid, full, now, now, now))
c.commit()

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser checks (playwright not installed)"); raise SystemExit(0)
CHROME = "/usr/bin/google-chrome"
if not os.path.exists(CHROME):
    print("SKIP browser checks (no chrome binary)"); raise SystemExit(0)

def cats():
    _, l = api("GET", "/categories?all=1")
    return {x["id"] for x in (l or [])}

with sync_playwright() as p:
    b = p.chromium.launch(executable_path=CHROME, args=["--no-sandbox", "--disable-dev-shm-usage"])
    ctx = b.new_context(service_workers="block", viewport={"width": 1280, "height": 900})
    pg = ctx.new_page(); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.on("dialog", lambda d: d.accept())
    pg.goto(BASE + "/admin.html", wait_until="domcontentloaded")
    pg.wait_for_selector("#p", timeout=20000)
    pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123"); pg.click('button:has-text("دخول")')
    pg.wait_for_selector("nav button[data-k]", state="attached", timeout=15000)
    pg.click('nav button[data-k="cats"]'); pg.wait_for_timeout(1500)

    ok("قسمين الاختبار ظاهرين في الشاشة", "قسم فيه منتجات" in pg.inner_text("body") and "قسم فاضي" in pg.inner_text("body"), pg.inner_text("body")[:200])

    # 1) قسم فيه منتجات: دوسة حقيقية على «حذف» → رسالة المنع ظاهرة، مفيش حذف
    pg.evaluate("(id)=>[...document.querySelectorAll('button')].filter(b=>(b.getAttribute('onclick')||'').includes('delc('+id+')')).forEach(b=>b.click())", full)
    pg.wait_for_timeout(1200)
    body = pg.inner_text("body")
    ok("مفيش أي ReferenceError في الصفحة", not errs, errs[:3])
    ok("رسالة المنع ظاهرة على الشاشة (القسم فيه منتجات… انقل المنتجات)",
       "انقل المنتجات" in body and "قسم فيه منتجات" in body, body[:400])
    ok("القسم لسه موجود بعد المحاولة", full in cats())

    # 2) قسم فاضي: تأكيد الحذف → اتحذف فعلًا
    pg.evaluate("(id)=>[...document.querySelectorAll('button')].filter(b=>(b.getAttribute('onclick')||'').includes('delc('+id+')')).forEach(b=>b.click())", empty)
    pg.wait_for_timeout(1500)
    ok("القسم الفاضي اتحذف فعلًا", empty not in cats(), cats())
    ok("مفيش أخطاء JS لحد هنا", not errs, errs[:3])
    b.close()
print("ALL PASS")
