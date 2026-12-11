import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ٢٣ من المتوسط (11 ديسمبر 2026): «تأكيد» منتج الصيدلية كان بيقرا available غلط —
bool("false") = True، فالعميل اللي يبعت النص "false" بيسيب المنتج متاح. التست بيثبت إن
"false"/"0"/"no"/"" بقت «غير متاح»، وإن true/1 لسه «متاح» زي الأول."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3
TMP = tempfile.mkdtemp(prefix="laqino-prodav-")
os.environ["LAQINO_DB"] = os.path.join(TMP, "t.db"); os.environ["LAQINO_UPLOADS"] = os.path.join(TMP, "up"); os.makedirs(os.environ["LAQINO_UPLOADS"])
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
from http.server import ThreadingHTTPServer
assert os.path.realpath(server.DB).startswith(os.path.realpath(TMP)), "ISOLATION BROKEN"
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")

def ok(n, cond):
    print(("PASS " if cond else "FAIL ") + n)
    if not cond: raise SystemExit(1)

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ph1 = user("01011112222")
u1 = call("GET", "/me", None, ph1)[1]["id"]
call("POST", "/providers/apply", {"name_ar": "صيدلية المتاح", "region_id": 3, "address": "ش"}, ph1)
call("POST", "/admin/providers/%d/review" % u1, {"status": "approved"}, at)
call("POST", "/admin/features", {"products": True}, at)
call("POST", "/admin/products/seed-categories", {}, at)
cos = next(x["id"] for x in call("GET", "/medical/product-categories")[1] if x["name"] == "مستحضرات تجميل")
P = {"title": "كريم مرطب للوجه", "brand": "نيفيا", "description": "مرطب يومي", "category_id": cos, "price": 85}
s, r = call("POST", "/provider/products", P, ph1); pid = r["id"]
call("POST", "/admin/products/%d/review" % pid, {"status": "approved"}, at)

def avail():
    c = sqlite3.connect(os.environ["LAQINO_DB"]); v = c.execute("SELECT available FROM product_offers WHERE id=?", (pid,)).fetchone()[0]; c.close(); return v

for bad in ("false", "0", "no", "", "False", " OFF "):
    call("POST", "/provider/products/%d/confirm" % pid, {"available": bad}, ph1)
    ok("available=%r بقت «غير متاح»" % bad, avail() == 0)
    call("POST", "/provider/products/%d/confirm" % pid, {"available": True}, ph1)
for good in (True, 1, "1", "true", "yes"):
    call("POST", "/provider/products/%d/confirm" % pid, {"available": good}, ph1)
    ok("available=%r لسه «متاح»" % good, avail() == 1)
call("POST", "/provider/products/%d/confirm" % pid, {"available": "false"}, ph1)
call("POST", "/provider/products/%d/confirm" % pid, {}, ph1)
ok("تأكيد من غير available ما بيغيّرش الحالة", avail() == 0)
print("كل اختبارات تأكيد توفر المنتج نجحت")
