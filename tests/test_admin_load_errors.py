import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""لوحة الإدارة ما تسكتش (7 ديسمبر 2026): كل تحميل بيانات ثانوي بيفشل لازم يقول للمستخدم،
ويفضل الشاشة شغالة. فحص ستاتيكي للمواضع المتصلحة + فحص في المتصفح بفشل مقصود (500) لكل شاشة."""
import os, re, json, tempfile, threading, time, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-silent-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

# 1) فحص ستاتيكي: الأنماط اللي كانت بتسكّت اتصلحت، والمساعد موجود
adm = open("static/js/admin.js", encoding="utf-8").read()
adm_b = open("static/js/admin-b.js", encoding="utf-8").read()
com = open("static/js/community-admin.js", encoding="utf-8").read()
ok("مساعد loadOr موجود في admin.js ومتاح للوحة", "const loadOr=async(p,msg)" in adm and "window.loadOr=loadOr" in adm)
ok("مساعد loadErr موجود في admin.js", "const loadErr=(msg,e)" in adm)
ok("مساعد _loadOr موجود في community-admin.js", "const _loadOr=async(p,msg)" in com)
SILENT = [
    (adm, "rgAll()", "catch(e){}"), (adm, "regionOpts()", "catch(e){}"),
    (adm, "admRegionTree()", "catch(_){}"), (adm, "home-campaign-targets", "catch(_){}"),
    (adm, "rx/manual-review", "catch(e){}"), (adm, "region-neighbors", "catch(e){}"),
    (adm_b, "regionOpts()", "catch(e){}"), (adm_b, "admin/shops?status=approved", "catch(e){}"),
    (com, "P+'/areas'", "catch(e){}"),
]
bad = [(frag, tail) for src, frag, tail in SILENT for m in [re.search(re.escape(frag) + r"[^\n]{0,200}?" + re.escape(tail), src)] if m]
ok("مفيش سكوت فاضي في المواضع المتصلحة (المخالف: %s)" % bad[:2], not bad)
SITES = ["loadOr(rgAll()", "loadOr(regionOpts()", "loadOr(admRegionTree()", "loadOr(api('/admin/home-campaign-targets')",
         "loadErr('تعذّر تحديث العدّادات'", "loadErr('تعذّر قراءة إعداد المراجعة اليدوية للروشتات'", "تعذّر تحديث الإشعارات"]
miss = [x for x in SITES if x not in adm]
ok("كل مواضع admin.js المتصلحة بتستخدم المساعد (الناقص: %s)" % miss, not miss)

# 2) فحص في المتصفح: فشل مقصود في كل تحميل ثانوي
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser part (playwright not installed)"); print("DONE"); raise SystemExit(0)

def boom(route, pat):
    if pat in route.request.url:
        route.fulfill(status=500, content_type="application/json", body=json.dumps({"error": "عطل مقصود في الفحص"}))
    else:
        route.continue_()

CASES = [  # (التبويب، المسار اللي بيفشل، مكان الرسالة، نص الرسالة، علامة إن الشاشة فضلت شغالة)
    ("dispatch", "/api/admin/region-neighbors", "#nbl", "تعذّر تحميل روابط المناطق", "المهل"),
    ("broadcast", "/api/admin/home-campaign-targets", "#err", "تعذّر تحميل أهداف إعلانات الرئيسية", "إشعار"),
    ("rx", "/api/admin/rx/manual-review", "#err", "تعذّر قراءة إعداد المراجعة اليدوية", "الروشتات"),
]
with sync_playwright() as p:
    try: b = p.chromium.launch()
    except Exception: print("SKIP browser tests (Chromium not installed)"); print("DONE"); raise SystemExit(0)
    for tab, pat, where, msg, screen_marker in CASES:
        pg = b.new_context(viewport={"width": 1280, "height": 900}, locale="ar-EG").new_page()
        pg.goto(BASE + "/admin.html"); pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123")
        pg.click('button:has-text("دخول")'); pg.wait_for_selector("nav button", state="attached")
        pg.route("**/api/**", lambda route, request, _p=pat: boom(route, _p))
        pg.evaluate("gotoTab('%s')" % tab)
        pg.wait_for_timeout(2000)
        err = pg.inner_text(where)
        body = pg.inner_text("#v")
        ok("%s: فشل تحميل %s بيقول للمستخدم (%r)" % (tab, pat, err[:80]), msg in err)
        ok("%s: الشاشة فضلت شغالة مش بيضاء (%r)" % (tab, body[:40].replace("\n", " ")), len(body.strip()) > 20 and screen_marker in body)
        pg.close()
    b.close()
print("DONE")
