import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""نمط «الحفظ بيسكت» (7 ديسمبر 2026): كل حفظ في لوحة الإدارة لازم يخلّف نتيجة واضحة.
الفحص بيغطي: (1) مسح ستاتيكي لكل موضع حوار (confirm/prompt) في JS اللوحة لازم يحمل رسالة،
(2) في المتصفح فعليًا: حوار ملغي = مفيش POST + رسالة «اتلغى»، وحوار مؤكد = POST 200 + الحفظ ظاهر بعد الـreload،
(3) نفس الشيء لتغيير منطقة المندوب. مفيش أي تخفيف للتأكيدات ولا حذف حوارات."""
import os, re, json, tempfile, threading, time, sqlite3, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-savefb-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))

# الحوارات اللي بترجع ساكتة: أي مسار إلغاء لازم ينادي can/_can (رسالة «اتلغى»)، ومفيش
# «if(شرط&&!confirm(...))return;» يعدّي من غير رسالة (ده اللي كان بيضيّع حفظ التوجيه ومنطقة المندوب)
SILENT = [r"!confirm\([^\n]{0,220}?\)\)return;", r"!confirm\([^\n]{0,220}?\)\)\{return\}",
          r"&&confirm\([^\n]{0,220}?\)\)go\(", r"prompt\([^\n]*?\);\s*if\(\w+===null\)return;"]
for f in ("static/js/admin.js", "static/js/admin-b.js", "static/js/community-admin.js"):
    src = open(f, encoding="utf-8").read()
    bad = [(pat, m.group(0)[:90]) for pat in SILENT for m in re.finditer(pat, src)]
    ok("كل حوار في %s بينتهي برسالة للمستخدم (المخالف: %s)" % (f, bad[:2]), not bad)
css = open("static/admin-redesign.css", encoding="utf-8").read()
ok("في ستايل واضح لرسالة الإلغاء (#err.warn)", "#err.warn" in css)
adm_js = open("static/js/admin.js", encoding="utf-8").read()
ok("api() بينقل كود خطأ السيرفر (e.code) بدل نص بس", "e.code=j.code" in adm_js)
ok("الإلغاء بيتبلّغ لسجل الأخطاء بالكود SAVE_CONFIRM_CANCELLED", "errReport('SAVE_CONFIRM_CANCELLED'" in adm_js and "window.errReport=" in adm_js)
com_js = open("static/js/community-admin.js", encoding="utf-8").read()
ok("errView بيميّز «غير موجود» بالكود مش بالنص العربي بس", "e.code==='not_found'" in com_js)

server.init("01000000000", "AdminPass123")
c0 = sqlite3.connect(server.DB); c0.row_factory = sqlite3.Row
def q1(sql, *a):
    r = c0.execute(sql, a).fetchone(); c0.commit(); return r
mk = q1("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1")
ok("مركز مفعّل موجود", bool(mk)); MK = mk["id"]
other = q1("SELECT id FROM regions WHERE level='markaz' AND is_active=1 AND id<>? ORDER BY id LIMIT 1", MK) or mk
OT = other["id"]
now = int(time.time())
for uid, ph, nm in ((950, "01000000950", "صيدلية الفحص"), (951, "01000000951", "مندوب الفحص")):
    c0.execute("INSERT OR IGNORE INTO users(id,phone,name,pw_hash,salt,role,region_id,created_at) VALUES(?,?,?,?,?,?,?,?)",
               (uid, ph, nm, "x", "y", "medical_provider" if uid == 950 else "customer", MK, now))
c0.execute("INSERT OR IGNORE INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,distribution_enabled) VALUES(?,?,?,?,?,?,?,1)", (950, "صيدلية الفحص", "pharmacy", MK, "شارع", "approved", now))
c0.execute("INSERT OR IGNORE INTO couriers(user_id,status,region_id,is_available,created_at) VALUES(?,?,?,?,?)", (951, "approved", MK, 1, now))
c0.execute("UPDATE users SET role='courier' WHERE id=951"); c0.commit()

srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
setup_st, setup_body = call("POST", "/admin/rx/routing-settings",
   {"claim_mode": True, "routing_mode": "automatic", "claim_timeout_minutes": 10, "total_timeout_minutes": 60,
    "distribution_regions": [MK], "distribution_provider_ids": [950]}, at)
ok("ضبط الحجز/التوزيع التلقائي قبل الفحص (%s %s)" % (setup_st, setup_body), setup_st == 200)

try:
    from playwright.sync_api import sync_playwright
except Exception:
    print("SKIP browser part (playwright not installed)"); print("DONE"); raise SystemExit(0)
try:
    with sync_playwright() as p:
        try: b = p.chromium.launch()
        except Exception: print("SKIP browser tests (Chromium not installed)"); print("DONE"); raise SystemExit(0)
        posts, resps = [], []
        pg = b.new_context(viewport={"width": 390, "height": 780}, locale="ar-EG").new_page()
        pg.on("request", lambda r: posts.append((r.method, r.url, r.post_data)) if r.method == "POST" else None)
        pg.on("response", lambda r: resps.append((r.url, r.status)) if r.request.method == "POST" else None)
        pg.goto(BASE + "/admin.html"); pg.fill("#p", "01000000000"); pg.fill("#w", "AdminPass123")
        pg.click('button:has-text("دخول")'); pg.wait_for_selector("nav button", state="attached")
        n = lambda frag: len([x for x in posts if frag in x[1]])

        pg.evaluate("gotoTab('dispatch')"); pg.wait_for_selector("#rxmode")
        pg.select_option("#rxmode", "automatic")
        for sel in (".rxregion", ".rxprovider"):
            if not pg.is_checked(sel): pg.check(sel)
        pg.evaluate("window.confirm=()=>false")
        before = n("routing-settings")
        pg.click('button:has-text("حفظ إعدادات توجيه الروشتات")'); pg.wait_for_timeout(500)
        msg = pg.inner_text("#err")
        ok("حوار ملغي: مفيش POST للتوجيه (قبل %d، بعد %d)" % (before, n("routing-settings")), n("routing-settings") == before)
        ok("حوار ملغي: المستخدم شاف «اتلغى» مش سكوت (%r)" % msg, "اتلغى" in msg)
        ok("حوار ملغي: اتبعت تسجيل SAVE_CONFIRM_CANCELLED للسجل", any("/app/error" in u and "SAVE_CONFIRM_CANCELLED" in (d or "") for _, u, d in posts))

        pg.evaluate("window.confirm=()=>true")
        pg.click('button:has-text("حفظ إعدادات توجيه الروشتات")'); pg.wait_for_timeout(800)
        st = [s for u, s in resps if "routing-settings" in u]
        ok("حوار مؤكد: POST اتبعت والسيرفر رد 200 (%s)" % st, bool(st) and st[-1] == 200)
        okmsg = pg.inner_text("#err")
        ok("نجاح الحفظ بيقول للمستخدم اتحفظ (%r)" % okmsg, "اتحفظ" in okmsg)
        pg.reload(); pg.wait_for_selector("nav button", state="attached")
        pg.evaluate("gotoTab('dispatch')"); pg.wait_for_selector("#rxmode")
        ok("الحفظ ثابت بعد الـreload: المركز لسه متعلّم", pg.evaluate("(()=>{const c=document.querySelectorAll('.rxregion');return [...c].some(x=>x.checked)})()"))
        ok("الحفظ ثابت بعد الـreload: الصيدلية لسه متعلّمة", pg.evaluate("(()=>{const c=document.querySelectorAll('.rxprovider');return [...c].some(x=>x.checked)})()"))

        pg.evaluate("gotoTab('couriers')"); pg.wait_for_selector("#crg951")
        pg.select_option("#crg951", str(OT))
        pg.evaluate("window.confirm=()=>false")
        before = n("/couriers/951/region")
        pg.evaluate("cRegion(951)"); pg.wait_for_timeout(500)
        ok("منطقة المندوب: حوار ملغي = مفيش POST", n("/couriers/951/region") == before)
        ok("منطقة المندوب: حوار ملغي = رسالة (%r)" % pg.inner_text("#err"), "اتلغى" in pg.inner_text("#err"))
        pg.evaluate("window.confirm=()=>true")
        pg.evaluate("cRegion(951)"); pg.wait_for_timeout(800)
        st = [s for u, s in resps if "/couriers/951/region" in u]
        ok("منطقة المندوب: POST اتبعت ورد 200 (%s)" % st, bool(st) and st[-1] == 200)
        row = c0.execute("SELECT region_id FROM couriers WHERE user_id=951").fetchone()
        ok("منطقة المندوب اتغيرت فعلًا في القاعدة (%s -> %s)" % (row[0], OT), int(row[0]) == int(OT))
        b.close()
except Exception as e:
    print("FAIL browser part:", e); raise
print("DONE")
