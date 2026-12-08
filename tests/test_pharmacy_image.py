import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# صورة الصيدلية (لوجو/غلاف): نفس عقد هوية المحل في shops.py — عمودان اختياريان على providers، حقول بنفس الاسم في API الصيدلية،
# رفع/تغيير/إزالة من لوحة الأدمن، مسار صورة عام مخزَّن في المتصفح، وبديل افتراضي لو مفيش صورة. اختبار خادم حقيقي بلا متصفح.
import struct, zlib, os, json, threading, urllib.request, urllib.error, tempfile, time, base64, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8991; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None, raw=False):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); b = x.read(); return x.status, (b if raw else json.loads(b))
    except urllib.error.HTTPError as e: b = e.read(); return e.code, (b if raw else json.loads(b))
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"}); return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
def png(seed=0):
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 4, 1, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"\x00" + bytes([seed % 256, 80, 160]) * 4)) + ch(b"IEND", b"")
SEED = [0]
def upload(t): SEED[0] += 1; return call("POST", "/files", {"data": base64.b64encode(png(SEED[0])).decode()}, t)[1]["id"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
RID = sql("SELECT id FROM regions WHERE slug='eg-kfs-riyad'")[0][0]  # المركز المطلوب في القوائم (region_id=3)؛ صف الدولة خارج نطاق العرض بقرار المالك
ph1, ph2, cust = user("01091000001"), user("01091000002"), user("01091000003")
P1 = sql("SELECT id FROM users WHERE phone='01091000001'")[0][0]
P2 = sql("SELECT id FROM users WHERE phone='01091000002'")[0][0]
IMG = lambda pid, fid: "/medical/pharmacies/%d/images/%d" % (pid, fid)
IDENT = lambda pid, b, t: call("POST", "/admin/providers/%d/identity" % pid, b, t)

# صيدليتان: الأولى تُعتمد، والتانية تفضل قيد المراجعة (لاختبار أن الصورة العامة للمعتمدة فقط)
for tok, nm in ((ph1, "صيدلية النور"), (ph2, "صيدلية الشفاء")):
    st, r = call("POST", "/providers/apply", {"name_ar": nm, "region_id": RID, "address": "شارع الجيش"}, tok)
    ok("apply pharmacy 201 (%s)" % nm, st == 201 and r["status"] == "pending")
ok("approve pharmacy 1", call("POST", "/admin/providers/%d/review" % P1, {"status": "approved"}, at)[0] == 200)

# 1) الأعمدة جديدة واختيارية: صيدلية موجودة بلا صورة تفضل شغالة زي ما هي (البديل الافتراضي)
cols = {r[1] for r in sql("PRAGMA table_info(providers)")}
ok("migration: logo_file_id/cover_file_id columns exist", {"logo_file_id", "cover_file_id"} <= cols)
lst = call("GET", "/medical/pharmacies?region_id=3")[1]
row = [x for x in lst if x["id"] == P1][0]
ok("pharmacy without image: fields are null (fallback)", row["logo_file_id"] is None and row["cover_file_id"] is None)
ok("pharmacy list keeps its old fields", all(k in row for k in ("name_ar", "address", "region_id", "region_name", "is_open", "distribution_enabled", "distance_km")))
page = call("GET", "/medical/pharmacies/%d?region_id=3" % P1)[1]
ok("pharmacy page without image: fields are null", page["logo_file_id"] is None and page["cover_file_id"] is None)
ok("pharmacy page keeps items/total", "items" in page and "total" in page)

# 2) الرفع من لوحة الأدمن: ملف عبر /api/files ثم ربط عبر /api/admin/providers/<id>/identity
lg, cv = upload(at), upload(at)
st, r = IDENT(P1, {"logo_file_id": lg, "cover_file_id": cv}, at)
ok("admin sets logo+cover", st == 200 and r["logo_file_id"] == lg and r["cover_file_id"] == cv)
row = [x for x in call("GET", "/medical/pharmacies?region_id=3")[1] if x["id"] == P1][0]
ok("list returns logo_file_id/cover_file_id", row["logo_file_id"] == lg and row["cover_file_id"] == cv)
page = call("GET", "/medical/pharmacies/%d?region_id=3" % P1)[1]
ok("pharmacy page returns logo_file_id/cover_file_id", page["logo_file_id"] == lg and page["cover_file_id"] == cv)

# 3) المسار العام للصورة: بلا تسجيل دخول، مخزَّن في المتصفح، وللصيدلية المعتمدة فقط
st, b = call("GET", IMG(P1, cv), raw=True)
ok("public image route serves the cover (no login)", st == 200 and b[:8] == b"\x89PNG\r\n\x1a\n")
st, _ = call("GET", IMG(P1, lg), raw=True)
ok("public image route serves the logo", st == 200)
ok("wrong pharmacy id -> 404", call("GET", IMG(P2, cv))[0] == 404)
ok("unknown file id -> 404", call("GET", IMG(P1, 999999))[0] == 404)
st, _ = call("GET", "/files/%d" % cv, t=cust, raw=True)
ok("/api/files/<id> serves approved pharmacy image publicly", st == 200)
IDENT(P2, {"logo_file_id": upload(at)}, at)
st, _ = call("GET", "/files/%d" % sql("SELECT logo_file_id FROM providers WHERE user_id=?", P2)[0][0], t=cust, raw=True)
ok("pending pharmacy image is not public", st in (403, 404))
st, _ = call("GET", IMG(P2, sql("SELECT logo_file_id FROM providers WHERE user_id=?", P2)[0][0]), raw=True)
ok("pending pharmacy image route -> 404", st == 404)

# 4) الصلاحيات والتحقق
ok("customer cannot set pharmacy image", IDENT(P1, {"logo_file_id": lg}, cust)[0] == 403)
ok("pharmacy owner cannot set it from the pharmacy side", IDENT(P1, {"logo_file_id": lg}, ph1)[0] == 403)
ok("no field in body -> 400", IDENT(P1, {}, at)[0] == 400)
ok("unknown pharmacy -> 404", IDENT(999999, {"logo_file_id": lg}, at)[0] == 404)
ok("unknown file -> 400", IDENT(P1, {"logo_file_id": 999999}, at)[0] == 400)
ok("logo and cover must differ", IDENT(P1, {"logo_file_id": lg, "cover_file_id": lg}, at)[0] == 400)
other = upload(at)
ok("a plain image can be set", IDENT(P1, {"logo_file_id": other}, at)[0] == 200)
ok("same image reused for the other slot -> 400", IDENT(P1, {"cover_file_id": other}, at)[0] == 400)

# 5) تغيير وإزالة: المفتاح الغائب لا يتغير، وnull يمسح (نفس عقد هوية المحل)
newlg = upload(at)
st, r = IDENT(P1, {"logo_file_id": newlg}, at)
ok("changing the logo keeps the cover", st == 200 and r["logo_file_id"] == newlg and r["cover_file_id"] == cv)
st, r = IDENT(P1, {"cover_file_id": None}, at)
ok("null clears the cover", st == 200 and r["cover_file_id"] is None and r["logo_file_id"] == newlg)
ok("cleared cover -> 404", call("GET", IMG(P1, cv))[0] == 404)

# 6) الملف المرتبط بصورة صيدلية لا يُحذف من /api/files (زي لوجو/غلاف المحل)
ok("pharmacy image cannot be deleted from /api/files", call("POST", "/files/%d/delete" % newlg, {}, at)[0] == 409)
ok("and it still serves after the blocked delete", call("GET", IMG(P1, newlg), raw=True)[0] == 200)

# 7) ما اتكسرش: صيدلية بلا صورة لسه بتشتغل، وقائمة الصيدليات بترجع نفس عدد الأعمدة المعروفة
ok("pending pharmacy stays unlisted", P2 not in [x["id"] for x in call("GET", "/medical/pharmacies?region_id=3")[1]])
print("ALL PHARMACY IMAGE TESTS PASSED")
