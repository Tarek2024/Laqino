import os, sys, json, time, tempfile, threading, urllib.request, urllib.error, sqlite3
ROOT = os.environ.get("LQ_ROOT") or os.path.dirname(os.path.dirname(os.path.abspath(__file__))); os.chdir(ROOT); sys.path.insert(0, ROOT)
# سلة موحّدة محفوظة: تضيف من محل (بإضافات) ومن صيدلية، تتنقل بين الصفحات وتعمل reload، السلة والإجماليات تفضل، وتكمّل الطلب لآخره. LQ_BASELINE=1 = نفس الخطوات على الكود القديم للتصوير فقط (بلا تأكيدات).
BASE_RUN = os.environ.get("LQ_BASELINE") == "1"; SHOTS = os.environ.get("LQ_SHOTS", "")
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or sys.exit(1))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP (playwright not installed)"); sys.exit(0)
_T = tempfile.mkdtemp(prefix="lqcp-"); os.environ["LAQINO_DB"] = _T + "/t.db"; os.environ["LAQINO_UPLOADS"] = _T + "/up"; os.makedirs(_T + "/up"); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, nm=None):
    call("POST", "/register", {"phone": ph, "name": nm or "u" + ph[-3:], "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
Z2 = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at); call("POST", "/admin/shop-delivery", {"enabled": True}, at)
cust, cid = user("01277700001", "عميل السلة"); ot, ou = user("01277700002"); phm, phid = user("01277700003")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الأمل", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, ot)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, ot)
i1 = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "برجر", "price": 40}, ot)[1]["id"]; i2 = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "بيتزا", "price": 60}, ot)[1]["id"]
rs = call("POST", "/owner/shops/%d/items/%d/options" % (sid, i2), {"groups": [{"name_ar": "الحجم", "kind": "variant", "required": True, "values": [{"name_ar": "صغير", "price_delta": 0}, {"name_ar": "كبير", "price_delta": 15}]}, {"name_ar": "إضافات", "kind": "addon", "values": [{"name_ar": "جبنة", "price_delta": 5}]}]}, ot)
ok("setup: shop with a plain item and an item with options", rs[0] == 200)
call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": Z2, "address": "شارع البحر"}, phm); call("POST", f"/admin/providers/{phid}/review", {"status": "approved"}, at)
call("POST", "/admin/products/seed-categories", {}, at); cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
sql("INSERT OR REPLACE INTO settings VALUES('products_enabled','1')"); sql("INSERT OR REPLACE INTO settings VALUES('products_global_list','1')")  # the public all-pharmacies grid is off by default on this branch
def offer(title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, phm)[1]; call("POST", f"/admin/products/{r['id']}/review", {"status": "approved"}, at); return r["id"]
offer("كريم مرطب للبشرة", 120); offer("شامبو أطفال", 45.5)
def shot(pg, name):
    if SHOTS: pg.screenshot(path=os.path.join(SHOTS, name + ".png"))
