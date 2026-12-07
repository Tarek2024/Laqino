import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
from ui_nav import nav_ready  # مساعد تنقل لوحة الإدارة: درج الموبايل والمجموعات
"""رجوع المتصفح/الهاتف داخل الصفحات الداخلية (محلات، لوحة المحل، لوحة الإدارة): كل شاشة داخلية تدفع مدخل سجل فيعود الرجوع للشاشة السابقة."""
import os, sys, tempfile, threading, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or sys.exit(1))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP (playwright not installed)"); sys.exit(0)
_T = tempfile.mkdtemp(prefix="lqbp-"); os.environ["LAQINO_DB"] = _T + "/t.db"; os.environ["LAQINO_UPLOADS"] = _T + "/up"; os.makedirs(_T + "/up")
sys.path.insert(0, ROOT)
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
with sync_playwright() as p:
    b = p.chromium.launch()
    def page():
        ctx = b.new_context(viewport={"width": 390, "height": 844}, locale="ar-EG", service_workers="block"); pg = ctx.new_page(); pg.errs = []
        pg.on("pageerror", lambda e: pg.errs.append(str(e))); pg.route("https://fonts.g*/**", lambda r: r.abort()); return pg
    # shops.html: فتح محل ثم الرجوع يعود لقائمة المحلات
    pg = page(); pg.goto(BASE + "/shops.html"); pg.wait_for_timeout(800)
    pg.evaluate("sopen(7)"); pg.wait_for_timeout(400)
    ok("shops: opening a shop pushes #s7", pg.evaluate("location.hash") == "#s7" and pg.evaluate("SID") == 7)
    pg.go_back(); pg.wait_for_timeout(500)
    ok("shops: device back returns to the shops list (stays on the page)", pg.evaluate("location.hash") == "" and pg.evaluate("SID") == 0 and pg.url.rstrip("/").endswith("/shops.html"))
    pg.evaluate("sopen(7)"); pg.wait_for_timeout(300); pg.evaluate("sback()"); pg.wait_for_timeout(500)
    ok("shops: in-page back button also returns to the list", pg.evaluate("SID") == 0 and pg.evaluate("location.hash") == "")
    # shop.html: تبويبات لوحة المحل
    pg = page(); pg.goto(BASE + "/shop.html"); pg.wait_for_timeout(800)
    pg.evaluate("stab('i')"); pg.evaluate("stab('o')"); pg.wait_for_timeout(300)
    ok("shop panel: tab changes push hash entries", pg.evaluate("location.hash") == "#o")
    pg.go_back(); pg.wait_for_timeout(400); ok("shop panel: back goes to previous tab (#i)", pg.evaluate("location.hash") == "#i" and pg.evaluate("TAB") == "i")
    pg.go_back(); pg.wait_for_timeout(400); ok("shop panel: back again goes to the first tab (#m)", pg.evaluate("TAB") == "m" or pg.evaluate("location.hash") in ("", "#m"))
    ok("shop panel: still on the panel page", pg.url.split("#")[0].endswith("/shop.html"))
    # admin.html: تبويبات الإدارة
    pg = page(); pg.goto(BASE + "/admin.html"); pg.wait_for_timeout(800)
    pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123"); pg.evaluate("doLogin()"); nav_ready(pg, 8000)
    pg.evaluate("gotoTab('couriers')"); pg.evaluate("gotoTab('topups')"); pg.wait_for_timeout(300)
    ok("admin: tab changes", pg.evaluate("tab") == "topups")
    pg.go_back(); pg.wait_for_timeout(400); ok("admin: back goes to previous tab", pg.evaluate("tab") == "couriers")
    pg.go_back(); pg.wait_for_timeout(400); ok("admin: back again goes to the first tab", pg.evaluate("tab") == "overview")
    ok("admin: still on the admin page", pg.url.split("#")[0].endswith("/admin.html"))
    b.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: نفس إصلاح test_phase27 (2bb115a) — خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء
# المفسّر، فبيطلع "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
