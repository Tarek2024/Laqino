import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك 8 ديسمبر 2026 (نفس منطق الدليفري): إضافة صنف للسلة من محل برّه نطاق منطقة العميل تترفض،
والحساب بلا منطقة يترفض برسالة تطلب اختيار المنطقة، والسلة القديمة من منطقة تانية مبتتفضّاش — بنرفض الإضافة بس.
مسار الروشتات (cart_rx) متلمسش."""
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
    return t
G = region(ROOT, "governorate", "cg-gov", "محافظة حرس السلة")
M1 = region(G, "markaz", "cg-m1", "مركز العميل", 30.0, 31.0)
M2 = region(G, "markaz", "cg-m2", "مركز تاني", 31.5, 32.5)
M3 = region(G, "markaz", "cg-m3", "مركز هيتقفل", 29.0, 30.0)
ok("تشغيل المحلات", call("POST", "/admin/shops-settings", {"enabled": True}, at)[0] in (200, 201))
def shop(ph, nm, rid):
    call("POST", "/register", {"phone": ph, "name": "صاحب " + nm, "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    s, r = call("POST", "/shops/apply", {"type_id": 1, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": rid}, t)
    assert s in (200, 201), (s, r)
    sid = r["id"]
    assert call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)[0] in (200, 201)
    assert call("POST", "/owner/shops/%d/open" % sid, {}, t)[0] in (200, 201)
    item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]
    return {"sid": sid, "item": item}
S1 = shop("01198000201", "محل منطقتي", M1)
S2 = shop("01198000202", "محل برّه منطقتي", M2)
c1 = customer("01198000211", M1)   # عميل في M1
c2 = customer("01198000212")       # حساب جديد بلا منطقة
c3 = customer("01198000213", M3)   # منطقته هتقفل
c4 = customer("01198000214", M1)   # هيغيّر منطقته والسلة فيها صنف
def add(tok, s, qty=1, lang=None): return call("POST", "/cart/items", {"shop_id": s["sid"], "item_id": s["item"], "qty": qty}, tok, lang)

# 1) نفس المنطقة: تعدي
s, r = add(c1, S1)
ok("نفس منطقة المحل: الإضافة تعدي (%s)" % (s,), s == 200 and call("GET", "/cart", None, c1)[1]["items_total"] == 20)

# 2) محل في منطقة تانية: ترفض
s, r = add(c1, S2)
ok("محل في منطقة تانية: 403 (%s)" % (s,), s == 403 and (r or {}).get("code") == "CART_SHOP_OUT_OF_REGION")
ok("الرسالة بتقول إن المحل في منطقة تانية", "منطقة" in ((r or {}).get("error") or ""))
ok("مفيش صنف من المحل التاني دخل السلة", all(g["shop_id"] != S2["sid"] for g in call("GET", "/cart", None, c1)[1]["shops"]))

# 3) حساب بلا منطقة: ترفض برسالة اختيار المنطقة
s, r = add(c2, S1)
ok("حساب بلا منطقة: 400 (%s)" % (s,), s == 400 and (r or {}).get("code") == "CART_NO_REGION")
ok("رسالة «اختار منطقتك الأول»", "اختار منطقتك" in ((r or {}).get("error") or ""))
ok("السلة فضلت فاضية", call("GET", "/cart", None, c2)[1]["shops"] == [])

# 4) سلة قديمة بعد تغيير المنطقة: مبنفضّيهاش، بنرفض الإضافة الجديدة ونقول السبب
s, r = add(c4, S1)
ok("عميل M1 ضاف من محل M1", s == 200)
ok("العميل غيّر منطقته لـM2", call("POST", "/me/region", {"region_id": M2}, c4)[0] == 200)
s, r = add(c4, S2)
ok("إضافة جديدة من منطقة العميل الجديدة: 409 CART_OLD_REGION (%s)" % (s,), s == 409 and (r or {}).get("code") == "CART_OLD_REGION")
ok("رسالة إن السلة من منطقة تانية", "منطقة" in ((r or {}).get("error") or ""))
cart = call("GET", "/cart", None, c4)[1]
ok("السلة القديمة متفضّتش (الصنف لسه فيها)", cart["items_total"] == 20 and [g["shop_id"] for g in cart["shops"]] == [S1["sid"]])
ok("ومفيش صنف جديد اتضاف", all(len(g["lines"]) == 1 for g in cart["shops"]))
s, r = add(c4, S1)
ok("ولو رجع يضيف من المحل القديم (برّه منطقته الحالية): مرفوض برضه", s == 403 and (r or {}).get("code") == "CART_SHOP_OUT_OF_REGION")

# 5) منطقة العميل مقفولة: ترفض
ok("قفل منطقة العميل", call("POST", "/admin/regions/%d/active" % M3, {"is_active": 0}, at)[0] in (200, 201))
s, r = add(c3, S1)
ok("منطقة مقفولة: 400 CART_REGION_CLOSED (%s)" % (s,), s == 400 and (r or {}).get("code") == "CART_REGION_CLOSED")

# 6) النسخة الإنجليزية للرسالة
s, r = add(c1, S2, lang="en")
ok("رسالة إنجليزية للمحل برّه المنطقة (%r)" % ((r or {}).get("error"),), s == 403 and not any("\u0600" <= ch <= "\u06ff" for ch in ((r or {}).get("error") or "")))

# 8) محل ابن لمنطقة العميل بس منطقته اتقفلت: الرسالة لازم تقول «منطقة المحل مقفولة» مش «برّه نطاقك»
#    (عيب 8 ديسمبر: scope() بيستثني الفروع المقفولة، فكان بيطلع CART_SHOP_OUT_OF_REGION ورسالة كاذبة)
M4 = region(G, "markaz", "cg-m4", "مركز هيتقفل والمحل جواه", 30.5, 31.5)
S4 = shop("01198000204", "محل في مركز هيتقفل", M4)
cG = customer("01198000215", G)
ok("قفل منطقة المحل (M4)", call("POST", "/admin/regions/%d/active" % M4, {"is_active": 0}, at)[0] in (200, 201))
s, r = add(cG, S4)
ok("محل في فرع مقفول جوه منطقة العميل: 403 CART_SHOP_REGION_CLOSED (%s %s)" % (s, (r or {}).get("code")),
   s == 403 and (r or {}).get("code") == "CART_SHOP_REGION_CLOSED")
ok("رسالة «منطقة المحل مقفولة» مش «برّه نطاقك»", "مقفولة" in ((r or {}).get("error") or ""))
G2 = region(ROOT, "governorate", "cg-gov2", "محافظة تانية للسلة")
S5 = shop("01198000205", "محل في محافظة تانية", G2)
s, r2 = add(cG, S5)
ok("محل في محافظة تانية: لسه CART_SHOP_OUT_OF_REGION (الرسالة الصح ما اتلغتش)", s == 403 and (r2 or {}).get("code") == "CART_SHOP_OUT_OF_REGION")

# 7) مسار الروشتات متلمسش: الوحدة موجودة وبتتحمّل زي ما هي
import cart_rx
ok("وحدة سلة الروشتات cart_rx موجودة", bool(cart_rx))
print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
