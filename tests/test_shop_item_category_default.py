import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# صنف من غير قسم في محل عنده قسم واحد: بيتسجل على القسم تلقائيًا.
# السبب: عيب إنتاج 8 ديسمبر — محل «الإيمان للمخبوزات» عنده قسم «قسم الفطير»
# وخمسة أصناف كلهم category_id = NULL، فتاب القسم كان بيرجع «مفيش أصناف».
import struct, zlib, os, json, threading, urllib.request, urllib.error, tempfile, time, base64
os.environ["LAQINO_WA_VERIFY"] = "0"  # اختبار: من غير تحقق واتساب
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8981; BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", "X-Region-Id": "3", **({"Authorization": "Bearer " + t} if t else {})}, method=m)  # زي الكلاينت: منطقة الطلب في الهيدر (بوابة الزائر بقت تشترط منطقة)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n)
    if not c: raise SystemExit(1)
def user(ph):
    a = call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    b = call("POST", "/login", {"phone": ph, "password": "password1"})
    if "token" not in b[1]: print("REG", a, "LOGIN", b)
    return b[1]["token"]
seed_zones()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def png(seed=0):
    def ch(t, b): return struct.pack(">I", len(b)) + t + b + struct.pack(">I", zlib.crc32(t + b) & 0xffffffff)
    return b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", 4, 1, 8, 2, 0, 0, 0)) + ch(b"IDAT", zlib.compress(b"\x00" + bytes([seed % 256, 80, 160]) * 4)) + ch(b"IEND", b"")
def shop(ph, name, cats):
    t = user(ph)
    sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": name, "address": "شارع", "phone": ph, "region_id": 3}, t)[1]["id"]
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
    call("POST", "/owner/shops/%d/open" % sid, {}, t)
    ids = [call("POST", "/owner/shops/%d/categories" % sid, {"name_ar": c}, t)[1]["id"] for c in cats]
    return t, sid, ids
def add_item(t, sid, name, **extra):
    s, r = call("POST", "/files", {"data": base64.b64encode(png(len(name))).decode()}, t)
    body = {"name_ar": name, "price": 12.5, "image_ids": [r["id"]] if s == 200 else [], **extra}
    return call("POST", "/owner/shops/%d/items" % sid, body, t)

t1, s1, c1 = shop("01080000101", "مخبوزات الفطير", ["قسم الفطير"])
st, r = add_item(t1, s1, "فطيرة صغيرة")
ok("صنف من غير قسم: اتعمل 201", st == 201)
st, m = call("GET", "/shops/%d/menu" % s1)
ok("المنيو من غير فلتر بيرجّع الصنف", st == 200 and m["total_items"] == 1)
ok("الصنف اتسجل على القسم الوحيد", m["items"][0]["category_id"] == c1[0])
st, f = call("GET", "/shops/%d/menu?category_id=%d" % (s1, c1[0]))
ok("فلترة القسم بترجّع الصنف (كان بيرجع صفر)", st == 200 and f["total_items"] == 1 and len(f["items"]) == 1)

t2, s2, c2 = shop("01080000102", "محل بقسمين", ["فطير", "مشروبات"])
st, _ = add_item(t2, s2, "صنف حر")
ok("محل بقسمين: الصنف اتعمل 201", st == 201)
st, m2 = call("GET", "/shops/%d/menu" % s2)
ok("محل بقسمين: الصنف ظاهر في «الكل»", m2["total_items"] == 1 and m2["items"][0]["category_id"] is None)
st, f2 = call("GET", "/shops/%d/menu?category_id=%d" % (s2, c2[0]))
ok("محل بقسمين: مفيش افتراضي (الفلتر صفر)", f2["total_items"] == 0)

st, r = add_item(t2, s2, "صنف قسم غلط", category_id=c1[0])
ok("قسم مش بتاع المحل: 400", st == 400)
print("ALL PASS")
