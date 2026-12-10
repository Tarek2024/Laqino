import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""سجل الأخطاء بيسجّل الحساب اللي اتحاول عليه في الدخول الفاشل (10 ديسمبر 2026).

المطلوب من المالك: نعرف مين بيحاول يدخل بباسورد غلط، من غير ما نخزّن الرقم الكامل.
الفحص ده بيتأكد من:
1. محاولة فاشلة (401) → صف في error_log بمعرّف مقنّع (آخر ٤ أرقام) + بصمة ثابتة + مصدر المحاولة.
2. محاولة من التطبيق (User-Agent بتاع Dart + X-App-Version) → client=app وإصدار التطبيق متسجل.
3. القفل (429) → نفس المعرّف + سبب القفل (ip+phone / phone / ip).
4. سلوك الدخول والقفل نفسه ما اتغيرش: نفس رسائل 401 و429، والدخول الصح بيشتغل.
5. الرقم الكامل مش متخزّن في أي عمود في سجل الأخطاء.
"""
import os, sys, json, tempfile, threading, time, socket, sqlite3, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)

WEB_UA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Safari/604.1"
APP_UA = "Dart/3.5 (dart:io)"
F = []
RESULTS = []


def ok(n, c, note=""):
    print(("PASS " if c else "FAIL ") + n + (" :: " + str(note) if note and not c else ""), flush=True)
    RESULTS.append((n, bool(c)))
    if not c:
        F.append(n)


def post(path, body, ua=WEB_UA, xff=None, extra=None):
    hd = {"Content-Type": "application/json", "User-Agent": ua}
    if xff: hd["X-Forwarded-For"] = xff
    hd.update(extra or {})
    r = urllib.request.Request(BASE + "/api" + path, json.dumps(body).encode(), hd, method="POST")
    try:
        x = urllib.request.urlopen(r, timeout=10)
        return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def wait_rows(pred, timeout=4.0):
    """صفوف السجل بتتكتب بعد ما الرد يخلص (تأجيل متعمّد في السيرفر) — فبنستنى شوية بدل قراءة فورية."""
    end = time.time() + timeout
    while True:
        rs = rows()
        if pred(rs) or time.time() > end:
            return rs
        time.sleep(0.1)


def rows(where="", args=()):
    c = sqlite3.connect(DB)
    c.row_factory = sqlite3.Row
    try:
        return [dict(r) for r in c.execute("SELECT * FROM error_log WHERE endpoint='/api/login' " + where + " ORDER BY id", args)]
    finally:
        c.close()


PH = "01012345678"
post("/register", {"phone": PH, "name": "سارة", "password": "password1"})

# 1) محاولة فاشلة من الويب
st, body = post("/login", {"phone": PH, "password": "wrong-pass"})
ok("a wrong password still answers 401 with the same message", st == 401 and body.get("error") == "بيانات الدخول غير صحيحة", (st, body))
allr = wait_rows(lambda rs: any(r["http_status"] == 401 for r in rs))
web = [r for r in allr if r["http_status"] == 401]
ok("the failed login is in the error log", bool(web), allr)
if web:
    r = web[0]
    ok("the log keeps a masked account (last 4 digits only)", r["acct"] == "****5678", r["acct"])
    ok("the log keeps a stable hash of the account", r["acct_hash"] and len(r["acct_hash"]) == 12, r["acct_hash"])
    ok("the log says the attempt came from the web", r["client"] == "web", r["client"])

# 2) محاولة من التطبيق (Dart) — صف تاني بنفس الحساب؟ لأ: نفس البصمة بتجمّع، فبنتأكد إن المصدر والإصدار اتسجلوا
st, body = post("/login", {"phone": PH, "password": "wrong-pass"}, ua=APP_UA, xff="41.32.10.7", extra={"X-App-Version": "2.3.1"})
app_rows = [r for r in wait_rows(lambda rs: any(r["client"] == "app" for r in rs)) if r["client"] == "app"]
ok("an app attempt is logged as client=app with the app version", bool(app_rows) and app_rows[0]["app_version"] == "2.3.1",
   [(r["client"], r["app_version"]) for r in rows()])
ok("app and web attempts of the same account share one stable account hash",
   bool(app_rows) and app_rows[0]["acct_hash"] == web[0]["acct_hash"], app_rows[:1])

# 3) القفل: ٥ محاولات من نفس الـIP والرقم → السادسة 429
code = None
for i in range(6):
    st, body = post("/login", {"phone": PH, "password": "wrong-pass"}, xff="41.32.99.1")
    if st == 429:
        code = body.get("error")
        break
ok("the 6th attempt from the same IP+phone is locked with the same 429 message",
   code == "محاولات كثيرة، حاول بعد 15 دقيقة", (st, code))
locked = [r for r in wait_rows(lambda rs: any(r["http_status"] == 429 for r in rs)) if r["http_status"] == 429]
ok("the lock is logged with the masked account too", bool(locked) and locked[0]["acct"] == "****5678", locked[:1])
ok("the lock row records why it was locked (ip+phone)",
   bool(locked) and '"lock_reason": "ip+phone"' in (locked[0]["payload"] or ""), locked[:1])

# 4) القفل على الرقم لوحده: رقم تاني، ٢٥ محاولة من ٢٥ IP مختلف
PH2 = "01099998888"
post("/register", {"phone": PH2, "name": "حساب تاني", "password": "password1"})
reason = None
for i in range(27):
    st, body = post("/login", {"phone": PH2, "password": "wrong-pass"}, xff="41.40.0.%d" % (i + 1))
    if st == 429:
        reason = [r for r in wait_rows(lambda rs: any(r["http_status"] == 429 and r["acct"] == "****8888" for r in rs))
                  if r["http_status"] == 429 and r["acct"] == "****8888"]
        break
ok("the per-phone lock fires and logs reason=phone",
   bool(reason) and '"lock_reason": "phone"' in (reason[0]["payload"] or ""), reason[:1])

# 5) سلوك الدخول ما اتغيرش: حساب نضيف + الباسورد الصح = 200
PH3 = "01077776666"
post("/register", {"phone": PH3, "name": "حساب سليم", "password": "password1"})
st, body = post("/login", {"phone": PH3, "password": "password1"})
ok("a correct login still returns a token", st == 200 and bool(body.get("token")), (st, body))

# 6) الرقم الكامل مش في أي مكان في السجل
c = sqlite3.connect(DB)
c.row_factory = sqlite3.Row
cols = [r["name"] for r in c.execute("PRAGMA table_info(error_log)")]
blob = []
for r in c.execute("SELECT * FROM error_log"):
    for k in cols:
        if isinstance(r[k], str): blob.append(r[k])
c.close()
dump = "\n".join(blob)
leaks = [p for p in (PH, PH[1:], "+20" + PH[1:], PH2, PH2[1:], PH3, PH3[1:]) if p in dump]
ok("the full phone number is never stored anywhere in the error log", not leaks, leaks)

print()
print("== %d checks, %d failed ==" % (len(RESULTS), len(F)))
if F:
    for n in F:
        print("FAILED:", n)
    sys.exit(1)
print("ALL PASSED")
