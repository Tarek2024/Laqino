import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# حجز إعلان سوق الصيدليات داخل المحافظة (11 ديسمبر 2026): كان أي صيدلية تحجز إعلان أي محافظة وتاخد رقم البائع.
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, testutil
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123"); testutil.seed_zones()
PORT = 9010; BASE = "http://127.0.0.1:%d/api" % PORT; DB = os.environ["LAQINO_DB"]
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

zones = q("SELECT id FROM regions ORDER BY id LIMIT 3")
z1, z2 = zones[0]["id"], zones[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]

def pharmacy(phone, zone):
    call("POST", "/register", {"phone": phone, "name": "ص" + phone[-2:], "password": "password1"})
    t = call("POST", "/login", {"phone": phone, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    c = sqlite3.connect(DB)
    c.execute("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at) VALUES(?,?,?,?,?,'approved',?)",
              (uid, "صيدلية " + phone[-2:], "pharmacy", zone, "شارع", int(time.time())))
    c.commit(); c.close()
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return t, uid

seller_t, seller = pharmacy("01083330001", z1)     # بائع في محافظة 1
same_t, same = pharmacy("01083330002", z1)         # صيدلية نفس المحافظة
other_t, other = pharmacy("01083330003", z2)       # صيدلية محافظة تانية

import base64, struct, zlib
def png():
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return base64.b64encode(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"".join(b"\x00" + bytes([9, 90, 150]) * 8 for _ in range(8)))) + ch(b"IEND", b"")).decode()
img = png()
f1 = call("POST", "/files", {"data": img}, seller_t)[1]["id"]
f2 = call("POST", "/files", {"data": img}, seller_t)[1]["id"]
_c = sqlite3.connect(DB)
for _f in (f1, f2):
    _c.execute("INSERT INTO market_files(file_id,user_id,created_at) VALUES(?,?,?)", (_f, seller, int(time.time())))
_c.commit(); _c.close()
d = {"title": "بانادول", "details": "علبة", "qty": 10, "expiry_date": "2027-12-31", "orig_price": 50, "price": 30, "image_file_ids": [f1, f2]}
s, b = call("POST", "/provider/exchange", d, seller_t)

ok("إنشاء إعلان من صيدلية معتمدة", s == 200)
lid = b.get("id")
call("POST", "/admin/exchange/%d/review" % lid, {"status": "approved"}, at)
ok("الإعلان معتمد في القاعدة", q("SELECT status FROM exchange_deals WHERE id=?", lid)[0]["status"] == "approved")

s, b = call("POST", "/provider/exchange/%d/reserve" % lid, {}, other_t)
ok("صيدلية من محافظة تانية مرفوضة 403", s == 403)
ok("ومفيش رقم بائع في الرد", "seller" not in b and "phone" not in json.dumps(b, ensure_ascii=False))
ok("والإعلان لسه متاح (ما اتقفلش)", q("SELECT status FROM exchange_deals WHERE id=?", lid)[0]["status"] == "approved")

s, b = call("POST", "/provider/exchange/%d/reserve" % lid, {}, same_t)
ok("صيدلية نفس المحافظة بتحجز", s == 200)
ok("والإعلان اتقفل عليها", q("SELECT status,reserved_by FROM exchange_deals WHERE id=?", lid)[0]["reserved_by"] == same)
ok("ورقم البائع رجع للي حجز في نفس المحافظة", bool(b.get("seller")))
print("كل اختبارات حجز سوق الصيدليات نجحت", flush=True)
