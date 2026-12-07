import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""رجوع Android داخل الغلاف (طبقة الويب): صفحة تُفتح بلا سجل -> الرجوع يعود للرئيسية بدل إغلاق التطبيق. Chromium حقيقي مع Capacitor مُحاكى."""
import os, sys, tempfile, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or sys.exit(1))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP (playwright not installed)"); sys.exit(0)
_T = tempfile.mkdtemp(prefix="lqbg-"); os.environ["LAQINO_DB"] = _T + "/t.db"; os.environ["LAQINO_UPLOADS"] = _T + "/up"; os.makedirs(_T + "/up")
sys.path.insert(0, ROOT)
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
NATIVE = "window.Capacitor={isNativePlatform:()=>true,isPluginAvailable:()=>false,registerPlugin:()=>({})}"
with sync_playwright() as p:
    b = p.chromium.launch()
    def page(native=True):
        ctx = b.new_context(locale="ar-EG", service_workers="block"); pg = ctx.new_page()
        if native: pg.add_init_script(NATIVE)
        pg.route("https://fonts.g*/**", lambda r: r.abort()); return pg
    pg = page(); pg.goto(BASE + "/courier.html"); pg.wait_for_timeout(600)
    ok("native: deep page opened with no history gets a guard entry", pg.evaluate("history.length") == 3)
    pg.go_back(); pg.wait_for_timeout(900)
    ok("native: back from a deep page lands on home instead of leaving the app", pg.url.rstrip("/") == BASE)
    pg = page(); pg.goto(BASE + "/"); pg.wait_for_timeout(600)
    ok("native: home gets no guard (back from home exits as usual)", pg.evaluate("history.length") == 2)
    pg = page(False); pg.goto(BASE + "/courier.html"); pg.wait_for_timeout(600)
    ok("plain browser: no guard entry", pg.evaluate("history.length") == 2)
    pg = page(); pg.goto(BASE + "/"); pg.wait_for_timeout(400); pg.evaluate("location.href='/courier.html'"); pg.wait_for_timeout(900)
    ok("native: page reached from home keeps normal history (no extra entry)", pg.evaluate("history.length") == 3)
    pg.go_back(); pg.wait_for_timeout(500); ok("native: back returns to home", pg.url.rstrip("/") == BASE)
    b.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: نفس إصلاح test_phase27 (2bb115a) — خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء
# المفسّر، فبيطلع "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
