import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""فجوات فلترة المنطقة: (1) إعلانات الرئيسية بقى ليها منطقة اختيارية وبتتفلتر بالشجرة،
(2) الحساب اللي لسه ملهوش منطقة ما بيرجعش كل الدولة في الصيدليات/المنتجات/التصنيفات/السوق/البحث — بيرجع فاضي + needs_region.
قاعدة مؤقتة بالكامل، بلا أي اتصال خارجي."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8994; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); b = x.read(); h = dict(x.headers)
        try: return x.status, json.loads(b), h
        except Exception: return x.status, b, h
    except urllib.error.HTTPError as e:
        b = e.read(); h = dict(e.headers)
        try: return e.code, json.loads(b), h
        except Exception: return e.code, b, h

def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)

def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, lv, slug, nm):
    if lv == "zone": return legacy_zone(pid, slug, nm)
    s, r, _ = call("POST", "/admin/regions", {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": True}, at)
    assert s == 201, (s, r)
    return r["id"]
G = region(ROOT, "governorate", "gap-gov", "محافظة الفجوات")
M = region(G, "markaz", "gap-markaz", "مركز الفجوات")
V1 = region(M, "zone", "gap-v1", "قرية أولى")
V2 = region(M, "zone", "gap-v2", "قرية تانية")

cn, CN = user("01198000001")          # حساب بلا منطقة
c1, C1 = user("01198000002")          # عميل في القرية 1
sql("UPDATE users SET region_id=? WHERE id=?", V1, C1)

def pharmacy(nm, rid, ph):
    t, uid = user(ph)
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": rid, "address": "شارع الاختبار"}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return t, uid
pa, PA = pharmacy("صيدلية القرية 1", V1, "01197000001")
pb, PB = pharmacy("صيدلية القرية 2", V2, "01197000002")

# ===== 1) إعلانات الرئيسية: عمود منطقة + فلترة بالشجرة
def banner(title, rid=None, active=True, dval="", dtype="market"):
    d = {"title": title, "description": "", "destination_type": dtype, "destination_value": dval,
         "start_date": "", "end_date": "", "sort_order": 1, "is_active": active}
    if rid is not None: d["region_id"] = rid
    return call("POST", "/admin/home-campaigns", d, at)
def titles(q=""):
    s, r, _ = call("GET", "/home-campaigns" + q)
    return [x["title"] for x in r] if isinstance(r, list) else r
s, r, _ = banner("بانر عام")
ok("إدارة: إنشاء إعلان بلا منطقة (كل المناطق) زي الأول (%s)" % (s,), s == 201)
s2, r2, _ = banner("بانر القرية 2", V2)
ok("إدارة: إنشاء إعلان لمنطقة محددة (%s)" % (s2,), s2 == 201)
ok("زائر بلا منطقة: الإعلان العام بس (%s)" % titles(), titles() == ["بانر عام"])
ok("عميل في القرية 1: الإعلان العام بس (%s)" % titles("?region_id=%d" % V1), titles("?region_id=%d" % V1) == ["بانر عام"])
ok("القرية 2: العام + إعلان القرية 2 (%s)" % titles("?region_id=%d" % V2), set(titles("?region_id=%d" % V2)) == {"بانر عام", "بانر القرية 2"})
ok("المركز (سلف): إعلان القرية 2 بيظهر فيه — فلترة بالشجرة (%s)" % titles("?region_id=%d" % M), set(titles("?region_id=%d" % M)) == {"بانر عام", "بانر القرية 2"})
G2 = region(ROOT, "governorate", "gap-gov2", "محافظة تانية للفجوات")
ok("محافظة تانية (فرع مختلف من الشجرة): العام بس (%s)" % titles("?region_id=%d" % G2), titles("?region_id=%d" % G2) == ["بانر عام"])
# نفس منطق «العلاقة» المستخدم في المحلات والسوق: المنطقة + أسلافها + فروعها. فمحافظة القرية 2 بتشوف إعلان القرية 2 كمان
ok("محافظة القرية 2 (سلف): بتشوف إعلان القرية 2 — نفس منطق الشجرة (%s)" % titles("?region_id=%d" % G), set(titles("?region_id=%d" % G)) == {"بانر عام", "بانر القرية 2"})
s, r, _ = call("GET", "/home-campaigns", None, c1)
ok("حساب مسجّل في القرية 1 بلا باراميتر: العام بس (%s)" % [x["title"] for x in r], [x["title"] for x in r] == ["بانر عام"])
s, r, _ = call("GET", "/home-campaigns", None, None)
ok("باراميتر غير صالح للمنطقة -> 400", call("GET", "/home-campaigns?region_id=abc")[0] == 400)
ok("منطقة غير موجودة -> 400", banner("بانر غلط", 999999)[0] == 400)
s, adm, _ = call("GET", "/admin/home-campaigns", None, at)
gl = next(x for x in adm if x["title"] == "بانر عام"); v2b = next(x for x in adm if x["title"] == "بانر القرية 2")
ok("الإدارة: كل إعلان بيرجع region_id (عام=None، القرية 2=%d) (%s / %s)" % (V2, gl.get("region_id"), v2b.get("region_id")),
   gl.get("region_id") is None and int(v2b.get("region_id") or 0) == V2)
call("POST", "/admin/home-campaigns/%d" % v2b["id"], {"title": "بانر القرية 2", "description": "", "destination_type": "market",
     "destination_value": "", "start_date": "", "end_date": "", "sort_order": 1, "is_active": True, "region_id": None}, at)
ok("تعديل لمنطقة فاضية = يظهر في كل المناطق (%s)" % titles("?region_id=%d" % V1), set(titles("?region_id=%d" % V1)) == {"بانر عام", "بانر القرية 2"})
s, r, _ = banner("بانر متوقف", V2, active=False)
ok("إعلان متوقف ما بيظهرش (%s)" % titles("?region_id=%d" % V2), "بانر متوقف" not in titles("?region_id=%d" % V2))
_ij = open("static/js/index.js", encoding="utf-8").read()
ok("الرئيسية بتبعت منطقة الزائر للإعلانات", "api('/home-campaigns'+(R?'?region_id='+R:'')" in _ij)
_aj = open("static/js/admin.js", encoding="utf-8").read()
ok("لوحة الإدارة: حقل منطقة اختياري في نموذج الإعلان", 'id="hc-region"' in _aj and 'region_id:document.getElementById(\'hc-region\')' in _aj)

# ===== 2) الحساب بلا منطقة: فاضي + needs_region بدل كل الدولة
s, r, h = call("GET", "/medical/pharmacies?with_meta=1", None, cn)
ok("صيدليات قريبة منك — حساب بلا منطقة: فاضي + needs_region (%s)" % (r,), s == 200 and r.get("items") == [] and r.get("needs_region") is True and r.get("scope") == "none")
s, r, h = call("GET", "/medical/pharmacies", None, cn)
ok("صيدليات (الشكل القديم): [] + هيدر النطاق none (%s / %s)" % (r, h.get("X-Laqino-Scope")), r == [] and h.get("X-Laqino-Scope") == "none")
s, r, h = call("GET", "/medical/pharmacies", None, None)
ok("زائر بلا منطقة: [] (مش كل الدولة)", r == [])

call("POST", "/admin/features", {"products": True}, at)
call("POST", "/admin/features", {"products_global_list": True}, at)
call("POST", "/admin/products/seed-categories", {}, at)
cats = call("GET", "/medical/product-categories?region_id=%d" % V1)[1]
cos = next(x["id"] for x in cats if x["name"] == "مستحضرات تجميل")
s, r, _ = call("POST", "/provider/products", {"title": "كريم مرطب للوجه", "brand": "نيفيا", "description": "مرطب يومي", "category_id": cos, "price": 85}, pa)
pid = r["id"]; call("POST", "/admin/products/%d/review" % pid, {"status": "approved"}, at)
s, r, h = call("GET", "/medical/products", None, cn)
ok("منتجات الصيدليات — حساب بلا منطقة: فاضي + needs_region (%s)" % (r,), s == 200 and r.get("items") == [] and r.get("total") == 0 and r.get("needs_region") is True)
s, cn_cats, h = call("GET", "/medical/product-categories", None, cn)
ok("تصنيفات المنتجات بلا منطقة: بتظهر بعدد صفر بلا أعداد من كل الدولة (%s)" % [(x["name"], x["count"]) for x in cn_cats],
   s == 200 and len(cn_cats) == 4 and all(x["count"] == 0 for x in cn_cats) and h.get("X-Laqino-Scope") == "none")
s, r, h = call("GET", "/listings?with_meta=1", None, cn)
ok("السوق — حساب بلا منطقة: فاضي + needs_region (%s)" % (r,), s == 200 and r.get("items") == [] and r.get("total") == 0 and r.get("needs_region") is True)
s, r, h = call("GET", "/listings", None, cn)
ok("السوق (الشكل القديم): [] + هيدر النطاق none (%s / %s)" % (r, h.get("X-Laqino-Scope")), r == [] and h.get("X-Laqino-Scope") == "none")
s, r, h = call("GET", "/search?q=" + urllib.request.quote("كريم"), None, cn)
ok("البحث العام بلا منطقة: كل القوايم فاضية + needs_region (%s)" % (r,),
   s == 200 and r.get("needs_region") is True and all(r.get(k) == [] for k in ("medicines", "pharmacies", "listings", "products", "specialties")))
s, r, h = call("GET", "/search?q=" + urllib.request.quote("كريم"))
ok("البحث العام لزائر بلا منطقة: فاضي", r.get("needs_region") is True and r.get("products") == [])

# ===== 3) نفس الحساب بمنطقة: كل حاجة بترجع زي الأول
s, r, h = call("GET", "/medical/pharmacies?with_meta=1", None, c1)
ok("عميل القرية 1: صيدلية قريته بس (%s)" % [x["id"] for x in r.get("items", [])], s == 200 and r.get("needs_region") is False and [x["id"] for x in r["items"]] == [PA])
s, r, h = call("GET", "/medical/products", None, c1)
ok("عميل القرية 1: منتجات منطقته (%d)" % r.get("total", -1), r.get("total") == 1 and r.get("items")[0]["id"] == pid)
s, c1_cats, h = call("GET", "/medical/product-categories", None, c1)
ok("عميل القرية 1: عدد منتجات التصنيف (%s)" % next(x["count"] for x in c1_cats if x["id"] == cos), next(x["count"] for x in c1_cats if x["id"] == cos) == 1)
s, r, h = call("GET", "/search?q=" + urllib.request.quote("كريم"), None, c1)
ok("عميل القرية 1: البحث بيرجّع منتج منطقته (%s)" % [x["id"] for x in r.get("products", [])], r.get("needs_region") is False and [x["id"] for x in r["products"]] == [pid])

s, r, _ = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "gap-cat", "name_ar": "تصنيف فجوات", "is_active": True}, at)
CATL = r["id"]
call("POST", "/admin/categories/%d/fields" % CATL, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
s, r, _ = call("POST", "/listings", {"category_id": CATL, "region_id": V1, "title": "إعلان القرية 1", "description": "وصف", "fields": {"price": 100}, "request_key": "gap1"}, c1)
L1 = r["id"]; call("POST", "/admin/listings/%d/review" % L1, {"status": "approved"}, at)
s, r, h = call("GET", "/listings?with_meta=1", None, c1)
ok("عميل القرية 1: إعلان منطقته (%s)" % [x["id"] for x in r.get("items", [])], s == 200 and r.get("needs_region") is False and [x["id"] for x in r["items"]] == [L1])
s, r, h = call("GET", "/listings?region_id=%d" % V2)
ok("فلتر منطقة صريح بيغلب (القرية 2: مفيش إعلانات) (%s)" % r, r == [])
s, r, h = call("GET", "/listings?region_id=%d" % V1)
ok("فلتر منطقة صريح (القرية 1: إعلانها) (%s)" % [x["id"] for x in r], [x["id"] for x in r] == [L1])
s, r, h = call("GET", "/medical/pharmacies?region_id=%d&with_meta=1" % V2, None, cn)
ok("حساب بلا منطقة + فلتر صريح: البارام الحر مش نطاق — فاضي + needs_region (%s)" % {k: r.get(k) for k in ("scope", "needs_region", "items")}, r.get("items") == [] and r.get("needs_region") is True)

print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
