import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك 8 ديسمبر 2026: طلب التوصيل ما يوصلش لمنطقة مش منطقة العميل.
منطقة الحساب هي الحاكمة: اختلاف region_id في الطلب = 400، منطقة مقفولة/مش موجودة = 400 (مفيش تحويل صامت لمركز الرياض)،
حساب بلا منطقة = 400 (مفيش افتراضي)، وGPS لو اتبعت لازم يكون جوه منطقة الطلب. الرسائل عربية ومترجمة بالإنجليزي."""
import os, sys, json, threading, time, tempfile, sqlite3, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
def call(m, p, d=None, t=None, lang=None):
    h = {"Content-Type": "application/json"}
    if t: h["Authorization"] = "Bearer " + t
    if lang: h["X-Lang"] = lang
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, lv, slug, nm, lat=None, lng=None):
    d = {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": True}
    if lat is not None: d.update(lat=lat, lng=lng)
    s, r = call("POST", "/admin/regions", d, at); assert s == 201, (s, r); return r["id"]
def customer(ph, rid=None):
    call("POST", "/register", {"phone": ph, "name": "عميل " + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    if rid is not None: assert call("POST", "/me/region", {"region_id": rid}, t)[0] == 200
    return t, call("GET", "/me", None, t)[1]["id"]
G = region(ROOT, "governorate", "dg-gov", "محافظة حرس الدليفري")
M1 = region(G, "markaz", "dg-m1", "مركز العميل", 30.0, 31.0)
M2 = region(G, "markaz", "dg-m2", "مركز تاني بعيد", 31.5, 32.5)
M3 = region(G, "markaz", "dg-m3", "مركز هيتقفل", 29.0, 30.0)
OTHER_G = region(ROOT, "governorate", "dg-gov2", "محافظة تانية")
M4 = region(OTHER_G, "markaz", "dg-m4", "مركز محافظة تانية", 33.0, 34.0)
c1, _u1 = customer("01198000101", M1)
c2, _u2 = customer("01198000102")          # حساب جديد بلا منطقة
c3, _u3 = customer("01198000103", M3)      # منطقته هتقفل بعد كده
c4, _u4 = customer("01198000104", M1)
BODY = {"vehicle_type": "motorcycle", "pickup_text": "شارع الاستلام", "dropoff_text": "عنوان التسليم"}
def order(tok, **kw):
    lang = kw.pop("lang", None); d = dict(BODY, **kw); return call("POST", "/delivery/orders", d, tok, lang)
n0 = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]

# 1) نفس منطقة الحساب: يعدي، والطلب يتسجل على منطقة الحساب
s, r = order(c1, region_id=M1, request_key="dg-1")
ok("نفس منطقة العميل: 201 والطلب على منطقة الحساب (%s)" % (s,), s == 201 and sql("SELECT region_id FROM delivery_orders WHERE id=?", r["id"])[0][0] == M1)
ok("رد النجاح مبقاش فيه تحذير region_mismatch القديم", "region_mismatch" not in r)

# 2) منطقة مختلفة عن منطقة الحساب: رفض 400 برسالة واضحة، ومفيش طلب
n1 = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
s, r = order(c1, region_id=M2, request_key="dg-2")
ok("منطقة تانية: 400 مش 201 (%s)" % (s,), s == 400)
ok("كود الرفض DELIVERY_REGION_NOT_YOURS", (r or {}).get("code") == "DELIVERY_REGION_NOT_YOURS")
ok("الرسالة بتقول إن الطلب لازم يكون في منطقتك", "منطقتك" in ((r or {}).get("error") or ""))
ok("مفيش طلب اتسجل بالمنطقة التانية", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == n1)
s, r = order(c1, region_id=M4, request_key="dg-2b")
ok("منطقة في محافظة تانية: مرفوضة كمان", s == 400 and (r or {}).get("code") == "DELIVERY_REGION_NOT_YOURS")
s, r = order(c1, region_id=M2, request_key="dg-2c", confirm_region_mismatch=True)
ok("تأكيد العميل (confirm_region_mismatch) مبقاش يعدّي الاختلاف", s == 400 and (r or {}).get("code") == "DELIVERY_REGION_NOT_YOURS")

# 3) مفيش region_id في الطلب: منطقة الحساب هي الحاكمة
s, r = order(c1, request_key="dg-3")
ok("بدون region_id: الطلب على منطقة الحساب (%s)" % (s,), s == 201 and sql("SELECT region_id FROM delivery_orders WHERE id=?", r["id"])[0][0] == M1)

# 4) حساب بلا منطقة: رفض يطلب اختيار المنطقة، ومفيش افتراضي (مركز الرياض)
n4 = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
s, r = order(c2, region_id=M1, request_key="dg-4")
ok("حساب بلا منطقة: 400 (%s)" % (s,), s == 400 and (r or {}).get("code") == "DELIVERY_NO_REGION")
ok("رسالة «اختار منطقتك الأول»", "اختار منطقتك" in ((r or {}).get("error") or ""))
ok("مفيش طلب اتحوّل صامت لمركز الرياض", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == n4)
s, r = order(c2, request_key="dg-4b")
ok("حساب بلا منطقة بدون region_id: مرفوض كمان", s == 400 and (r or {}).get("code") == "DELIVERY_NO_REGION")

# 5) منطقة الحساب مقفولة: رفض، مفيش تحويل صامت
ok("قفل منطقة العميل", call("POST", "/admin/regions/%d/active" % M3, {"is_active": 0}, at)[0] in (200, 201))
n5 = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
s, r = order(c3, region_id=M3, request_key="dg-5")
ok("منطقة مقفولة: 400 (%s)" % (s,), s == 400 and (r or {}).get("code") == "DELIVERY_REGION_CLOSED")
ok("مفيش تحويل صامت لمنطقة تانية", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == n5)
s, r = order(c3, request_key="dg-5b")
ok("منطقة مقفولة بدون region_id: مرفوضة كمان", s == 400 and (r or {}).get("code") == "DELIVERY_REGION_CLOSED")

# 6) GPS: جوه منطقة الطلب يعدي، في منطقة تانية يترفض
s, r = order(c1, region_id=M1, dropoff_lat=30.0, dropoff_lng=31.0, request_key="dg-6")
ok("GPS جوه منطقة الطلب: 201 (%s)" % (s,), s == 201)
n6 = sql("SELECT COUNT(*) FROM delivery_orders")[0][0]
s, r = order(c1, region_id=M1, dropoff_lat=31.5, dropoff_lng=32.5, request_key="dg-6b")
ok("GPS في منطقة تانية: 400 (%s)" % (s,), s == 400 and (r or {}).get("code") == "DELIVERY_GPS_OUT_OF_REGION")
ok("مفيش طلب اتسجل بـGPS في منطقة تانية", sql("SELECT COUNT(*) FROM delivery_orders")[0][0] == n6)
s, r = order(c1, region_id=M1, dropoff_lat=-80.0, dropoff_lng=-170.0, request_key="dg-6c")
ok("GPS في مكان مالوش منطقة (unspecified): مش دليل اختلاف، الطلب يعدي (%s)" % (s,), s == 201)

# 7) الرسالة إنجليزية لما التطبيق يطلب X-Lang: en
s, r = order(c1, region_id=M2, request_key="dg-7", lang="en")
ok("نسخة إنجليزية من رسالة الرفض (%r)" % ((r or {}).get("error"),), s == 400 and "region" in ((r or {}).get("error") or "").lower() and not any("\u0600" <= ch <= "\u06ff" for ch in ((r or {}).get("error") or "")))

# 8) أوامر مش بتتلمس: الأجرة/العمولة/الروشتات (وجود الوحدات زي ما هي)
import rx, provider_delivery, shop_delivery
ok("وحدات الروشتات وتوزيع الدليفري اتحمّلت زي ما هي", all(x for x in (rx, provider_delivery, shop_delivery)))
print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
