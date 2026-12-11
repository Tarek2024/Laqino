import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ٤٢ من المتوسط (11 ديسمبر 2026): البلاغ كان بيقبل إعلان بأي حالة (مسودة/مرفوض/منتهي)
ومن أي محافظة، والفرق بين 200 و404 كان بيقول للمُبلّغ إن الإعلان موجود. التست بيثبت إن
البلاغ بقى بنفس شرط اللوحة: معتمد/محجوز، ساري، وفي محافظة المُبلّغ — وإلا 404 زي أي إعلان مش موجود."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3, datetime
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server
from http.server import ThreadingHTTPServer
from imgutil import png
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]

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

def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]

def sqlv(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
pa, pb, pc = user("01090000801", "صيدلي أ"), user("01090000802", "صيدلي ب"), user("01090000803", "صيدلي ج")
for t in (pa, pb, pc):
    uid = call("GET", "/me", None, t)[1]["id"]
    call("POST", "/providers/apply", {"name_ar": "صيدلية %d" % uid, "region_id": 3, "address": "x"}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
cjid = call("GET", "/me", None, pc)[1]["id"]
sqlv("UPDATE providers SET region_id=99 WHERE user_id=?", cjid)
exp = (datetime.date.today() + datetime.timedelta(days=200)).isoformat()
def img(t): return call("POST", "/listings/images", {"data": png()}, t)[1]["id"]
i1 = img(pa)
D = call("POST", "/provider/exchange", {"title": "أوجمنتين 1 جم", "details": "علبة", "qty": 5, "expiry_date": exp,
                                        "orig_price": 100, "price": 70, "image_file_ids": [i1]}, pa)[1]["id"]
ok("الإعلان لسه pending", sqlv("SELECT status FROM exchange_deals WHERE id=?", D)[0][0] == "pending")
ok("بلاغ على إعلان مش معتمد = 404 (مش 200)", call("POST", "/provider/exchange/%d/report" % D, {"reason": "سعر غلط"}, pb)[0] == 404)
call("POST", "/admin/exchange/%d/review" % D, {"status": "approved"}, at)
ok("الإعلان بقى approved", sqlv("SELECT status FROM exchange_deals WHERE id=?", D)[0][0] == "approved")
ok("بلاغ من صيدلية نفس المحافظة = 200", call("POST", "/provider/exchange/%d/report" % D, {"reason": "سعر غلط"}, pb)[0] == 200)
ok("بلاغ من صيدلية محافظة تانية = 404", call("POST", "/provider/exchange/%d/report" % D, {"reason": "سعر غلط"}, pc)[0] == 404)
ok("بلاغ على إعلانك = 400 زي الأول", call("POST", "/provider/exchange/%d/report" % D, {"reason": "سعر غلط"}, pa)[0] == 400)
sqlv("UPDATE exchange_deals SET expiry_date='2020-01-01' WHERE id=?", D)
ok("بلاغ على إعلان منتهي = 404", call("POST", "/provider/exchange/%d/report" % D, {"reason": "منتهي"}, pb)[0] == 404)
print("كل اختبارات نطاق البلاغ نجحت")
