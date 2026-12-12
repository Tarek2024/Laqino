import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""قفل /health على الأدمن (١٢ ديسمبر ٢٠٢٦).

السبب: /health كان بيرجّع boot_id وboot_at وuptime وpid لأي حد على الإنترنت — تفاصيل داخلية
بتفيد أي حد بيراقب السيرفر من بره. القفل: /health للأدمن بس، و/healthz يفضل مفتوح كفحص حياة
بسيط ({ok:true}) لأن سكربت النشر والمراقبة بيعتمدوا عليه.

الفحوص:
1. /healthz من غير تسجيل دخول -> 200 {"ok": true}.
2. /health من غير تسجيل دخول -> 401 ومفيش أي تفاصيل إقلاع في الرد.
3. /health بحساب عميل -> 401.
4. /health بحساب أدمن -> 200 وفيه boot_id وuptime_s.
"""
import os, sys, json, tempfile, threading, socket, time, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer

F = []
N = [0]


def ok(name, cond, note=""):
    N[0] += 1
    print(("PASS " if cond else "FAIL ") + name + (" :: " + str(note) if note and not cond else ""), flush=True)
    if not cond:
        F.append(name)


server.init("01000000000", "AdminPass123")
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)


def get(path, tok=None):
    r = urllib.request.Request(BASE + path, headers={"Authorization": "Bearer " + tok} if tok else {})
    try:
        x = urllib.request.urlopen(r, timeout=10)
        return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def login(phone, pw):
    r = urllib.request.Request(BASE + "/api/login", json.dumps({"phone": phone, "password": pw}).encode(), {"Content-Type": "application/json"})
    x = urllib.request.urlopen(r, timeout=10)
    return json.loads(x.read())["token"]


st, j = get("/healthz")
ok("/healthz stays public for liveness", st == 200 and j == {"ok": True}, (st, j))

st, j = get("/health")
ok("anonymous /health -> 401", st == 401, (st, j))
ok("anonymous /health leaks no boot details", "boot_id" not in json.dumps(j) and "uptime_s" not in json.dumps(j), j)

r = urllib.request.Request(BASE + "/api/register", json.dumps({"phone": "01066660011", "name": "h", "password": "password1"}).encode(), {"Content-Type": "application/json"})
urllib.request.urlopen(r, timeout=10)
ut = login("01066660011", "password1")
st, j = get("/health", tok=ut)
ok("customer /health -> 401", st == 401, (st, j))

at = login("01000000000", "AdminPass123")
st, j = get("/health", tok=at)
ok("admin /health -> 200", st == 200, (st, j))
ok("admin /health returns boot_id and uptime", bool(j.get("boot_id")) and "uptime_s" in j and j.get("ok") is True, j)

print("== %d checks, %d failed ==" % (N[0], len(F)))
if F:
    print("FAILED:", "; ".join(F))
    raise SystemExit(1)
print("ALL PASSED")
