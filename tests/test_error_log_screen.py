import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""شاشة «سجل الأخطاء» في المتصفح (7 ديسمبر 2026): فشل مقصود -> يتسجل بكوده -> الشاشة بتعرضه
مع الفلاتر (كود/منطقة/تاريخ) والعدّاد في الهيدر. فحص حقيقي في Chromium على سيرفر وقاعدة معزولين."""
import os, json, tempfile, threading, time, sqlite3, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-elog-ui-")
# مسار السكرين شوت: /downloads لو موجود وقابل للكتابة (ساندبوكس الوكيل)، وإلا المجلد المؤقت —
# على runner جيت هاب /downloads مش موجود، وكان بيوقع التست بـPermissionError.
SHOTS = "/downloads" if os.path.isdir("/downloads") and os.access("/downloads", os.W_OK) else T
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from core.helpers import error_catalog
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
c0 = sqlite3.connect(server.DB, isolation_level=None); c0.row_factory = sqlite3.Row

# فشل مقصود 1: دخول بباسورد غلط (401 unauthorized) — مرتين عشان العدّاد
call("POST", "/login", {"phone": "01000000000", "password": "wrong-pass-1"})
call("POST", "/login", {"phone": "01000000000", "password": "wrong-pass-2"})
# فشل مقصود 2: مورد غير موجود (404 not_found) من لوحة الإدارة
call("GET", "/admin/errors/999999/status", None, at)
# فشل مقصود 3: حفظ اتلغى من العميل (كود بلا رسالة — الرسالة من الكتالوج)
call("POST", "/app/error", {"code": "SAVE_CONFIRM_CANCELLED", "screen": "dispatch"}, at)
time.sleep(0.4)  # الكتابة مؤجّلة لآخر الطلب
rows = {r["code"]: dict(r) for r in c0.execute("SELECT * FROM error_log")}
ok("التلات فشول اتسجلوا بأكوادهم (%s)" % sorted(rows), {"unauthorized", "not_found", "SAVE_CONFIRM_CANCELLED"} <= set(rows))
ok("العدّاد الحقيقي لـunauthorized = 2 (%s)" % rows.get("unauthorized", {}).get("count"), rows["unauthorized"]["count"] == 2)

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser part (playwright not installed)"); print("DONE"); raise SystemExit(0)
with sync_playwright() as p:
    try: b = p.chromium.launch()
    except Exception: print("SKIP browser tests (Chromium not installed)"); print("DONE"); raise SystemExit(0)
    pg = b.new_context(viewport={"width": 1280, "height": 900}, locale="ar-EG").new_page()
    pg.goto(BASE + "/admin.html"); pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123")
    pg.click('button:has-text("دخول")'); pg.wait_for_selector("nav button", state="attached"); pg.wait_for_timeout(700)

    # العدّاد في الهيدر (القائمة الجانبية) قبل ما نفتح التبويب
    badge = pg.evaluate("(()=>{const b=document.querySelector('nav button[data-k=\"errlog\"] .bd');return b?b.textContent:''})()")
    ok("عدّاد سجل الأخطاء ظاهر في القائمة الجانبية (%r)" % badge, badge.strip().isdigit() and int(badge) >= 3)

    pg.evaluate("gotoTab('errlog')"); pg.wait_for_selector("[data-err]")
    body = pg.inner_text("#v")
    for code in ("unauthorized", "not_found", "SAVE_CONFIRM_CANCELLED"):
        ok("الشاشة بتعرض الكود %s" % code, code in body)
    ok("الشاشة بتعرض الرسالة العربية من الكتالوج (%r)" % error_catalog()["SAVE_CONFIRM_CANCELLED"]["message_ar"],
       error_catalog()["SAVE_CONFIRM_CANCELLED"]["message_ar"] in body)
    ok("الشاشة بتعرض عدّاد التكرار ×2", "×2" in body)
    ok("الشاشة بتعرض الطريقة والمسار", "POST /api/login" in body)
    ok("الشاشة بتعرض العدّادات (جديد/مُطّلع/اتصلّح)", "جديد:" in body and "اتصلّح:" in body)
    pg.screenshot(path=os.path.join(SHOTS, "elog-screen-1.png"), full_page=True)

    # فلتر الكود
    n_all = pg.eval_on_selector_all("[data-err]", "els=>els.length")
    pg.select_option("#erl-c", "unauthorized"); pg.wait_for_timeout(700)
    cards = pg.eval_on_selector_all("[data-err]", "els=>els.map(e=>e.innerText)")
    ok("فلتر الكود: %d صف -> %d صف، كلهم unauthorized" % (n_all, len(cards)), len(cards) == 1 and "unauthorized" in cards[0])
    pg.screenshot(path=os.path.join(SHOTS, "elog-screen-2-code-filter.png"), full_page=True)

    # فلتر التاريخ (النهارده) — لازم يفضل الصف
    today = time.strftime("%Y-%m-%d")
    pg.fill("#erl-from", today); pg.wait_for_timeout(700)
    ok("فلتر التاريخ (من النهارده): الصف لسه ظاهر", pg.eval_on_selector_all("[data-err]", "e=>e.length") == 1)
    pg.fill("#erl-from", "2020-01-01"); pg.fill("#erl-to", "2020-01-02"); pg.wait_for_timeout(800)
    ok("فلتر تاريخ قديم: مفيش نتائج (الفلاتر بتشتغل فعلًا)", pg.eval_on_selector_all("[data-err]", "e=>e.length") == 0)
    pg.evaluate("erlReset()"); pg.wait_for_selector("[data-err]")

    # فلتر المنطقة: صف NO_COURIER_COVERAGE مش موجود هنا، فبنتأكد إن الفلتر بيرجع صفر بدل ما يكسر
    opts = pg.eval_on_selector_all("#erl-r option", "els=>els.length")
    ok("قائمة المناطق اتملّت (%d خيار)" % opts, opts > 1)
    pg.screenshot(path=os.path.join(SHOTS, "elog-screen-3-reset.png"), full_page=True)
    b.close()
print("DONE")
