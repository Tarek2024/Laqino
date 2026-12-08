import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""سجل الأخطاء بالأكواد (7 ديسمبر 2026): كل فشل بيوصل للمستخدم لازم يتسجل بكوده الصح،
والتجميع بالكود + الـendpoint، والكتالوج مصدر واحد. الفحص بيعمل فشل مقصود ويتأكد من الصف."""
import os, json, tempfile, threading, time, sqlite3, urllib.request, urllib.error
T = tempfile.mkdtemp(prefix="laqino-elog-")
os.environ["LAQINO_DB"] = os.path.join(T, "test.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(T, "uploads"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
import server, errorlog
from core.helpers import error_catalog
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(T)), "ISOLATION BROKEN: refusing to run"
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
def call(m, p, d=None, t=None, h=None):
    hd = {"Content-Type": "application/json"}; hd.update(h or {})
    if t: hd["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, hd, method=m)
    try: x = urllib.request.urlopen(r, timeout=20); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
c = sqlite3.connect(server.DB, isolation_level=None); c.row_factory = sqlite3.Row  # autocommit: قراءة طازة بعد كتابة السيرفر (WAL)
def rows(code=None, wait=2.0):
    # الكتابة في السجل مؤجّلة لآخر الطلب (بعد قفل الاتصال)، فالرد ممكن يوصل قبل الصف بـms — بننتظر لحد ثانيتين
    sql = "SELECT * FROM error_log" + (" WHERE code=?" if code else "") + " ORDER BY id"
    end = time.time() + wait
    while True:
        r = [dict(x) for x in c.execute(sql, (code,) if code else ())]
        if r or time.time() > end: return r
        time.sleep(0.02)

# 1) دخول ببيانات غلط = 401 unauthorized على /api/login
st, body = call("POST", "/login", {"phone": "01000000000", "password": "wrong-password"})
ok("رفض الدخول بيرجع 401 بكود unauthorized", st == 401 and body.get("code") == "unauthorized")
r = rows("unauthorized")
ok("الفشل اتسجل بكوده: code/http_status/method/endpoint (%s)" % (r[-1] if r else None),
   bool(r) and r[-1]["http_status"] == 401 and r[-1]["method"] == "POST" and r[-1]["endpoint"] == "/api/login")
ok("الرسالة العربية محفوظة من الكتالوج (%r)" % (r[-1]["message"] if r else None), bool(r) and r[-1]["message"] == "سجّل الدخول تاني")
ok("الخطورة اتسجلت (info) والـkind=http", bool(r) and r[-1]["severity"] == "info" and r[-1]["kind"] == "http")

# 2) نفس الفشل مرتين = صف واحد بعدّاد 2 (تجميع بالكود + المسار مش بالنص)
call("POST", "/login", {"phone": "01000000000", "password": "wrong-password"})
_end = time.time() + 2  # الكتابة مؤجّلة لآخر الطلب: بننتظر وصول العدّاد لـ2
while time.time() < _end and (not rows("unauthorized") or rows("unauthorized")[-1]["count"] < 2): time.sleep(0.02)
r = rows("unauthorized")
ok("نفس الفشل اتجمّع في صف واحد بعدّاد 2 (count=%s)" % (r[-1]["count"] if r else None), len(r) == 1 and r[-1]["count"] == 2)

# 3) كود خاص: REGION_INACTIVE على /api/me/region
call("POST", "/register", {"phone": "01090001001", "name": "عميل أخطاء", "password": "test1234"})
tok = call("POST", "/login", {"phone": "01090001001", "password": "test1234"})[1]["token"]
st, body = call("POST", "/me/region", {"region_id": 987654}, tok)
r = rows("REGION_INACTIVE")
ok("منطقة غير مفعّلة = 400 REGION_INACTIVE واتسجلت", st == 400 and body.get("code") == "REGION_INACTIVE" and bool(r))
ok("السجل فيه user_id و role للفشل", bool(r) and r[-1]["user_id"] and r[-1]["role"] == "customer")

# 4) تحذير داخل 201: NO_COURIER_COVERAGE
mk = c.execute("SELECT id FROM regions WHERE level='markaz' AND is_active=1 ORDER BY id LIMIT 1").fetchone()["id"]
call("POST", "/me/region", {"region_id": mk}, tok)  # قرار المالك 8 ديسمبر 2026: الطلب لازم يكون في منطقة العميل
st, body = call("POST", "/delivery/orders", {"region_id": mk, "pickup_text": "من هنا", "dropoff_text": "لهنا", "details": "فحص"}, tok)
r = rows("NO_COURIER_COVERAGE")
ok("طلب في منطقة بلا مندوب = 201 + تحذير NO_COURIER_COVERAGE في الرد", st == 201 and body.get("courier_coverage", {}).get("code") == "NO_COURIER_COVERAGE")
ok("التحذير اتسجل بكوده وhttp_status=201 وregion_id", bool(r) and r[-1]["http_status"] == 201 and r[-1]["region_id"] == mk and r[-1]["kind"] == "warning")

# 5) اللوحة: فلترة بالكود والمنطقة + عدّادات + كتالوج
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
st, ls = call("GET", "/admin/errors?code=NO_COURIER_COVERAGE", None, at)
ok("فلترة بالكود بترجع التحذير بس", st == 200 and ls["total"] == 1 and ls["items"][0]["code"] == "NO_COURIER_COVERAGE")
st, ls2 = call("GET", "/admin/errors?region_id=%d" % mk, None, at)
ok("فلترة بالمنطقة شغالة", st == 200 and all(x["region_id"] == mk for x in ls2["items"]) and ls2["total"] >= 1)
ok("العدّادات موجودة (new/seen/fixed)", st == 200 and set(["new", "seen", "fixed"]).issubset(set(ls2["counts"].keys())))
st, cat = call("GET", "/admin/errors/codes", None, at)
codes = {x["code"] for x in cat["codes"]}
ok("كتالوج الأكواد متاح للوحة وفيه الأكواد الجديدة",
   st == 200 and {"SAVE_CONFIRM_CANCELLED", "NO_COURIER_COVERAGE", "REGION_INACTIVE", "not_found"} <= codes)

# 6) كتالوج واحد: كل كود في السجل موجود في الكتالوج (مفيش كود شبح)
catalog = error_catalog()
bad = [x["code"] for x in rows() if x["code"] and x["code"] not in catalog]
ok("كل كود اتسجل موجود في الكتالوج (المخالف: %s)" % bad[:3], not bad)

# 7) التطبيق/اللوحة: كود معروف يتسجل، وكود مجهول بيترفض
st, body = call("POST", "/app/error", {"message": "حفظ اتلغى", "code": "SAVE_CONFIRM_CANCELLED", "screen": "dispatch", "endpoint": "/admin/rx/routing-settings", "method": "POST"}, at)
ok("لوحة/تطبيق: SAVE_CONFIRM_CANCELLED اتسجل من العميل (%s)" % st, st == 201 and bool(rows("SAVE_CONFIRM_CANCELLED")))
st2, _ = call("POST", "/app/error", {"message": "x", "code": "MADE_UP_CODE"}, at)
ok("كود مش في الكتالوج بيترفض 400", st2 == 400)
# 8) الكود وحده يكفي (بلا نص): الرسالة العربية من الكتالوج، والـhttp_status فاضي للكود اللي مش HTTP
st, body = call("POST", "/app/error", {"code": "SAVE_CONFIRM_CANCELLED", "screen": "dispatch"}, at)
r = rows("SAVE_CONFIRM_CANCELLED")
catalog_msg = error_catalog()["SAVE_CONFIRM_CANCELLED"]["message_ar"]
ok("كود بلا رسالة: 201 والرسالة العربية اتاخدت من الكتالوج (%r)" % (r[-1]["message"] if r else None), st == 201 and r[-1]["message"] == catalog_msg)
ok("الكود اللي مش HTTP: http_status فاضي و severity=info", r[-1]["http_status"] is None and r[-1]["severity"] == "info")

# 9) عدّاد الهيدر في /admin/overview = عدد الأخطاء الجديدة
st, ov = call("GET", "/admin/overview", None, at)
ok("نظرة عامة فيها عدّاد أخطاء جديد (%s)" % (ov.get("errors") if st == 200 else st), st == 200 and ov["errors"]["new"] >= 1 and ov["errors"]["new_hits"] >= ov["errors"]["new"])

# 10) شاشة «سجل الأخطاء»: الفلاتر المطلوبة (كود/منطقة/تاريخ) + عرض الكود + العدّاد — فحص على المصدر نفسه
src = open(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "static", "js", "admin.js"), encoding="utf-8").read()
scr = src[src.index("V.errlog="):src.index("window.erlPg=")]
need = {"فلتر الكود": "erl-c", "فلتر المنطقة": "erl-r", "تاريخ من": "erl-from", "تاريخ إلى": "erl-to",
        "العدّاد في الهيدر": "C.new", "عرض الكود": "e.code", "http_status": "e.http_status", "الطريقة والمسار": "e.method",
        "بيانات الطلب": "e.payload", "زر الحالة": "erlSt("}
missing = [k for k, v in need.items() if v not in scr]
ok("شاشة سجل الأخطاء فيها: %s" % (", ".join(need) if not missing else "ناقص " + ", ".join(missing)), not missing)
ok("عدّاد التبويب في القائمة الجانبية من /admin/overview", "OV.errors" in src and "k==='errlog'" in src)
# 11) عيب القفل (7 ديسمبر): 4xx بعد UPDATE بصفر صفوف لازم يرد فورًا.
# قبل الإصلاح كان التسجيل بيفتح اتصال تاني جوه send() وقت ما اتصال الطلب ماسك قفل الكتابة،
# فالرد كان بيستنى 10 ثواني (busy_timeout) والعميل بيفصل. الإصلاح: الكتابة مؤجّلة لبعد c.close().
_t0 = time.time()
st, body = call("POST", "/admin/errors/999999/status", {"status": "seen"}, at)
_dt = time.time() - _t0
ok("404 بعد UPDATE بصفر صفوف رد في %.2f ثانية (مش 10 ثواني قفل)" % _dt, st == 404 and _dt < 2.0)
ok("والصف اتسجل بعد ما الرد خرج", bool(rows("not_found")))
print("DONE")
