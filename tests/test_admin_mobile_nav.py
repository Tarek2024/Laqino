import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قائمة لوحة الإدارة على الموبايل: درج منسحب من زر ☰ في الهيدر، والمحتوى بيبدأ من أول الشاشة (360 و412)."""
import json, os, tempfile, threading, time, urllib.request, urllib.error
DB = tempfile.mktemp(prefix="laqino-nav-", suffix=".db"); os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-nav-up-"); os.environ["LAQINO_WA_VERIFY"] = "0"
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
        with urllib.request.urlopen(r, timeout=10) as x: return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, None

api("POST", "/register", {"phone": "01099990077", "name": "عميل", "password": "password1"})

# فحص ثابت: الزر موجود، والدرج مغلق افتراضيًا، والسكريم للقفل
html = open(os.path.join("static", "admin.html"), encoding="utf-8").read()
css = open(os.path.join("static", "admin-redesign.css"), encoding="utf-8").read()
js = open(os.path.join("static", "js", "admin.js"), encoding="utf-8").read()
ok("زر القائمة في الهيدر مربوط بـadmMenu", 'class="menu-btn"' in html and 'onclick="admMenu()"' in html)
ok("الدرج مخفي افتراضيًا (translateX + visibility) وينفتح بـmenu-open",
   "transform:translateX(105%)" in css and "#app.menu-open>nav{transform:none;visibility:visible" in css)
ok("سكريم القفل + Esc + إغلاق عند تكبير الشاشة",
   "#app.menu-open .adm-scrim{display:block" in css and "e.key==='Escape'" in js and "innerWidth>860" in js)

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser checks (playwright not installed)"); raise SystemExit(0)
CHROME = "/usr/bin/google-chrome"
if not os.path.exists(CHROME):
    print("SKIP browser checks (no chrome binary)"); raise SystemExit(0)
with sync_playwright() as p:
    b = p.chromium.launch(executable_path=CHROME, args=["--no-sandbox", "--disable-dev-shm-usage"])
    for w, h in ((360, 780), (390, 844), (412, 880)):
        ctx = b.new_context(service_workers="block", viewport={"width": w, "height": h})
        pg = ctx.new_page(); errs = []
        pg.on("pageerror", lambda e: errs.append(str(e)))
        pg.on("dialog", lambda d: d.accept())
        pg.goto(BASE + "/admin.html", wait_until="domcontentloaded")
        pg.wait_for_selector("#p", timeout=20000)
        pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123"); pg.click('button:has-text("دخول")')
        pg.wait_for_selector("nav button[data-k]", state="attached", timeout=15000); pg.wait_for_timeout(1200)
        st = pg.evaluate("""()=>{const q=s=>document.querySelector(s),b=e=>{const r=e.getBoundingClientRect();return{x:Math.round(r.x),y:Math.round(r.y),w:Math.round(r.width)}};
          return {nav:b(q('#app>nav')),vis:getComputedStyle(q('#app>nav')).visibility,btn:getComputedStyle(q('header.adm-top .menu-btn')).display,
                  main:b(q('#app main')),scrollX:document.documentElement.scrollWidth-innerWidth}}""")
        ok("%d: القائمة مقفولة والمحتوى بيبدأ من أول الشاشة" % w, st["vis"] == "hidden" and st["nav"]["x"] >= w and st["main"]["y"] <= 130, st)
        ok("%d: زر ☰ ظاهر ومفيش تمرير أفقي" % w, st["btn"] != "none" and st["scrollX"] <= 1, st)
        pg.click("header.adm-top .menu-btn"); pg.wait_for_timeout(450)
        op = pg.evaluate("""()=>{const q=s=>document.querySelector(s),r=q('#app>nav').getBoundingClientRect();
          return {open:q('#app').classList.contains('menu-open'),x:Math.round(r.x),w:Math.round(r.width),vis:getComputedStyle(q('#app>nav')).visibility,
                  scrim:getComputedStyle(q('.adm-scrim')).display,aria:q('header.adm-top .menu-btn').getAttribute('aria-expanded')}}""")
        ok("%d: الدرج بيفتح من الزر" % w, op["open"] and op["vis"] == "visible" and op["x"] + op["w"] <= w + 1 and op["aria"] == "true" and op["scrim"] == "block", op)
        # الدرج لازم يتسكرول لآخر عنصره: قاعدة theme.css للشريط الأفقي (overflow-y:hidden) كانت بتغلب وتخلي آخر ~200px مش بتوصلها
        sc = pg.evaluate("""()=>{const n=document.querySelector('#app>nav');return {oy:getComputedStyle(n).overflowY,sh:n.scrollHeight,ch:n.clientHeight,st:n.scrollTop}}""")
        ok("%d: الدرج قابل للتمرير رأسيًا" % w, sc["oy"] in ("auto", "scroll") and sc["sh"] > sc["ch"], sc)
        mid = pg.evaluate("()=>{const r=document.querySelector('#app>nav').getBoundingClientRect();return {x:Math.round(r.x+r.width/2),y:Math.round(r.y+r.height/2)}}")
        pg.mouse.move(mid["x"], mid["y"]); pg.mouse.wheel(0, 700); pg.wait_for_timeout(400)
        st = pg.evaluate("()=>document.querySelector('#app>nav').scrollTop")
        ok("%d: عجلة الماوس بتحرّك الدرج" % w, st > 0, st)
        end = pg.evaluate("""()=>{const n=document.querySelector('#app>nav');n.scrollTop=n.scrollHeight;
            const kids=[...n.children].filter(e=>e.getBoundingClientRect().height>4);const last=kids[kids.length-1];
            const b=last.getBoundingClientRect(),nb=n.getBoundingClientRect();
            return {st:Math.round(n.scrollTop),sh:n.scrollHeight,ch:n.clientHeight,lastTxt:(last.textContent||'').trim().slice(0,24),
                    vis:b.top>=nb.top-1&&b.bottom<=nb.bottom+1,lastBottom:Math.round(b.bottom),navBottom:Math.round(nb.bottom)}}""")
        ok("%d: آخر عنصر في الدرج بيظهر بعد التمرير لتحت" % w, end["vis"] and end["st"] > 0 and end["sh"] > end["ch"], end)
        pg.mouse.click(15, h // 2); pg.wait_for_timeout(400)
        ok("%d: الضغط بره الدرج بيقفله" % w, not pg.evaluate("()=>document.querySelector('#app').classList.contains('menu-open')"))
        pg.click("header.adm-top .menu-btn"); pg.wait_for_timeout(350)
        pg.keyboard.press("Escape"); pg.wait_for_timeout(300)
        ok("%d: Esc بيقفل الدرج" % w, not pg.evaluate("()=>document.querySelector('#app').classList.contains('menu-open')"))
        pg.click("header.adm-top .menu-btn"); pg.wait_for_timeout(350)
        pg.click('#app>nav .nav-title:has-text("الطلبات والتشغيل")'); pg.wait_for_timeout(250)
        pg.click('nav button[data-k="orders"]'); pg.wait_for_timeout(1500)
        after = pg.evaluate("""()=>({open:document.querySelector('#app').classList.contains('menu-open'),vis:getComputedStyle(document.querySelector('#app>nav')).visibility,
                                    crumb:document.querySelector('#crumb').textContent.trim(),mainY:Math.round(document.querySelector('#app main').getBoundingClientRect().y)})""")
        ok("%d: اختيار قسم بيقفل الدرج وبيفتح القسم" % w, (not after["open"]) and after["vis"] == "hidden" and "الطلبات" in after["crumb"], after)
        ok("%d: مفيش أخطاء JS" % w, not errs, errs[:2])
        ctx.close()
    for dw, dh in ((1280, 800), (1400, 900)):
        ctx = b.new_context(service_workers="block", viewport={"width": dw, "height": dh})
        pg = ctx.new_page()
        pg.goto(BASE + "/admin.html", wait_until="domcontentloaded")
        pg.wait_for_selector("#p", timeout=20000)
        pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123"); pg.click('button:has-text("دخول")')
        pg.wait_for_selector("nav button[data-k]", timeout=15000); pg.wait_for_timeout(1000)
        d = pg.evaluate("""()=>{const q=s=>document.querySelector(s);const r=q('#app>nav').getBoundingClientRect();
          return {pos:getComputedStyle(q('#app>nav')).position,vis:getComputedStyle(q('#app>nav')).visibility,btn:getComputedStyle(q('header.adm-top .menu-btn')).display,w:Math.round(r.width)}}""")
        ok("%dx%d: ديسكتوب — القائمة ظاهرة جانبية زي الأول وزر ☰ مخفي" % (dw, dh), d["pos"] == "sticky" and d["vis"] == "visible" and d["btn"] == "none" and d["w"] >= 200, d)
        ctx.close()
    b.close()
print("ALL PASS")

# خروج صريح بعد الطباعة: نفس إصلاح test_phase27 (2bb115a) — خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء
# المفسّر، فبيطلع "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
