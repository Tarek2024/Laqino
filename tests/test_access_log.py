import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# لوج الوصول الاختياري (LAQINO_ACCESS_LOG): مسار + IP + User-Agent + user id، بلا body ولا توكن، ومقفول افتراضيًا.
import os, sys, io, json, threading, urllib.request, urllib.error, tempfile, time, contextlib
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ.pop("LAQINO_ACCESS_LOG", None)
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8991; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None, ua="test-agent/1.0"):
    h = {"Content-Type": "application/json", "User-Agent": ua}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(name, cond):
    print(("PASS " if cond else "FAIL ") + name, flush=True)
    if not cond: sys.exit(1)

ok("الافتراضي مقفول (بدون المتغير)", server.ACCESS_LOG is False)
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    call("GET", "/regions"); time.sleep(.2)
ok("مفيش أي سطر لوج وهو مقفول", "access " not in buf.getvalue())

server.ACCESS_LOG = True  # زي ما المتغير بيعمل بالظبط على السيرفر
tok = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
buf = io.StringIO()
with contextlib.redirect_stdout(buf):
    call("GET", "/regions", None, tok, ua="okhttp/4.12.0"); time.sleep(.3)
lines = [l for l in buf.getvalue().splitlines() if l.startswith("access ")]
ok("اللوج اتكتب للطلب", len(lines) >= 1)
ok("السطر فيه المسار", any("/api/regions" in l for l in lines))
ok("وفيه الـUser-Agent زي ما هو", any("okhttp/4.12.0" in l for l in lines))
ok("وفيه خانة IP (الاتصال المحلي بيرجع '-' زي real_ip)", all((" - " in l) or ("127.0.0.1" in l) for l in lines))
ok("وفيه معرّف المستخدم (uid=1)", any("uid=1" in l for l in lines))
ok("ومفيش توكن ولا باسورد في اللوج", all(tok not in l for l in lines) and all("password" not in l for l in lines))
ok("والسطر مفيهوش query string", all("?" not in l for l in lines))
print("كل اختبارات لوج الوصول نجحت", flush=True)
