import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""هوية الصيدلية من الصيدلية نفسها: POST/GET /api/provider/identity (لوجو/غلاف) — نفس عقد هوية المحل."""
import os, sys, json, base64, zlib, struct, tempfile, threading, time, sqlite3, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8991; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def png(w=2, h=2, rgb=(255, 0, 0)):
    raw = b"".join(b"\x00" + bytes(rgb) * w for _ in range(h))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); body = x.read()
        try: return x.status, json.loads(body)
        except Exception: return x.status, body
    except urllib.error.HTTPError as e:
        b = e.read()
        try: return e.code, json.loads(b)
        except Exception: return e.code, b

def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)

def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    tok = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return tok, call("GET", "/me", None, tok)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
_rs = call("GET", "/regions")[1]
REG = next((r["id"] for r in _rs if r["id"] != 1), None)  # صف الدولة «مصر» مش نطاق
if REG is None:  # قاعدة جديدة فيها صف الدولة بس: نعمل محافظة اختبار
    _st, _rg = call("POST", "/admin/regions", {"parent_id": 1, "level": "governorate", "slug": "idn-gov", "name_ar": "محافظة الهوية", "is_active": True}, at)
    assert _st in (200, 201), (_st, _rg)
    REG = _rg["id"]
pt, pid = user("01195000001")
call("POST", "/providers/apply", {"name_ar": "صيدلية الهوية", "region_id": REG, "address": "شارع الاختبار"}, pt)
call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)
qt, qid = user("01195000002")
call("POST", "/providers/apply", {"name_ar": "صيدلية معلقة", "region_id": REG, "address": "شارع الاختبار"}, qt)

def upload(tok, data):  # نفس مسار اللوحة: POST /api/files (بدون سجل market_files)
    return call("POST", "/files", {"data": base64.b64encode(data).decode()}, tok)

s, r = upload(pt, png()); logo = r.get("id"); ok("الصيدلية ترفع صورة (201) id=%s" % logo, s == 201 and isinstance(logo, int))
s, r = upload(pt, png(rgb=(0, 0, 255))); cover = r.get("id"); ok("صورة تانية للغلاف (201) id=%s" % cover, s == 201)

s, r = call("GET", "/provider/identity", None, pt)
ok("GET قبل أي تعيين: الاتنين null (%s)" % r, s == 200 and r.get("logo_file_id") is None and r.get("cover_file_id") is None)

s, r = call("POST", "/provider/identity", {"logo_file_id": logo}, pt)
ok("تعيين اللوجو (200) (%s)" % r, s == 200 and r.get("logo_file_id") == logo and r.get("cover_file_id") is None)

s, r = call("GET", "/medical/pharmacies/%d?region_id=%d" % (pid, REG))  # الزائر بيبعت منطقته مع الطلب
ok("الصفحة العامة بترجع logo_file_id=%s" % logo, s == 200 and r.get("logo_file_id") == logo)
s, body = call("GET", "/medical/pharmacies/%d/images/%s" % (pid, logo))
ok("الصورة بتتخدم من /images/<fid> (200 PNG)", s == 200 and isinstance(body, bytes) and body[:4] == b"\x89PNG")

s, r = call("POST", "/provider/identity", {"cover_file_id": cover}, pt)
ok("إضافة الغلاف من غير ما اللوجو يتغير (%s)" % r, s == 200 and r.get("logo_file_id") == logo and r.get("cover_file_id") == cover)
s, r = call("POST", "/provider/identity", {"logo_file_id": cover}, pt)
ok("نفس الصورة لوجو وغلاف تترفض (400)", s == 400)

s, r = call("POST", "/provider/identity", {"logo_file_id": None}, pt)
ok("الإزالة بـnull شغالة (%s)" % r, s == 200 and r.get("logo_file_id") is None and r.get("cover_file_id") == cover)

# الصيدلية بانتظار الاعتماد: ترفع هويتها وتعاينها، لكن الظهور العام يظل للمعتمدة فقط
s, qf = upload(qt, png(rgb=(1, 2, 3))); qlogo = qf.get("id")
s, r = call("POST", "/provider/identity", {"logo_file_id": qlogo}, qt)
ok("صيدلية بانتظار الاعتماد تعيّن لوجوها (200) (%s)" % (s,), s == 200 and r.get("logo_file_id") == qlogo)
s, body = call("GET", "/provider/identity/images/%s" % qlogo, None, qt)
ok("معاينتها لصورتها من مسار المزود (200 PNG)", s == 200 and isinstance(body, bytes) and body[:4] == b"\x89PNG")
s, body = call("GET", "/medical/pharmacies/%d/images/%s" % (qid, qlogo), None, qt)
ok("معاينتها لنفس الصورة من المسار العام كمالكة (200 PNG)", s == 200 and isinstance(body, bytes) and body[:4] == b"\x89PNG")
s, r = call("GET", "/medical/pharmacies/%d/images/%s" % (qid, qlogo))
ok("زائر مجهول على صورة صيدلية غير معتمدة (404)", s == 404)
s, r = call("GET", "/medical/pharmacies/%d/images/%s" % (qid, qlogo), None, pt)
ok("صيدلية تانية على صورة غير معتمدة (404)", s == 404)
s, r = call("GET", "/medical/pharmacies/%d/images/%s" % (qid, qlogo), None, at)
ok("الأدمن يعاين صورة غير معتمدة (200)", s == 200)
s, r = call("GET", "/provider/identity/images/%s" % logo, None, qt)
ok("مسار معاينة المزود لا يخدم صورة صيدلية تانية (404)", s == 404)
s, r = call("POST", "/provider/identity", {"logo_file_id": logo})
ok("من غير تسجيل دخول (401)", s == 401)

c = sqlite3.connect(DB); c.execute("INSERT INTO files(owner_id,path,mime,size,created_at) VALUES(?,?,?,?,?)", (pid, "notanimage", "text/plain", 10, int(time.time()))); c.commit()
bad = c.execute("SELECT last_insert_rowid()").fetchone()[0]; c.close()
s, r = call("POST", "/provider/identity", {"logo_file_id": bad}, pt)
ok("ملف مش صورة يترفض (400) (%s) %s" % (s, str(r)), s == 400)

s, ar = upload(at, png(rgb=(0, 255, 0))); adminimg = ar.get("id")
s, r = call("POST", "/provider/identity", {"logo_file_id": adminimg}, pt)
ok("صورة مستخدم تاني تترفض (400) (%s) %s" % (s, str(r)), s == 400)
s, mk = call("POST", "/listings/images", {"data": base64.b64encode(png(rgb=(9, 9, 9))).decode()}, pt)
s, r = call("POST", "/provider/identity", {"cover_file_id": mk.get("id")}, pt)
ok("صورة مرفوعة من مسار صور الإعلانات تترفض (400) — نفس قاعدة الأدمن (%s) %s" % (s, str(r)), s == 400)

s, r = call("POST", "/admin/providers/%d/identity" % pid, {"logo_file_id": logo}, at)
ok("مسار الأدمن لسه شغال (200)", s == 200 and r.get("logo_file_id") == logo)
rows = sql("SELECT action,target FROM audit_log WHERE action='provider.identity'")
ok("audit_log فيه provider.identity بـtarget=رقم الصيدلية (%s)" % (rows[:3],), any(a == "provider.identity" and t == str(pid) for a, t in rows))

print("كل اختبارات هوية الصيدلية نجحت", flush=True)
