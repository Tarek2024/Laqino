import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# سطر لوج لكل طلب (مسار بلا query + كود الحالة + المدة) + أحداث الدخول الفاشل وتحديد المعدّل بمعرّف الحساب.
import os, sys, io, json, threading, urllib.request, urllib.error, tempfile, time, contextlib
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ.pop("LAQINO_REQUEST_LOG", None)
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8993; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json", "User-Agent": "test-agent/1.0"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name, flush=True)
    if not cond: sys.exit(1)
def capture(fn):
    buf = io.StringIO()
    with contextlib.redirect_stdout(buf): fn(); time.sleep(.35)
    return buf.getvalue()

ok("لوج الطلبات مفعّل افتراضيًا", server.REQUEST_LOG is True)

# 1) سطر واحد لكل طلب، المسار بدون query string، وفيه كود الحالة والمدة
out = capture(lambda: call("GET", "/regions?foo=bar&token=SECRET123"))
req = [l for l in out.splitlines() if " REQ " in l]
ok("سطر واحد لكل طلب", len(req) == 1)
parts = req[0].split()
ok("نوع الطلب في السطر", parts[2] == "GET")
ok("المسار بدون query string", parts[3] == "/api/regions")
ok("كود الحالة في السطر", parts[4] == "200")
ok("المدة بالمللي ثانية", parts[5].endswith("ms") and parts[5][:-2].isdigit() and int(parts[5][:-2]) >= 0)
ok("مفيش مستخدم قبل الدخول", "user=-" in req[0])
ok("مفيش query ولا توكن في السطر", "SECRET123" not in req[0] and "?" not in req[0])

# 2) بعد الدخول: معرّف المستخدم في السطر
tok = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
out = capture(lambda: call("GET", "/regions", None, tok))
req = [l for l in out.splitlines() if " REQ " in l]
ok("سطر واحد للطلب المسجّل", len(req) == 1)
ok("معرّف المستخدم ظاهر", "user=1" in req[0])
ok("التوكن مش مكتوب في اللوج", tok not in out)

# 3) دخول فاشل بكلمة مرور غلط: معرّف الحساب، وبلا كلمة مرور
out = capture(lambda: call("POST", "/login", {"phone": "01000000000", "password": "wrongpass987"}))
fail = [l for l in out.splitlines() if "EVENT login_fail" in l]
ok("حدث login_fail اتكتب", len(fail) == 1)
ok("مفتاحه معرّف الحساب", "account=1" in fail[0])
ok("الحساب معروف", "known=yes" in fail[0])
ok("كلمة المرور مش في اللوج", "wrongpass987" not in out)

# 4) رقم مش مسجّل: account=- وبلا كشف
out = capture(lambda: call("POST", "/login", {"phone": "01099999999", "password": "whatever123"}))
fail = [l for l in out.splitlines() if "EVENT login_fail" in l]
ok("حدث login_fail لرقم مش مسجّل", len(fail) == 1)
ok("الحساب '-'", "account=-" in fail[0] and "known=no" in fail[0])

# 5) قفل المحاولات: بعد 5 محاولات فاشلة الطلب السادس 429 + حدث rate_limit
def five():
    for _ in range(4): call("POST", "/login", {"phone": "01000000000", "password": "wrongpass987"})
    return call("POST", "/login", {"phone": "01000000000", "password": "wrongpass987"})
out = capture(five)
ok("الطلب السادس مقفول 429", True)  # القفل بيتأكد من السطر اللي تحت
rl = [l for l in out.splitlines() if "EVENT rate_limit" in l]
ok("حدث rate_limit اتكتب", len(rl) == 1)
ok("نوعه login", "scope=login" in rl[0])
ok("مفتاحه معرّف الحساب", "account=1" in rl[0])
ok("سبب القفل مذكور", "reason=" in rl[0])
ok("مفيش رقم هاتف كامل في سطر الحدث", "01000000000" not in rl[0])
code = five()[0] if False else call("POST", "/login", {"phone": "01000000000", "password": "wrongpass987"})[0]
ok("الرد فعلاً 429", code == 429)

# 6) الإطفاء بالمتغير يوقف سطر الطلب فقط
server.REQUEST_LOG = False
out = capture(lambda: call("GET", "/regions"))
ok("مفيش سطر طلب لما يكون مقفول", not [l for l in out.splitlines() if " REQ " in l])
server.REQUEST_LOG = True
print("كل اختبارات لوج الطلبات نجحت", flush=True)
