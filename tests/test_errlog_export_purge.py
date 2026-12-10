import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""سجل الأخطاء: تصدير CSV + تفضية يدوية بتأكيد العدد (10 ديسمبر 2026).

قرار المالك: التفصية تبقى زرار في لوحة الإدارة، بتأكيد صريح وعدد، ومن غير أي مسح تلقائي.
الفحص ده بيتأكد من: الصلاحيات على السيرفر، إن التصدير بيطلع ملف نضيف، إن التفصية بترفض
لما العدد ما يطابقش، وإن مفيش أي حاجة بتتفضّى لوحدها.
"""
import os, sys, json, tempfile, threading, time, socket, sqlite3, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
_s = socket.socket(); _s.bind(("127.0.0.1", 0)); PORT = _s.getsockname()[1]; _s.close()
BASE = "http://127.0.0.1:%d" % PORT
DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)
F, RESULTS = [], []


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c: F.append(n)


def call(m, p, d=None, t=None, raw=False):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r, timeout=10)
        body = x.read()
        try: return x.status, (body if raw else json.loads(body)), dict(x.headers)
        except Exception: return x.status, body, dict(x.headers)
    except urllib.error.HTTPError as e:
        body = e.read()
        try: return e.code, (body if raw else json.loads(body)), dict(e.headers)
        except Exception: return e.code, body, dict(e.headers)


def wait_rows(n, timeout=4.0):
    """صفوف السجل بتتكتب بعد ما الرد يخلص — بنستنى وصول العدد بدل قراءة فورية."""
    end = time.time() + timeout
    while time.time() < end:
        if q("SELECT COUNT(*) FROM error_log")[0][0] >= n: return
        time.sleep(0.05)
    time.sleep(0.2)


def q(sql, *a):
    c = sqlite3.connect(DB)
    try:
        r = c.execute(sql, a).fetchall(); c.commit(); return r
    finally:
        c.close()


def wait_endpoint(path, n=1, timeout=4.0):
    """بيستنى وصول صف الخطأ بتاع المسار ده تحديدًا.

    العدّاد الكلي مش مقياس هنا: السجل بيكون فيه صفوف من فحوص سابقة، فانتظار «العدد >= n»
    بيرجع فورًا قبل ما الصف الجديد يتكتب، والفحص يفشل أو ينجح حسب التوقيت.
    """
    end = time.time() + timeout
    while time.time() < end:
        if q("SELECT COUNT(*) FROM error_log WHERE endpoint=?", path)[0][0] >= n: return
        time.sleep(0.05)
    time.sleep(0.2)


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/register", {"phone": "01055500001", "name": "موظف", "password": "password1"})
st_tok = call("POST", "/login", {"phone": "01055500001", "password": "password1"})[1]["token"]
q("UPDATE users SET role='staff' WHERE phone='01055500001'")
staff_id = q("SELECT id FROM users WHERE phone='01055500001'")[0][0]

# نصنع صفوف أخطاء حقيقية: طلبات على مسارات مش موجودة
for i in range(3):
    call("GET", "/nope-%d" % i, None, at)
wait_rows(1)
rows = q("SELECT COUNT(*) FROM error_log")[0][0]
hits = q("SELECT COALESCE(SUM(count),0) FROM error_log")[0][0]
ok("real failures land in the error log first", rows >= 1 and hits >= 3, (rows, hits))

# ١) التصدير محتاج تسجيل دخول
st, body, _h = call("GET", "/admin/errors/export")
ok("export without a token is refused", st == 401, st)

# ٢) الموظف الافتراضي بيقرا السجل (نفس صلاحية شاشة سجل الأخطاء) → التصدير متاح
st, raw, hd = call("GET", "/admin/errors/export", None, st_tok, raw=True)
ok("staff can export by default, like they can read the errors screen", st == 200 and isinstance(raw, bytes), (st, str(raw)[:80]))

# ٣) ولو الأدمن قفل منح errlog للموظف → 403 (الصلاحية بتتحقق على السيرفر)
q("INSERT OR REPLACE INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,'errlog','read',0,?,?)", staff_id, 1, int(time.time()))
st, body, _h = call("GET", "/admin/errors/export", None, st_tok)
ok("a staff member denied the errlog grant cannot export", st == 403, st)
q("INSERT OR REPLACE INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,'errlog','read',1,?,?)", staff_id, 1, int(time.time()))
st, raw, hd = call("GET", "/admin/errors/export", None, st_tok, raw=True)
ok("staff with errlog read can export", st == 200 and isinstance(raw, bytes) and raw.startswith(b"\xef\xbb\xbf"), (st, raw[:20]))
ok("the CSV has a header row and the real rows", raw.count(b"\n") >= 4 and b"endpoint" in raw.split(b"\n")[0], raw[:120])
ok("the CSV is served as a download", "attachment" in (hd.get("Content-Disposition") or ""), hd.get("Content-Disposition"))

# ٤) التفصية للموظف ممنوعة حتى بمنح الكتابة
q("INSERT OR REPLACE INTO staff_grants(user_id,key,mode,allowed,updated_by,updated_at) VALUES(?,'errlog','write',1,?,?)", staff_id, 1, int(time.time()))
st, body, _h = call("POST", "/admin/errors/purge", {"confirm_count": rows}, st_tok)
ok("purge stays admin-only even with the errlog write grant", st == 403, st)

# ٥) التفصية بعدد غلط = مرفوضة، ومفيش صف واحد اتحذف
time.sleep(0.3)
rows = q("SELECT COUNT(*) FROM error_log")[0][0]  # العدد الحالي بعد صفوف الـ403 اللي اتسجلت فوق
# بنقارن المعرّفات مش العدّاد: طلب التفصية المرفوض نفسه بيتسجل صف خطأ في نفس السجل،
# فالعدد ممكن يزيد صف من غير أي حذف — وكان ده بيفشّل الفحص على عدّاء مشغول (توقيت كتابة الصف).
# مقارنة المعرّفات أقوى: بتثبت إن ولا صف قديم اختفى، مهما اتسجل صفوف جديدة.
before_ids = {r[0] for r in q("SELECT id FROM error_log")}
st, body, _h = call("POST", "/admin/errors/purge", {"confirm_count": rows + 7}, at)
ok("purge with a mismatched count is refused", st in (400, 409), (st, body))
missing_ids = before_ids - {r[0] for r in q("SELECT id FROM error_log")}
ok("nothing was deleted after the refused purge", not missing_ids, sorted(missing_ids))
st, body, _h = call("POST", "/admin/errors/purge", {}, at)
ok("purge without any count is refused", st == 400, (st, body))

# ٦) مفيش مسح تلقائي: نضرب طلب غلط جديد ونتأكد إنه لسه موجود
call("GET", "/nope-again", None, at)
wait_endpoint("/api/nope-again")
ok("a new failure is still recorded (no automatic purge)", q("SELECT COUNT(*) FROM error_log WHERE endpoint='/api/nope-again'")[0][0] == 1)

# ٧) التفصية بالعدد الصح = تحذف بالظبط اللي الشاشة عرضته
now_rows = q("SELECT COUNT(*) FROM error_log")[0][0]
st, body, _h = call("POST", "/admin/errors/purge", {"confirm_count": now_rows}, at)
ok("purge with the exact count deletes the rows", st == 200 and body.get("deleted") == now_rows, (st, body))
ok("the log is empty afterwards", q("SELECT COUNT(*) FROM error_log")[0][0] == 0, q("SELECT COUNT(*) FROM error_log")[0][0])
ok("the purge is written to the audit log", q("SELECT COUNT(*) FROM audit_log WHERE action='errorlog.purge'")[0][0] >= 1)

# ٨) والفلتر: تفصية حالة معينة ما تمسش الحالات التانية
call("GET", "/nope-x", None, at)
wait_endpoint("/api/nope-x")
q("UPDATE error_log SET status='seen'")
call("GET", "/nope-y", None, at)
wait_endpoint("/api/nope-y")
seen = q("SELECT COUNT(*) FROM error_log WHERE status='seen'")[0][0]
st, body, _h = call("POST", "/admin/errors/purge", {"confirm_count": seen, "status": "seen"}, at)
ok("a filtered purge only removes that status", st == 200 and body.get("deleted") == seen and q("SELECT COUNT(*) FROM error_log")[0][0] == 1, (st, body, q("SELECT COUNT(*) FROM error_log")[0][0]))

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F: print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
