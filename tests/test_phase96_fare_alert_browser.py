import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""المرحلة 96 — أجرة المندوب توصل للعميل في الويب مهما كان التاب المفتوح (Chromium).

يثبت إن:
1) البولينج بيكمل والعميل على تاب «الرئيسية» (0) وتركيزه على زرار جوّه #v — يعني شرطي tab!==3 و interacting()
   اللي كانوا بيوقفوا التحديث اتشالوا فعلًا (الاختبار بيحسب الشرط القديم بنفسه ويتأكد إنه كان هيمنع).
2) البانر الثابت بيظهر أول ما fare_status يبقى proposed، ويفضل ظاهر (مش بيختفي لوحده).
3) تاب العميل الحالي ما بيتعادش رسمه: الرئيسية تفضل زي ما هي (probe في الـDOM بيفضل موجود).
4) الضغط على البانر بيفتح «حسابي» على الطلب نفسه، والموافقة بتشيل البانر.
"""
import os, sys, json, time, tempfile, threading, urllib.request, urllib.error, sqlite3
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or sys.exit(1))
try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP (playwright not installed)"); sys.exit(0)
_T = tempfile.mkdtemp(prefix="lq96b-"); os.environ["LAQINO_DB"] = _T + "/t.db"; os.environ["LAQINO_UPLOADS"] = _T + "/up"; os.makedirs(_T + "/up")
sys.path.insert(0, ROOT)
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
testutil.seed_zones()
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]; return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z1 = Z["فرج الكبرى / الكوم"]  # أجرتها الافتراضية 15 (10..20)
cust, cid = user("01033330001", "عميل تجريبي"); c1, u1 = user("01033330002", "أحمد")
testutil.apply_docs(call, c1); call("POST", f"/admin/couriers/{u1}/review", {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF1"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", f"/admin/topups/{tp['id']}/review", {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, c1)
def status(oid): return sql("SELECT status,fare_status,fee,courier_id FROM delivery_orders WHERE id=?", oid)[0]
oid = call("POST", "/delivery/orders", {"region_id": Z1, "pickup_text": "مخبز النور", "dropoff_text": "شارع المدرسة"}, cust)[1]["id"]
ignored = ("ERR_NAME_NOT_RESOLVED", "ERR_TUNNEL_CONNECTION_FAILED", "ERR_INTERNET_DISCONNECTED", "Failed to load resource", "navigator.vibrate", "home_sections_not_configured")
def banner_state(pg):
    return pg.evaluate("()=>{const el=document.getElementById('fareAlert');return el?{hidden:!!el.hidden,text:el.innerText,oid:el.dataset.oid||''}:null}")
def wait_banner(pg, want=True, n=140):
    for _ in range(n):
        st = banner_state(pg)
        if st and (st["hidden"] != want): return st
        pg.wait_for_timeout(100)
    return banner_state(pg)
with sync_playwright() as p:
    b = p.chromium.launch()
    ctx = b.new_context(viewport={"width": 390, "height": 844}, locale="ar-EG", service_workers="block", device_scale_factor=2)
    pg = ctx.new_page(); pg.errs = []
    pg.on("pageerror", lambda e: pg.errs.append(str(e)))
    pg.on("console", lambda m: m.type == "error" and not any(x in m.text for x in ignored) and pg.errs.append(m.text))
    pg.add_init_script("localStorage.setItem('t','%s');localStorage.setItem('rg','3');" % cust)
    pg.goto(BASE + "/"); pg.wait_for_selector("#t3"); pg.wait_for_timeout(600)

    # ---- 1) العميل على «الرئيسية» وتركيزه على زرار جوّه #v (الشرط القديم كان بيمنع التحديث هنا)
    ok("customer is on tab 0 (home)", pg.evaluate("document.querySelector('#t0').className") == "on")
    focus_info = pg.evaluate("""()=>{
      const b=document.querySelector('#v button')||document.querySelector('#v a')||document.querySelector('#v [tabindex]');
      if(!b)return {tag:null,old:false};
      b.focus({preventScroll:true});
      const e=document.activeElement;
      return {tag:e.tagName,old:!!e&&!!e.closest&&!!e.closest('#v button,#v a,#v summary,[tabindex]')};
    }""")
    ok("focus is on a real control inside #v", focus_info["tag"] in ("BUTTON", "A", "SUMMARY", "DIV"))
    ok("the removed interacting() guard would have blocked this tick", focus_info["old"] is True)
    ok("no banner before any fare proposal", (banner_state(pg) or {"hidden": True}).get("hidden") is True)
    pg.evaluate("document.querySelector('#v').dataset.probe='keep'")

    # ---- 2) المندوب يقبل ويقترح 18 والعميل لسه على الرئيسية
    ok("courier accepts the order", call("POST", f"/courier/orders/{oid}/accept", {}, c1)[0] == 200)
    ok("courier proposes 18", call("POST", f"/courier/orders/{oid}/fare", {"fee": 18}, c1)[0] == 200)
    st = wait_banner(pg, want=True)
    ok("banner appears with the customer on home tab and a button focused", st and st["hidden"] is False)
    ok("banner names the courier, the fare and the order", st and "أحمد" in st["text"] and "18" in st["text"] and f"#{oid}" in st["text"])
    ok("banner is bound to the order id", st and st["oid"] == str(oid))
    ok("home tab was NOT re-rendered by the tick", pg.evaluate("document.querySelector('#v').dataset.probe") == "keep")
    ok("customer still on tab 0", pg.evaluate("document.querySelector('#t0').className") == "on")
    geo = pg.evaluate("""()=>{const el=document.getElementById('fareAlert'),hd=document.querySelector('header.bar');
      const r=el.getBoundingClientRect(),s=el.querySelector('small').getBoundingClientRect();
      const cs=getComputedStyle(el);
      return {h:el.offsetHeight,rectH:r.height,bottom:r.bottom,smallBottom:s.bottom,hdr:hd?hd.getBoundingClientRect().top:null,pad:parseFloat(getComputedStyle(document.body).paddingTop),
        minH:cs.minHeight,padTop:cs.paddingTop,padBottom:cs.paddingBottom,box:cs.boxSizing,scrollH:el.scrollHeight,clientH:el.clientHeight,varh:getComputedStyle(document.documentElement).getPropertyValue('--fare-alert-h'),font:cs.fontFamily.slice(0,40)}}""")
    ok("banner height is reserved so the header is not covered", geo["hdr"] is not None and geo["hdr"] >= geo["bottom"] - 0.5 and abs(geo["pad"] - geo["h"]) <= 1)
    ok("banner text fits inside the banner", geo["smallBottom"] <= geo["bottom"] + 0.5)
    pg.screenshot(path="/tmp/fare-alert-home.png")
    pg.screenshot(path="/tmp/fare-alert-top.png", clip={"x": 0, "y": 0, "width": 390, "height": 100})
    pg.wait_for_timeout(6000)
    ok("banner stays visible after 6s (does not auto-hide)", (banner_state(pg) or {}).get("hidden") is False)

    # ---- 3) تعديل الأجرة يحدّث البانر في مكانه
    ok("courier re-proposes 20", call("POST", f"/courier/orders/{oid}/fare", {"fee": 20}, c1)[0] == 200)
    for _ in range(80):
        st = banner_state(pg)
        if st and "20" in st["text"]: break
        pg.wait_for_timeout(100)
    ok("banner follows the new amount without a reload", st and "20" in st["text"] and st["hidden"] is False)

    # ---- 4) الضغط على البانر يفتح «حسابي» على الطلب
    pg.click("#fareAlert")
    pg.wait_for_selector(f"#do-{oid}", timeout=8000)
    ok("banner click opens tab 3 (حسابي)", pg.evaluate("document.querySelector('#t3').className") == "on")
    ok("the order card carries the approve/reject buttons", pg.locator(f"#do-{oid} button:has-text('موافقة وبدء التوصيل')").count() == 1 and pg.locator(f"#do-{oid} button:has-text('رفض الأجرة')").count() == 1)
    pg.screenshot(path="/tmp/fare-alert-account.png")

    # ---- 5) الموافقة تشيل البانر
    pg.click(f"#do-{oid} button:has-text('موافقة وبدء التوصيل')")
    st = wait_banner(pg, want=False, n=80)
    ok("banner disappears once the customer approves", st is None or st["hidden"] is True)
    ok("DB: approved at 20", status(oid)[:3] == ("assigned", "approved", 20.0))
    ok("no JS errors on the customer page", not pg.errs or print(pg.errs))
    b.close()
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
