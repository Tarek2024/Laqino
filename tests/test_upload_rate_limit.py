import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# حد الرفع الزمني (11 ديسمبر 2026): حلقة رفع+ربط كانت بتصفّر عدّاد الملفات وتفضّي القرص بلا 429.
import os, sys, json, base64, struct, zlib, sqlite3, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8994; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
DB = os.environ["LAQINO_DB"]
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)
def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def png():
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return base64.b64encode(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"".join(b"\x00" + bytes([7, 120, 170]) * 8 for _ in range(8)))) + ch(b"IEND", b"")).decode()
def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r

call("POST", "/register", {"phone": "01070000001", "name": "رفع", "password": "password1"})
tok = call("POST", "/login", {"phone": "01070000001", "password": "password1"})[1]["token"]
uid = call("GET", "/me", None, tok)[1]["id"]
img = png()

ok("الحدود معرّفة زي ما هي", server.UPLOAD_BURST == 30 and server.UPLOAD_DAY == 120)
# نحاكي الهجوم نفسه: كل ملف بيتربط بروشتة فورًا، فعدّاد الملفات المستقلة (20) بيفضل صفر.
import testutil
testutil.seed_zones()
zone = q("SELECT id FROM regions LIMIT 1")[0][0]
q("INSERT INTO prescriptions(customer_id,status,created_at,region_id) VALUES(?, 'pending', ?, ?)", uid, int(time.time()), zone)
rxid = q("SELECT max(id) FROM prescriptions")[0][0]
attached = 0
for i in range(server.UPLOAD_BURST):
    st, body = call("POST", "/files", {"data": img}, tok)
    if st != 201: ok("رفع رقم %d لازم يتقبل، جاب %d" % (i + 1, st), False)
    fid = body.get("id"); q("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(?,?,?)", rxid, fid, attached); attached += 1
ok("كل الرفعات الـ30 اتقبلت وهي مربوطة بروشتة", attached == server.UPLOAD_BURST)
ok("عدّاد الملفات المستقلة لسه صفر (يعني الحد القديم مش هو اللي بيمنع)",
   q("SELECT COUNT(*) FROM files WHERE owner_id=? AND id NOT IN (SELECT file_id FROM rx_images)", uid)[0][0] == 0)
st, body = call("POST", "/files", {"data": img}, tok)
ok("الرفع رقم 31 مرفوض 429", st == 429)
ok("رسالة الرفض واضحة", "كتير" in str(body.get("error", "")))
call("POST", "/register", {"phone": "01070000002", "name": "تاني", "password": "password1"})
tok2 = call("POST", "/login", {"phone": "01070000002", "password": "password1"})[1]["token"]
ok("مستخدم تاني بيرفع عادي", call("POST", "/files", {"data": img}, tok2)[0] == 201)
atok = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
st = 0
for _ in range(35):
    st, _b = call("POST", "/files", {"data": img}, atok)
ok("الأدمن مش متأثر بالحد", st == 201)
print("كل اختبارات حد الرفع نجحت", flush=True)
