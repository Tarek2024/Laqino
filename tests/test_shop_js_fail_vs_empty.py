import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""لوحة المحل: الفشل مش زي «مفيش طلبات» (10 ديسمبر 2026).

قبل الإصلاح: أي استعلام في shop.js كان بيفشل كان بيرجع قايمة فاضية بصمت، فاللوحة كانت
بتقول لصاحب المحل «لا توجد طلبات» وهو عنده طلبات، أو «طلب المندوب غير مفعّل» والخدمة
شغالة. الفحص ده بيوقّف المسارات بنفسه (500 / 404) ويتأكد إن الشاشة بتقول الحقيقة:

1. فشل تحميل طلبات العملاء → «تعذّر تحميل طلبات العملاء» + زرار «جرّب تاني»، ومش «لا توجد طلبات».
2. زرار «جرّب تاني» بيرجّع البيانات الحقيقية لما المسار يرجع يشتغل.
3. فشل بيانات طلبات التوصيل → «تعذّر تحميل»، ومش «طلب المندوب غير مفعّل».
4. 404 على طلبات السلة → «الحساب ده مش صاحب المحل».
"""
import os, sys, json, tempfile, threading, time, socket, urllib.request, urllib.error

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


def call(m, p, d=None, t=None):
    r = urllib.request.Request(
        BASE + "/api" + p,
        json.dumps(d).encode() if d is not None else None,
        {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})},
        method=m,
    )
    try:
        x = urllib.request.urlopen(r, timeout=10)
        return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


F = []
RESULTS = []


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c:
        F.append(n)


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/register", {"phone": "01090000111", "name": "صاحب محل", "password": "password1"})
tok = call("POST", "/login", {"phone": "01090000111", "password": "password1"})[1]["token"]
call("POST", "/admin/shops-settings", {"enabled": True}, at)
shop = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الاختبار", "address": "شارع الجمهورية", "phone": "01012345678", "region_id": 3}, tok)[1]["id"]
call("POST", "/admin/shops/%d/review" % shop, {"status": "approved"}, at)

# نفس شكل أخطاء السيرفر الحقيقية: error + code (الكود هو اللي بيوصّل حالة الرد للواجهة)
FAIL500 = {"status": 500, "content_type": "application/json", "body": json.dumps({"error": "عطل مؤقت في السيرفر", "code": "server_error"})}
NOTFOUND = {"status": 404, "content_type": "application/json", "body": json.dumps({"error": "المحل غير موجود", "code": "not_found"})}

with sync_playwright() as pw:
    br = pw.chromium.launch()
    ctx = br.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    ctx.add_init_script("try{localStorage.setItem('t', %s)}catch(e){}" % json.dumps(tok))
    pg = ctx.new_page()
    errs = []
    pg.on("pageerror", lambda e: errs.append(str(e)))

    orders_route = "**/api/owner/shops/*/orders"
    dl_route = "**/api/owner/shops/*/delivery-requests"
    stops_route = "**/api/cart/shop/*/stops"
    pg.route(orders_route, lambda r: r.fulfill(**FAIL500))
    pg.route(dl_route, lambda r: r.fulfill(**FAIL500))
    pg.route(stops_route, lambda r: r.fulfill(**NOTFOUND))
    pg.goto(BASE + "/shop.html", wait_until="domcontentloaded")
    pg.wait_for_timeout(3000)
    # نفتح تاب «الطلبات» الأول: الكروت بتترسم في التابات التانية مخفية، والنص المخفي مش مقروء
    pg.evaluate("() => stab('o')")
    pg.wait_for_timeout(1200)
    body = pg.inner_text("body")

    ok("orders failure says it failed to load, not 'no orders'",
       "تعذّر تحميل طلبات العملاء" in body and "لا توجد طلبات من العملاء بعد" not in body, body[:400])
    ok("delivery-requests failure is not shown as 'not enabled'",
       "تعذّر تحميل بيانات طلبات التوصيل" in body and "طلب المندوب من المحل غير مفعّل" not in body, body[:400])
    ok("a 404 on cart stops says the account is not the shop owner",
       "الحساب ده مش صاحب المحل" in body, body[:400])
    ok("the failure cards offer a retry button", pg.locator("text=جرّب تاني").count() >= 1)

    # نرجّع المسارات للحياة ونضغط «جرّب تاني»: البيانات الحقيقية (مفيش طلبات فعلاً)
    pg.unroute(orders_route)
    pg.unroute(dl_route)
    pg.unroute(stops_route)
    pg.locator("text=جرّب تاني").first.click()
    pg.wait_for_timeout(2500)
    body2 = pg.inner_text("body")
    ok("retry brings the real state back (empty orders, no failure card)",
       "لا توجد طلبات من العملاء بعد" in body2 and "تعذّر تحميل طلبات العملاء" not in body2, body2[:400])
    ok("no script errors during the whole run", not errs, errs[:3])
    br.close()

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F:
        print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
