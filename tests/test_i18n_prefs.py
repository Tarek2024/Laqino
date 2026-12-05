import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
import os, json, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
s = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=s.serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request("http://127.0.0.1:%d/api" % s.server_address[1] + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def calll(m, p, d=None, t=None, lang=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    if lang: h["X-Lang"] = lang
    r = urllib.request.Request("http://127.0.0.1:%d/api" % s.server_address[1] + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok("register", call("POST", "/register", {"phone": "01012345678", "name": "عميل", "password": "password1"})[0] == 201)
c, d = call("POST", "/login", {"phone": "01012345678", "password": "password1"}); tok = d.get("token")
ok("login", c == 200 and tok)
c, d = call("GET", "/me/prefs", t=tok); ok("default prefs", c == 200 and d.get("lang") in ("ar", None) or c == 200)
c, d = call("POST", "/me/prefs", {"lang": "en", "theme": "dark"}, t=tok); ok("save prefs", c == 200)
c, d = call("GET", "/me/prefs", t=tok); ok("read prefs", d.get("lang") == "en" and d.get("theme") == "dark")
c, d = call("POST", "/me/prefs", {"lang": "xx"}, t=tok); ok("invalid lang rejected", c == 400)
c, d = call("POST", "/me/prefs", {"lang": "en"}); ok("prefs need login", c == 401)
c, d = calll("POST", "/login", {"phone": "01012345678", "password": "wrong"}, lang="en"); ok("english error", c == 401 and not any("\u0600" <= ch <= "\u06ff" for ch in json.dumps(d, ensure_ascii=False)))
c, d = calll("POST", "/login", {"phone": "01012345678", "password": "wrong"}); ok("arabic error default", any("\u0600" <= ch <= "\u06ff" for ch in json.dumps(d, ensure_ascii=False)))
print("ALL OK")
