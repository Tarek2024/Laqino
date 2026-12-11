import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# اطلاع الأدمن على المحادثة (11 ديسمبر 2026): كان أي بلاغ — حتى المقفول — بيفضل يفتح المحادثة وصورها للأبد.
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 9013; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def q(sql, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r

call("POST", "/register", {"phone": "01086660001", "name": "بائع", "password": "password1"})
st = call("POST", "/login", {"phone": "01086660001", "password": "password1"})[1]["token"]
call("POST", "/register", {"phone": "01086660002", "name": "مشتري", "password": "password1"})
bt = call("POST", "/login", {"phone": "01086660002", "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
zone = q("SELECT id FROM regions LIMIT 1")[0]["id"]
if not q("SELECT id FROM categories WHERE section='souq'"):
    c = sqlite3.connect(DB); c.execute("INSERT INTO categories(section,slug,name_ar,is_active) VALUES('souq','furn','أثاث',1)"); c.commit(); c.close()
cat = q("SELECT id FROM categories WHERE section='souq' LIMIT 1")[0]["id"]
c = sqlite3.connect(DB); c.execute("UPDATE categories SET is_active=1 WHERE id=?", (cat,)); c.commit(); c.close()
s, b = call("POST", "/listings", {"title": "كرسي", "description": "وصف", "price": 100, "category_id": cat, "region_id": zone, "condition": "used"}, st)
lid = b.get("id") or b.get("listing_id")
call("POST", "/admin/listings/%d/review" % lid, {"status": "approved"}, at)
s, b = call("POST", "/listings/%d/chat" % lid, {}, bt)
tid = b["thread_id"]
call("POST", "/chats/%d/messages" % tid, {"text": "رسالة"}, bt)
s, b = call("POST", "/chats/%d/report" % tid, {"reason": "إساءة"}, bt)
ok("البلاغ اتسجل", s == 200)
rid = q("SELECT id FROM chat_reports WHERE thread_id=? ORDER BY id DESC", tid)[0]["id"]
ok("الأدمن بيقرا المحادثة والبلاغ مفتوح", call("GET", "/admin/chats/%d" % tid, None, at)[0] == 200)
s, b = call("POST", "/admin/chats/reports/%d/resolve" % rid, {"status": "resolved"}, at)
ok("البلاغ اتقفل", s == 200)
ok("بعد القفل الأدمن مبيقراش المحادثة (404)", call("GET", "/admin/chats/%d" % tid, None, at)[0] == 404)
ok("ومبيقراش صورها كمان", call("GET", "/admin/chats/%d/images/1" % tid, None, at)[0] == 404)
ok("صاحب المحادثة نفسه لسه بيقراها عادي", call("GET", "/chats/%d" % tid, None, bt)[0] == 200)
print("كل اختبارات اطلاع الأدمن نجحت", flush=True)
