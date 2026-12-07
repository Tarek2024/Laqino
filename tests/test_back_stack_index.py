import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""رجوع المتصفح/الهاتف في التطبيق الرئيسي: كل تبويب يدفع مدخل سجل، والرجوع يعود للتبويب السابق ثم الرئيسية."""
import os, sys, tempfile, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or sys.exit(1))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP (playwright not installed)"); sys.exit(0)
_T = tempfile.mkdtemp(prefix="lqbs-"); os.environ["LAQINO_DB"] = _T + "/t.db"; os.environ["LAQINO_UPLOADS"] = _T + "/up"; os.makedirs(_T + "/up")
sys.path.insert(0, ROOT)
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
with sync_playwright() as p:
    b = p.chromium.launch()
    ctx = b.new_context(viewport={"width": 390, "height": 844}, locale="ar-EG", service_workers="block"); pg = ctx.new_page(); errs = []
    pg.on("pageerror", lambda e: errs.append(str(e))); pg.add_init_script("localStorage.setItem('rg','3');")
    pg.route("https://fonts.g*/**", lambda r: r.abort()); pass
    pg.goto(BASE + "/"); pg.wait_for_selector("body.app>nav"); pg.wait_for_timeout(600)
    T = lambda: pg.evaluate("tab")
    for t in (1, 2, 4): pg.evaluate("go(%d).catch(()=>0)" % t); pg.wait_for_timeout(350)
    ok("three tab changes reach tab 4", T() == 4)
    pg.go_back(); pg.wait_for_timeout(500); ok("back 1: previous tab (2), not home", T() == 2)
    pg.go_back(); pg.wait_for_timeout(500); ok("back 2: previous tab (1)", T() == 1)
    pg.go_back(); pg.wait_for_timeout(500); ok("back 3: home only when nothing is behind", T() == 0)
    pg.go_forward(); pg.wait_for_timeout(500); ok("forward returns to tab 1", T() == 1)
    pg.evaluate("go(3).catch(()=>0)"); pg.wait_for_timeout(350); pg.evaluate("go(0).catch(()=>0)"); pg.wait_for_timeout(600)
    ok("explicit go(0) (home button) lands on home and clears the stack", T() == 0 and pg.evaluate("history.state===null"))
    pg.evaluate("go(2).catch(()=>0)"); pg.wait_for_timeout(350); pg.go_back(); pg.wait_for_timeout(500)
    ok("stack works again after returning home", T() == 0)
    ok("no JS errors", not errs)
    b.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: نفس إصلاح test_phase27 (2bb115a) — خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء
# المفسّر، فبيطلع "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
