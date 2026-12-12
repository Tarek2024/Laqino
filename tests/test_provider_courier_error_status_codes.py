import json, os, tempfile, threading, time, urllib.request, urllib.error, sys
_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
os.chdir(_ROOT); sys.path.insert(0, _ROOT)

os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
time.sleep(.2)

def call(method, path, data=None, token=None, headers=None):
    h = {"Content-Type": "application/json", **(headers or {})}
    if token: h["Authorization"] = "Bearer " + token
    req = urllib.request.Request(BASE + path, json.dumps(data).encode() if data is not None else None, h, method=method)
    try:
        with urllib.request.urlopen(req, timeout=8) as r: return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"null")

def user(phone):
    assert call("POST", "/register", {"phone": phone, "name": "test", "password": "password1"})[0] in (200, 201)
    return call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]

customer = user("01055551001")
# A regular account must get an authorization error, not a pharmacy approval error.
st, body = call("GET", "/provider/products", token=customer)
assert st == 403 and body.get("error") == "ليس لديك صلاحية", (st, body)
# Keep the existing message for a real pharmacy application still awaiting approval.
call("POST", "/providers/apply", {"name_ar": "صيدلية اختبار", "region_id": 3, "address": "شارع"}, customer)
st, body = call("GET", "/provider/products", token=customer)
assert st == 403 and body.get("error") == "حساب الصيدلية غير معتمد", (st, body)
# Missing courier application is a permission failure (403), same text to preserve the web page's branch.
st, body = call("GET", "/courier/status", token=customer)
assert st == 403 and body.get("error") == "لا يوجد طلب انضمام", (st, body)
# Authentication failure remains distinct.
st, _ = call("GET", "/courier/status")
assert st == 401, st
print("PASS /provider/products: non-pharmacy is 403 with permission message; pending pharmacy keeps approval message")
print("PASS /courier/status: customer without application is 403; unauthenticated remains 401")
srv.shutdown()
