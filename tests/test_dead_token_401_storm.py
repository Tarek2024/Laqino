import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""عاصفة 401 في سجل الأخطاء (10 ديسمبر 2026): التوكن الميت كان بيفضل في التخزين.

المشكلة: جرس الإشعارات كان بيشيل التوكن من متغيّر في الذاكرة بس عند 401، وملف تفضيلات
الحساب كان بيرجّع null ويسيبه في localStorage. النتيجة: كل تحميل صفحة بيقرا نفس التوكن
الميت ويضرب 401 من جديد — للأبد — فالسجل يتلى بمئات الـ401 من نفس العميل.

الفحص ده بيشغّل السيرفر والمتصفح الحقيقيين:
1. نحمّل الصفحة وتوكن ميت في localStorage → لازم يحصل 401 (البداية الطبيعية).
2. بعد الـ401 التوكن لازم يتشال من localStorage نفسه، مش من الذاكرة بس.
3. وبعد ما يتشال، مفيش طلبات 401 جديدة بتفضل تتراوح على نفس الصفحة.
4. تحميل تاني لنفس الصفحة (والتوكن مشيل خلاص) → صفر 401.
5. وصفحة تانية (المحل) → صفر 401.
6. تاب فيه توكن إدارة سليم (sessionStorage['at']) وتوكن عميل ميت (localStorage['t']):
   الميت بيتشال، والسليم بيفضل — مفيش قفل لإدارة من غير سبب.

ملاحظة للمشرف: الاستنى هنا بـ wait_for_timeout مش time.sleep، لأن time.sleep بيوقف
حلقة أحداث Playwright فالأحداث (الردود) مش بتتسلّم إلا مع أول أمر لـ Playwright.
"""
import os, sys, json, tempfile, threading, time, socket, urllib.request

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
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)

F = []
RESULTS = []


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c:
        F.append(n)


def watch(page, bucket):
    def on_resp(r):
        if "/api/" in r.url and r.status == 401:
            bucket.append(r.url.replace(BASE, ""))

    page.on("response", on_resp)


def login(phone, password):
    req = urllib.request.Request(
        BASE + "/api/login",
        data=json.dumps({"phone": phone, "password": password}).encode(),
        headers={"Content-Type": "application/json"},
    )
    return json.loads(urllib.request.urlopen(req, timeout=10).read())["token"]


with sync_playwright() as pw:
    br = pw.chromium.launch()
    ctx = br.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    # التوكن الميت بيتحط مرة واحدة بس: العلامة __seeded_dead بتمنع إعادة حقنه في التحميل التاني
    ctx.add_init_script(
        "try{if(!localStorage.getItem('__seeded_dead')){"
        "localStorage.setItem('t','dead-token-from-an-old-session');"
        "localStorage.setItem('__seeded_dead','1')}}catch(e){}"
    )
    pg = ctx.new_page()
    first = []
    watch(pg, first)
    pg.goto(BASE + "/", wait_until="domcontentloaded")
    # نستنى أول 401 (الطلب بيطلع مع تحميل الصفحة) — wait_for_timeout بيسلّم أحداث المتصفح
    for _ in range(60):
        if first:
            break
        pg.wait_for_timeout(200)
    ok("a dead token in storage does produce 401s (that is the storm's start)", bool(first), first[:4])

    cleared = None
    for _ in range(40):
        cleared = pg.evaluate("() => { try { return localStorage.getItem('t'); } catch (e) { return 'ERR'; } }")
        if not cleared:
            break
        pg.wait_for_timeout(150)
    ok("after the 401 the dead token is removed from localStorage itself", not cleared, repr(cleared))

    # بعد الشيل: مفيش 401 جديد بيفضل يتراوح على نفس الصفحة
    settled = len(first)
    pg.wait_for_timeout(3000)
    ok("no new 401s keep coming on the same page after the token is dropped", len(first) == settled,
       first[settled:settled + 6])

    # تحميل تاني: التوكن مشيل، فمافيش 401 جديد
    second = []
    watch(pg, second)
    pg.goto(BASE + "/", wait_until="domcontentloaded")
    pg.wait_for_timeout(6000)
    ok("second page load sends no 401 at all", not second, second[:6])

    # ونفس الحكاية على صفحة تانية (المحل)
    third = []
    pg2 = ctx.new_page()
    watch(pg2, third)
    pg2.goto(BASE + "/shop.html", wait_until="domcontentloaded")
    pg2.wait_for_timeout(4000)
    ok("other pages do not start a new 401 storm either", not third, third[:6])

    # تاب فيه توكن إدارة سليم في sessionStorage['at'] + توكن عميل ميت في localStorage['t']:
    # لازم الميت يتشال والسليم يفضل (مفيش قفل إدارة من غير سبب)
    admin_tok = login("01000000000", "AdminPass123")
    pg3 = ctx.new_page()
    pg3.goto(BASE + "/offline.html", wait_until="domcontentloaded")
    pg3.evaluate(
        "(tk) => { sessionStorage.setItem('at', tk); localStorage.setItem('t', 'dead-token-2'); }",
        admin_tok,
    )
    pg3.goto(BASE + "/", wait_until="domcontentloaded")
    pg3.wait_for_timeout(6000)
    kept_at = pg3.evaluate("() => { try { return sessionStorage.getItem('at'); } catch (e) { return 'ERR'; } }")
    dead_t = pg3.evaluate("() => { try { return localStorage.getItem('t'); } catch (e) { return 'ERR'; } }")
    ok("a valid admin token in the same tab survives a dead customer token", kept_at == admin_tok,
       (kept_at or "")[:12])
    ok("and the dead customer token is still dropped in that tab", not dead_t, repr(dead_t))
    br.close()

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F:
        print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
