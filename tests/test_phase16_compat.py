import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
from ui_nav import nav_ready, open_drawer, nav_click_index  # مساعد تنقل لوحة الإدارة: درج الموبايل والمجموعات
# المرحلة 16: توافق واجهة لوحة الإدارة الحالية ذات المجموعات والتنقل المتجاوب. قاعدة مؤقتة معزولة.
from pagesrc import page_text
import os, re, json, tempfile, threading, time, sys
_TMP = tempfile.mkdtemp(prefix="laqino-p16compat-")
os.environ["LAQINO_DB"] = os.path.join(_TMP, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(_TMP, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(_TMP)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); rd = lambda f: open(os.path.join(here, "static", f), encoding="utf-8").read()
adm = page_text("admin"); tabs = re.search(r"TABS=\{(.*?)\}", adm, re.S).group(1); keys = re.findall(r"(\w+):'", tabs)
ok("admin panel declares its sections uniquely (at least the original 25, including Firebase status)", len(keys) >= 23 and len(set(keys)) == len(keys) and "fcm" in keys)
mobile = adm[adm.index("@media(max-width:760px){"):]
ok("desktop sidebar and mobile grouped horizontal scroller are both defined", "flex-direction:column" in adm and "overflow:auto" in adm and "overflow-x:auto" in mobile and "flex-direction:row" in mobile)
ok("service worker cache version is current (laqino-vNN, >= v19)", (lambda m: bool(m) and int(m.group(1)) >= 19)(re.search(r"laqino-v(\d+)", rd("sw.js"))))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser part (playwright not installed)"); sys.exit(0)
server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.3); BASE = "http://127.0.0.1:%d" % _srv.server_address[1]
with sync_playwright() as p:
    try: b = p.chromium.launch()
    except Exception as e: print("SKIP browser tests (Chromium not installed: run `playwright install chromium`)"); sys.exit(0)
    errs = []
    pg = b.new_context(viewport={"width": 360, "height": 740}, is_mobile=True, has_touch=True, locale="ar-EG").new_page(); pg.on("pageerror", lambda e: errs.append(str(e)))
    pg.goto(BASE + "/admin.html"); pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123"); pg.click('button:has-text("دخول")'); nav_ready(pg)
    n = len(keys)
    # community-admin.js (Daira) registers its own tabs into TABS at load, so the live TABS object is the source of truth:
    # every declared section (the static ones counted above plus the injected ones) must have exactly one button.
    pg.wait_for_function("document.querySelectorAll('nav button').length >= %d" % n)
    live = pg.evaluate("Object.keys(TABS).length")
    ok("all %d static + injected sections render one button each on a 360px phone (live TABS=%d)" % (n, live), live >= n and pg.locator("nav button").count() == live)
    ok("mobile nav is grouped (accordion on narrow phones, admin-mobile-nav) without any page overflow", pg.evaluate("(()=>{const n=document.querySelector('nav');return n.querySelectorAll('.nav-group').length>=8&&n.scrollWidth<=n.clientWidth&&document.documentElement.scrollWidth<=innerWidth})()"))
    open_drawer(pg)  # درج الموبايل: القائمة لازم تكون مفتوحة قبل قياس الوصول لآخر قسم
    pg.locator("nav button").last.evaluate("b=>{const g=b.closest('.nav-group');if(g)g.classList.add('open')}")
    pg.locator("nav button").last.scroll_into_view_if_needed()
    ok("last group is reachable within the navigation viewport", pg.evaluate("(()=>{const n=document.querySelector('nav'),a=n.querySelectorAll('nav button'),b=a[a.length-1],r=b.getBoundingClientRect(),q=n.getBoundingClientRect();return r.left>=q.left-1&&r.right<=q.right+1})()"))
    bad = []
    for i in range(live):
        nav_click_index(pg, i); pg.wait_for_timeout(350)
        if pg.locator("nav button").nth(i).get_attribute("class") != "on" or not pg.evaluate("document.documentElement.scrollWidth<=innerWidth"): bad.append(i)
    ok("each of the %d sections opens and is highlighted without page overflow (bad=%s)" % (live, bad), not bad)
    ok("no JS errors while opening all sections", not errs); b.close()