with sync_playwright() as p:
    br = p.chromium.launch(executable_path=os.environ.get("CHROME", "/usr/bin/google-chrome"), args=["--no-sandbox"]); errs = []
    ctx = br.new_context(viewport={"width": 390, "height": 844}, service_workers="block")
    ctx.add_init_script("if(!localStorage.getItem('t')){localStorage.setItem('t','%s');localStorage.setItem('rg','%d')}" % (cust, Z2)); pg = ctx.new_page()
    pg.on("pageerror", lambda e: errs.append(str(e)))
    def until(js, timeout=12):
        t = time.time()
        while time.time() - t < timeout:
            try:
                if pg.evaluate(js): return True
            except Exception: pass
            pg.wait_for_timeout(250)
        return False
    pg.goto(BASE + "/shops.html#s%d" % sid); pg.wait_for_selector("#it%d" % i1, timeout=15000)
    pg.click("#it%d button[aria-label='أكثر']" % i1); pg.click("#it%d button[aria-label='أكثر']" % i1)
    pg.click("#it%d button[aria-label='أكثر']" % i2); pg.wait_for_selector("#opt-modal", timeout=5000)
    pg.check("#opt-modal input[type=radio] >> nth=1"); pg.check("#opt-modal input[type=checkbox] >> nth=0"); pg.click("#opt-modal .opt-sheet .row button")
    until("document.getElementById('ct')&&document.getElementById('ct').textContent.includes('160')")
    shot(pg, "1_shop_cart_filled")
    total = pg.inner_text("#ct"); lines_before = pg.inner_text("#cart-lines")
    if not BASE_RUN: ok("cart total = 2x40 + (60+15+5) = 160", "160" in total and "2× برجر" in lines_before and "الحجم: كبير" in lines_before)
    pg.goto(BASE + "/"); pg.wait_for_selector("nav", timeout=15000); pg.wait_for_timeout(800); shot(pg, "2_after_navigate_home")
    if BASE_RUN:
        bar = pg.evaluate("!!document.getElementById('pcbar')&&!document.getElementById('pcbar').hidden")
        pg.goto(BASE + "/shops.html#s%d" % sid); pg.wait_for_selector("#it%d" % i1, timeout=15000); pg.wait_for_timeout(800); shot(pg, "3_back_in_shop_cart_lost")
        print("BASELINE bar_on_home=%s cart_after_return=%r ls_keys=%s" % (bar, pg.inner_text("#ct"), pg.evaluate("Object.keys(localStorage)"))); br.close(); sys.exit(0)
    ok("floating bar on the home shell: 1 place, 3 items, 160", until("(document.getElementById('pcbar')||{innerText:''}).innerText.includes('مطعم الأمل')") and "٣ صنف" in pg.inner_text("#pcbar") and "١٦٠" in pg.inner_text("#pcbar") and pg.evaluate("!document.getElementById('pcbar').hidden"))
    pg.reload(); pg.wait_for_selector("nav", timeout=15000)
    ok("reload keeps the cart (bar still shows)", until("(document.getElementById('pcbar')||{innerText:''}).innerText.includes('١٦٠')"))
    pg.evaluate("mt='pr';go(4)"); until("document.querySelectorAll('.pcd .padd').length>=2")
    pg.locator(".pcd:has-text('كريم مرطب') .padd").click(); pg.locator(".pcd:has-text('كريم مرطب') .padd").click(); pg.locator(".pcd:has-text('شامبو أطفال') .padd").click()
    ok("same bar combines shop + pharmacy: 6 items from 2 places, 160 + 285.5", until("(document.getElementById('pcbar')||{innerText:''}).innerText.includes('٢ أماكن')") and "٦٫٠٠٠".replace("٫٠٠٠", "") in pg.inner_text("#pcbar") and "٤٤٥٫٥" in pg.inner_text("#pcbar"))
    shot(pg, "4_home_two_places_bar")
    pg.click("#pcbar button"); pg.wait_for_selector("#lqcs .pan", timeout=5000); pg.wait_for_timeout(700); shot(pg, "5_cart_chooser_sheet")
    ok("chooser lists both places with their own totals", "مطعم الأمل" in pg.inner_text("#lqcs") and "صيدلية النور" in pg.inner_text("#lqcs") and "٢٨٥٫٥" in pg.inner_text("#lqcs"))
    pg.evaluate("document.getElementById('lqcs').remove();document.body.classList.remove('lock')")
    for path, sel in (("/shops.html", None), ("/shop.html", None), ("/pharmacy.html", None)):
        pg.goto(BASE + path); ok("floating bar present on " + path, until("(document.getElementById('pcbar')||{hidden:true}).hidden===false") and "٢ أماكن" in pg.inner_text("#pcbar")); shot(pg, "6_bar_" + path.strip("/").split(".")[0])
    # المفتاح بقى لكل حساب (laq_cart_v1:<user_id>) — بند نادية: سلة حساب B ما تشوفش سلة A
    ok("one shared state: a single localStorage key holds shop + pharmacy", pg.evaluate("(()=>{const k='laq_cart_v1:'+(localStorage.getItem('laq_cart_uid')||'guest');const s=JSON.parse(localStorage.getItem(k));return Object.keys(s.shops).length===1&&!!s.pharm&&Object.keys(s.pharm.it).length===2})()"))
    pg.goto(BASE + "/shops.html#s%d" % sid); pg.wait_for_selector("#it%d" % i1, timeout=15000); until("document.getElementById('ct')&&document.getElementById('ct').textContent.includes('160')")
    ok("back in the shop after navigation + reload: lines, options and total are intact", "160" in pg.inner_text("#ct") and "2× برجر" in pg.inner_text("#cart-lines") and "الحجم: كبير، إضافات: جبنة" in pg.inner_text("#cart-lines") and pg.inner_text("#q%d" % i1) == "2")
    shot(pg, "7_shop_cart_restored")
    pg.click("#it%d button[aria-label='أقل']" % i1); until("document.getElementById('ct').textContent.includes('120')"); pg.reload(); pg.wait_for_selector("#it%d" % i1, timeout=15000)
    ok("edits persist too (minus one burger = 120)", until("document.getElementById('ct')&&document.getElementById('ct').textContent.includes('120')"))
    pg.fill("#da", "عمارة 5 شقة 3"); pg.click("#ob"); pg.wait_for_url("**/#orders", timeout=15000)
    od = sql("SELECT order_id,items_total FROM shop_delivery_links ORDER BY order_id DESC LIMIT 1")
    ok("order sent through the existing /shops/<id>/order path with server prices (120)", bool(od) and float(od[0][1]) == 120.0)
    ok("shop group cleared from the store after the order; pharmacy group kept", pg.evaluate("(()=>{const k='laq_cart_v1:'+(localStorage.getItem('laq_cart_uid')||'guest');const s=JSON.parse(localStorage.getItem(k));return Object.keys(s.shops).length===0&&!!s.pharm})()"))
    pg.wait_for_selector("nav", timeout=15000); ok("bar now shows only the pharmacy basket", until("(document.getElementById('pcbar')||{innerText:''}).innerText.includes('صيدلية النور')") and "٣ منتج" in pg.inner_text("#pcbar"))
    pg.click("#pcbar button"); pg.wait_for_selector("#pcs .pan", timeout=5000); shot(pg, "8_pharmacy_sheet_from_bar")
    pg.fill("#pca", "شارع الجامعة"); pg.click("#pcgo"); until("document.getElementById('pcbar')===null||document.getElementById('pcbar').hidden", 15)
    # المفتاح بقى لكل حساب — بنقرا المفتاح اللي التطبيق بيقراه فعلًا
    ok("pharmacy order sent (existing path) and the store is empty", sql("SELECT COUNT(*) FROM product_orders")[0][0] == 1 and pg.evaluate("(()=>{const k='laq_cart_v1:'+(localStorage.getItem('laq_cart_uid')||'guest');const raw=localStorage.getItem(k);if(raw===null)return true;const s=JSON.parse(raw);return Object.keys(s.shops).length===0&&!s.pharm})()"))
    ok("a corrupted store is ignored (no crash)", (pg.evaluate("localStorage.setItem('laq_cart_v1:'+(localStorage.getItem('laq_cart_uid')||'guest'),'{bad')"), pg.reload(), until("document.querySelector('nav')!==null"))[2])
    ok("no uncaught page errors", not errs)
    br.close()
print("ALL CART PERSIST BROWSER TESTS PASSED")

# خروج صريح بعد الطباعة: نفس إصلاح test_phase27 (2bb115a) — خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء
# المفسّر، فبيطلع "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
