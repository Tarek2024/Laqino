import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# حد الرفع لصيدلية/محل (11 ديسمبر 2026): صيدلية أو محل بيرفع صور أصنافه بالجملة، فحد العميل العادي
# (30 صورة/5 دقايق و120/يوم) كان بيوقفه بـ429 في نص الاستيراد. الحل: حد أعلى لمين عنده صيدلية أو
# محل معتمد، وحد العميل العادي زي ما هو بالحرف. التست ده بيثبت الحالتين على نفس السيرفر.
import os, sys, json, base64, struct, zlib, sqlite3, threading, urllib.request, urllib.error, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8997; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
DB = os.environ["LAQINO_DB"]


def ok(n, c, extra=None):
    print(("PASS " if c else "FAIL ") + n + ("" if c or extra is None else "  <%s>" % (extra,)), flush=True)
    if not c: sys.exit(1)


def call(m, p, d=None, t=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def png():
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return base64.b64encode(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"".join(b"\x00" + bytes([7, 120, 170]) * 8 for _ in range(8)))) + ch(b"IEND", b"")).decode()


def q(sql, *a):
    c = sqlite3.connect(DB); r = c.execute(sql, a).fetchall(); c.commit(); c.close(); return r


img = png()
import testutil
testutil.seed_zones()
ZONE = q("SELECT id FROM regions LIMIT 1")[0][0]


def upload(tok, uid, n):
    """يرفع n صورة ويربط كل واحدة بروشتة — عشان عدّاد الملفات المستقلة (20) ميبقاش هو اللي بيوقفنا،
    ونقيس حد المعدّل الزمني نفسه. بيرجّع أكواد الرد."""
    q("INSERT INTO prescriptions(customer_id,status,created_at,region_id) VALUES(?, 'pending', ?, ?)", uid, int(time.time()), ZONE)
    rxid = q("SELECT max(id) FROM prescriptions")[0][0]
    out = []
    for _ in range(n):
        st, body = call("POST", "/files", {"data": img}, tok)
        out.append(st)
        if st == 201:
            q("INSERT INTO rx_images(prescription_id,file_id,pos) VALUES(?,?,?)", rxid, body.get("id"), len(out))
    return out
ok("حد العميل العادي زي ما هو", server.UPLOAD_BURST == 30 and server.UPLOAD_DAY == 120)
ok("فيه حد أعلى معرّف للصيدلية/المحل", server.UPLOAD_BURST_BULK > server.UPLOAD_BURST and server.UPLOAD_DAY_BULK > server.UPLOAD_DAY)

# ---------- عميل عادي: لازم يتوقف عند 30 ----------
call("POST", "/register", {"phone": "01070000031", "name": "عميل", "password": "password1"})
ctok = call("POST", "/login", {"phone": "01070000031", "password": "password1"})[1]["token"]
cid = call("GET", "/me", None, ctok)[1]["id"]
ok("العميل العادي مش bulk_uploader", server.bulk_uploader(sqlite3.connect(DB), cid) is False)
codes = upload(ctok, cid, server.UPLOAD_BURST + 1)
ok("العميل العادي: أول %d رفع مقبول" % server.UPLOAD_BURST, all(x == 201 for x in codes[:server.UPLOAD_BURST]), codes[-3:])
ok("العميل العادي: الرفع %d مرفوض 429 زي قبل التعديل" % (server.UPLOAD_BURST + 1), codes[-1] == 429, codes[-1])

# ---------- صاحب محل معتمد: لازم يعدّي 30 ----------
call("POST", "/register", {"phone": "01070000032", "name": "صاحب محل", "password": "password1"})
stok = call("POST", "/login", {"phone": "01070000032", "password": "password1"})[1]["token"]
sid = call("GET", "/me", None, stok)[1]["id"]
q("INSERT INTO shops(owner_id,name_ar,name_norm,address,phone,status,type_id,region_id,is_open,created_at,updated_at) "
  "VALUES(?,?,?,?,?,'approved',(SELECT id FROM shop_types LIMIT 1),(SELECT id FROM regions LIMIT 1),1,?,?)",
  sid, "محل تجربة", "محل تجربه", "شارع التجربة", "01070000032", int(time.time()), int(time.time()))
ok("صاحب محل معتمد = bulk_uploader", server.bulk_uploader(sqlite3.connect(DB), sid) is True)
codes2 = upload(stok, sid, server.UPLOAD_BURST + 5)
ok("صاحب المحل عدّى حد الـ30 (مفيش 429)", all(x == 201 for x in codes2), codes2[-5:])

# ---------- وصيدلية معتمدة كمان ----------
call("POST", "/register", {"phone": "01070000033", "name": "صيدلية", "password": "password1"})
ptok = call("POST", "/login", {"phone": "01070000033", "password": "password1"})[1]["token"]
pid = call("GET", "/me", None, ptok)[1]["id"]
q("INSERT INTO providers(user_id,name_ar,status,region_id,created_at) VALUES(?,?, 'approved',(SELECT id FROM regions LIMIT 1),?)",
  pid, "صيدلية تجربة", int(time.time()))
ok("صيدلية معتمدة = bulk_uploader", server.bulk_uploader(sqlite3.connect(DB), pid) is True)
print("كل اختبارات حد الرفع للصيدلية والمحل نجحت")
