import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# وضع «محادثة فقط» (11 ديسمبر 2026): رقم البائع مخفي، والنص في المحادثة ما ينفعش يبقى بابًا خلفيًا للرقم.
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 8999; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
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

call("POST", "/register", {"phone": "01082220001", "name": "بائع", "password": "password1"})
st = call("POST", "/login", {"phone": "01082220001", "password": "password1"})[1]["token"]
call("POST", "/register", {"phone": "01082220002", "name": "مشتري", "password": "password1"})
bt = call("POST", "/login", {"phone": "01082220002", "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
zone = q("SELECT id FROM regions LIMIT 1")[0]["id"]
if not q("SELECT id FROM categories WHERE section='souq'"):
    c = sqlite3.connect(DB); c.execute("INSERT INTO categories(section,slug,name_ar,is_active) VALUES('souq','furn','أثاث',1)"); c.commit(); c.close()
cat = q("SELECT id FROM categories WHERE section='souq' LIMIT 1")[0]["id"]
c = sqlite3.connect(DB); c.execute("UPDATE categories SET is_active=1 WHERE id=?", (cat,)); c.commit(); c.close()

def listing(mode):
    s, b = call("POST", "/listings", {"title": "كرسي", "description": "وصف", "price": 100, "category_id": cat,
                                      "region_id": zone, "condition": "used", "contact_mode": mode}, st)
    lid = b.get("id") or b.get("listing_id")
    call("POST", "/admin/listings/%d/review" % lid, {"status": "approved"}, at)
    return lid

# ١) وضع «محادثة فقط»: الرقم ممنوع في الرسالة
lid = listing("chat")
ok("contact_mode في القاعدة chat", q("SELECT contact_mode FROM listings WHERE id=?", lid)[0]["contact_mode"] == "chat")
s, b = call("GET", "/listings/%d/contact" % lid, None, bt)
ok("نداء الرقم بيرجع 403", s == 403)
s, b = call("POST", "/listings/%d/chat" % lid, {}, bt)
ok("فتح محادثة مسموح", s in (200, 201))
tid = b.get("thread_id") or b.get("id")
s, b = call("POST", "/chats/%d/messages" % tid, {"text": "اتصل بي 01082220001"}, bt)
ok("رقم في رسالة المحادثة مرفوض", s == 400)
s, b = call("POST", "/chats/%d/messages" % tid, {"text": "الكرسي لسه موجود؟"}, bt)
ok("رسالة عادية مقبولة", s == 201)
s, b = call("POST", "/chats/%d/messages" % tid, {"text": "رقمي ٠١٠٨٢٢٢٠٠٠١"}, bt)
ok("رقم بالأرقام العربية مرفوض كمان", s == 400)

# ٢) وضع both: الرقم مسموح زي ما هو
lid2 = listing("both")
s, b = call("POST", "/listings/%d/chat" % lid2, {}, bt)
tid2 = b.get("thread_id") or b.get("id")
s, b = call("POST", "/chats/%d/messages" % tid2, {"text": "اتصل بي 01082220001"}, bt)
ok("في وضع both الرقم في الرسالة مسموح (صفر تغيير)", s == 201)
s, b = call("GET", "/listings/%d/contact" % lid2, None, bt)
ok("وفي وضع both نداء الرقم بيرجع 200", s == 200 and b.get("phone") == "01082220001")
print("كل اختبارات إخفاء الرقم نجحت", flush=True)
