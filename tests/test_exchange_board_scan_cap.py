import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بند ٤١ من المتوسط (11 ديسمبر 2026): لوحة سوق الصيدليات كانت بتقرا أول SCAN صف (1000) وتفلتر
في بايثون، فمافوق 1000 إعلان النتيجة بتتقص في صمت. التست بيصغّر SCAN لـ2 وينشئ 5 إعلانات
ويثبت إن البحث بيلاقي اللي بعد الدفعة الأولى، وإن الإجمالي صح."""
import os, sys, json, tempfile, threading, urllib.request, urllib.error, time, sqlite3, datetime
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, HERE)
import server, exchange
from http.server import ThreadingHTTPServer
from imgutil import png
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start()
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

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
pa = user("01090000901", "صيدلي بحث")
uid = call("GET", "/me", None, pa)[1]["id"]
call("POST", "/providers/apply", {"name_ar": "صيدلية البحث", "region_id": 3, "address": "x"}, pa)
call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
exp = (datetime.date.today() + datetime.timedelta(days=200)).isoformat()
names = ["أوجمنتين", "بانادول", "فولتارين", "زيرتك", "كونجستال"]
for i, nm in enumerate(names):
    r = call("POST", "/provider/exchange", {"title": nm + " 1 جم", "details": "علبة", "qty": 5, "expiry_date": exp,
                                            "orig_price": 100, "price": 70, "image_file_ids": [call("POST", "/listings/images", {"data": png()}, pa)[1]["id"]]}, pa)
    assert r[0] == 200, r
    call("POST", "/admin/exchange/%d/review" % r[1]["id"], {"status": "approved"}, at)

old_scan = exchange.SCAN
exchange.SCAN = 2  # بنصغّر الدفعة بدل ما ننشئ 1000 إعلان
try:
    st, page = call("GET", "/provider/exchange?limit=50", None, pa)
    ok("اللوحة بترجّع كل الإعلانات مش أول دفعة بس", st == 200 and len(page["items"]) == 5 and page["total"] == 5)
    st, found = call("GET", "/provider/exchange?q=" + urllib.request.quote("كونجستال"), None, pa)
    ok("بحث عن إعلان بعد الدفعة الأولى بيلاقيه", st == 200 and len(found["items"]) == 1 and "كونجستال" in found["items"][0]["title"])
    st, none = call("GET", "/provider/exchange?q=" + urllib.request.quote("حاجة مش موجودة"), None, pa)
    ok("بحث مش موجود بيرجّع صفر", st == 200 and none["items"] == [] and none["total"] == 0)
finally:
    exchange.SCAN = old_scan
print("كل اختبارات سقف قراءة اللوحة نجحت")
