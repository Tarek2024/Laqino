import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""شاشات العميل/الصيدلية/المحل/المندوب ما تسكتش (7 ديسمبر 2026).

بند (4): فشل تحميل بيانات كان بيسيب الشاشة شكلها «فاضي/مقفول» بدل ما يقول للمستخدم.
الفحص: (1) ستاتيكي إن المواضع المتفق عليها بقت بتعرض رسالة فشل، (2) في المتصفح: فشل مقصود
(500) على /api/regions?parent_id=1 → قايمة المحافظات لازم تقول إن التحميل فشل، مش تفضل فاضية.
"""
import os, re, json, tempfile, threading, time, urllib.request
T = tempfile.mkdtemp(prefix="laqino-clientload-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

idx = open("static/js/index.js", encoding="utf-8").read()
pha = open("static/js/pharmacy.js", encoding="utf-8").read()
shp = open("static/js/shop.js", encoding="utf-8").read()
cor = open("static/js/courier.js", encoding="utf-8").read()
com = open("static/js/community.js", encoding="utf-8").read()

ok("index.js: فشل تحميل المحافظات بيقول للمستخدم", "تعذّر تحميل المحافظات" in idx and "catch(e){}}" not in idx.split("api('/regions?parent_id=1')")[1][:260])
ok("pharmacy.js: فشل أصناف العرض بيقول للمستخدم مش صفوف فاضية", "تعذّر تحميل أصناف العرض" in pha)
ok("shop.js: فشل طلبات المحل بيتفرّق عن «غير مفعّل»", "_err" in shp and "تعذّر تحميل بيانات طلبات التوصيل" in shp)
ok("courier.js: فشل التحديث بيظهر بانر «بيانات قديمة» بدل السكوت", "NETERR=1;if(LST)setSec('c_top',topHtml(LST))" in cor and "تعذّر تحديث البيانات الآن" in cor)
ok("community.js: فشل تحميل بلاغاتي/تظلماتي بيقول للمستخدم", "failed.push('بلاغاتك')" in com and "تعذّر تحميل" in com)

server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser part (playwright not installed)"); print("DONE"); raise SystemExit(0)

with sync_playwright() as p:
    br = p.chromium.launch()
    pg = br.new_page()
    pg.route(re.compile(r"/api/regions\?parent_id=1.*"), lambda route, req: route.fulfill(status=500, content_type="application/json", body=json.dumps({"error": "server_down"})))
    pg.goto(BASE + "/", wait_until="domcontentloaded")
    pg.evaluate("window.openRg&&window.openRg()")
    pg.wait_for_timeout(900)
    txt = pg.eval_on_selector("#g", "el=>el.textContent") or ""
    print("   نص قايمة المحافظات وقت الفشل: %r" % txt.strip()[:80])
    ok("المتصفح: فشل تحميل المحافظات ظاهر في القايمة نفسها", "تعذّر تحميل المحافظات" in txt)
    pg.screenshot(path=os.path.join(T, "regions-fail.png"), full_page=False)
    br.close()
print("DONE")
