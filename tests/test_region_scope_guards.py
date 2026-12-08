import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""سد أربع أبواب في نطاق المنطقة (8 ديسمبر 2026):

1) all_regions=1 في GET /api/shops للأدمن/الموظفين بس — أي حد تاني يتجاهله ويرجع نطاقه العادي.
2) region_scope.scope: الفروع غير المفعّلة تخرج من النطاق (منطقة مقفولة محتواها ما يظهرش لسلفها)،
   والأسلاف المفعّلة تفضل زي ما هي.
3) صف الدولة «مصر» (region_id=1) مرفوض كنطاق في المسارات العامة — بيرجع سلوك «مفيش منطقة» مش كل مصر.
4) بوابة المنطقة بتاعت المسجّل (_region_gate) بقت على الزائر كمان في صفحات التفاصيل:
   /api/shops/<id>/profile، /api/doctors/<id>، /api/labs/<id>، /api/listings/<id>، /api/medical/pharmacies/<id>
   بالمنطقة اللي بيبعتها (region_id أو هيدر X-Region-Id)، ولو مفيش = 403 REGION_REQUIRED.

كل الاختبار على قاعدة مؤقتة — مفيش أي اتصال خارجي ومفيش أي كتابة على البرودكشن.
"""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, region_scope
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

F = []
def call(m, p, d=None, t=None, hd=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **(hd or {}), **({"Authorization": "Bearer " + t} if t else {})}, method=m)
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
ROOT = call("GET", "/regions")[1][0]["id"]  # صف الدولة «مصر»
assert ROOT == 1, ROOT

def region(pid, lv, slug, nm, active=True):
    if lv == "zone": return legacy_zone(pid, slug, nm, 1 if active else 0)
    s, r, _ = call("POST", "/admin/regions", {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": active}, at)
    assert s == 201, (s, r)
    return r["id"]
G = region(ROOT, "governorate", "gd-gov", "محافظة الحراسة")
M = region(G, "markaz", "gd-markaz", "مركز الحراسة")
V1 = region(M, "zone", "gd-v1", "قرية الحراسة 1")
V2 = region(M, "zone", "gd-v2", "قرية الحراسة 2")
CLOSED = region(M, "zone", "gd-closed", "منطقة مقفولة")   # هتتقفل بعد ما نحط فيها محتوى
G2 = region(ROOT, "governorate", "gd-gov2", "محافظة تانية للحراسة")
V3 = region(G2, "zone", "gd-v3", "قرية المحافظة التانية")

# ===== محتوى في كل منطقة (المقفولة لسه مفعّلة وقت الإنشاء) =====
call("POST", "/admin/shops-settings", {"enabled": True}, at)
call("POST", "/admin/features", {"products": True}, at)
_PH = [0]
def newuser():
    _PH[0] += 1; return user("011981%05d" % _PH[0])
def shop(nm, rid):
    t, uid = newuser()
    s, r, _ = call("POST", "/shops/apply", {"type_id": 1, "name_ar": nm, "address": "شارع الاختبار", "phone": "01012345678", "region_id": rid}, t)
    assert s in (200, 201), (s, r)
    call("POST", "/admin/shops/%d/review" % r["id"], {"status": "approved"}, at)
    return r["id"]
S_V1 = shop("محل قرية الحراسة 1", V1)
S_V2 = shop("محل قرية الحراسة 2", V2)
S_CLOSED = shop("محل المنطقة المقفولة", CLOSED)
S_V3 = shop("محل المحافظة التانية", V3)
def pharmacy(nm, rid):
    t, uid = newuser()
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": rid, "address": "شارع الاختبار"}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return uid
P_V1 = pharmacy("صيدلية قرية الحراسة 1", V1)
P_CLOSED = pharmacy("صيدلية المنطقة المقفولة", CLOSED)
s, r, _ = call("POST", "/admin/specialties", {"name_ar": "تخصص الحراسة"}, at)
SPC = r["id"] if s in (200, 201) else None
if SPC is None: SPC = call("GET", "/specialties?all=1", None, at)[1][0]["id"]
def doctor(nm, rid):
    s, r, _ = call("POST", "/admin/doctors", {"name_ar": nm, "specialty_id": SPC, "region_id": rid, "clinic_name": "عيادة الاختبار",
                                             "address": "شارع الاختبار", "schedule": "يوميًا", "phone": "0473111111"}, at)
    assert s == 201, (s, r)
    did = r["id"]
    assert call("POST", "/admin/doctors/%d/publish" % did, {"published": True}, at)[0] == 200
    return did
D_V1 = doctor("د. حراسة القرية 1", V1)
D_CLOSED = doctor("د. المنطقة المقفولة", CLOSED)
def lab(nm, rid):
    s, r, _ = call("POST", "/admin/labs", {"name_ar": nm, "region_id": rid, "address": "شارع الاختبار", "hours": "يوميًا",
                                          "tests": "صورة دم", "phone": "0473111111"}, at)
    assert s == 201, (s, r)
    lid = r["id"]
    assert call("POST", "/admin/labs/%d/publish" % lid, {"published": True}, at)[0] == 200
    return lid
L_V1 = lab("معمل قرية الحراسة 1", V1)
L_CLOSED = lab("معمل المنطقة المقفولة", CLOSED)
s, r, _ = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "gd-cat", "name_ar": "تصنيف الحراسة", "is_active": True}, at)
CAT = r["id"]
call("POST", "/admin/categories/%d/fields" % CAT, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
def listing(title, rid):
    t, uid = newuser()
    s, r, _ = call("POST", "/listings", {"category_id": CAT, "region_id": rid, "title": title, "description": "وصف",
                                        "fields": {"price": 100}, "request_key": "k" + title}, t)
    assert s == 201, (s, r)
    call("POST", "/admin/listings/%d/review" % r["id"], {"status": "approved"}, at)
    return r["id"]
LST_V1 = listing("إعلان قرية الحراسة 1", V1)
LST_CLOSED = listing("إعلان المنطقة المقفولة", CLOSED)
def banner(title, rid):
    s, r, _ = call("POST", "/admin/home-campaigns", {"title": title, "description": "", "destination_type": "market", "destination_value": "",
                                                    "start_date": "", "end_date": "", "sort_order": 1, "is_active": True, "region_id": rid}, at)
    assert s == 201, (s, r)
    return r["id"]
BN_GENERAL = banner("بانر عام", None)
BN_CLOSED = banner("بانر المنطقة المقفولة", CLOSED)

c1, C1 = newuser(); call("POST", "/me/region", {"region_id": V1}, c1)
c2, C2 = newuser(); call("POST", "/me/region", {"region_id": V2}, c2)
cg, CG = newuser(); call("POST", "/me/region", {"region_id": G}, cg)
cn, CN = newuser()  # بلا منطقة
stafft, STAFF = newuser(); sql("UPDATE users SET role='staff' WHERE id=?", STAFF)

def shops(q, t=None):
    s, r, h = call("GET", "/shops" + q, None, t); return s, r
ids = lambda p, t=None: [x["id"] for x in call("GET", p, None, t)[1]]

# =========================================================
# البند 1: all_regions=1 للأدمن/الموظفين بس
# =========================================================
print("\n== البند 1: all_regions=1", flush=True)
s, r = shops("?all_regions=1")
ok("زائر + all_regions=1: الباراميتر بيتجاهل -> فاضي + needs_region (مش 4 محلات من 4 مناطق) (%s)" % (r,),
   s == 200 and r["items"] == [] and r.get("needs_region") is True and r.get("scope") in (None, "none"))
s, r = shops("?all_regions=1", c1)
ok("عميل في قرية 1 + all_regions=1: نطاقه العادي بس (محله) ومفيش scope=all (%s)" % [x["id"] for x in r["items"]],
   s == 200 and [x["id"] for x in r["items"]] == [S_V1] and r.get("scope") != "all")
s, r = shops("?all_regions=1", c2)
ok("عميل في قرية 2 + all_regions=1: نطاقه العادي بس (%s)" % [x["id"] for x in r["items"]], [x["id"] for x in r["items"]] == [S_V2])
s, r = shops("?all_regions=1", cn)
ok("عميل بلا منطقة + all_regions=1: فاضي + needs_region (%s)" % (r,), r["items"] == [] and r.get("needs_region") is True)
s, r = shops("?all_regions=1&region_id=%d" % V3, c1)
ok("عميل + all_regions=1 + region_id لمنطقة تانية: الباراميتر الحر بيتجاهل، ونطاقه من حسابه (%s)" % [x["id"] for x in r["items"]],
   s == 200 and [x["id"] for x in r["items"]] == [S_V1] and r.get("scope") != "all")
s, r = shops("?all_regions=1", at)
ok("أدمن + all_regions=1: كل المحلات + scope=all (%s)" % sorted(x["id"] for x in r["items"]),
   s == 200 and sorted(x["id"] for x in r["items"]) == sorted([S_V1, S_V2, S_CLOSED, S_V3]) and r.get("scope") == "all")
s, r = shops("?all_regions=1", stafft)
ok("موظف + all_regions=1: كل المحلات برضه (%s)" % sorted(x["id"] for x in r["items"]),
   s == 200 and sorted(x["id"] for x in r["items"]) == sorted([S_V1, S_V2, S_CLOSED, S_V3]) and r.get("scope") == "all")
s, r = shops("?all_regions=1&region_id=%d" % V3, at)
ok("أدمن: all_regions=1 بيتغلّب على region_id زي الأول (%s)" % sorted(x["id"] for x in r["items"]),
   sorted(x["id"] for x in r["items"]) == sorted([S_V1, S_V2, S_CLOSED, S_V3]))
ok("المسار الشرعي: عميل قرية 1 بلا باراميتر -> محله بس", shops("", c1)[1]["items"] and [x["id"] for x in shops("", c1)[1]["items"]] == [S_V1])

# =========================================================
# البند 2: الفروع غير المفعّلة تخرج من النطاق
# =========================================================
print("\n== البند 2: منطقة مقفولة", flush=True)
ok("قبل الإقفال: محل المنطقة المقفولة ظاهر لعميل المحافظة (%s)" % S_CLOSED,
   S_CLOSED in [x["id"] for x in shops("", cg)[1]["items"]])
s, r, _ = call("POST", "/admin/regions/%d/active" % CLOSED, {"is_active": False}, at)
ok("إقفال منطقة 23-الشكل (%s)" % (s,), s == 200)
_c = sqlite3.connect(DB); _c.row_factory = sqlite3.Row
SC_M = region_scope.scope(_c, M); SC_G = region_scope.scope(_c, G); _c.close()
ok("region_scope.scope(المركز) ما فيهوش المنطقة المقفولة (%s)" % SC_M, CLOSED not in SC_M)
ok("region_scope.scope(المحافظة) ما فيهوش المنطقة المقفولة (%s)" % SC_G, CLOSED not in SC_G)
ok("الفروع المفعّلة لسه في النطاق (V1, V2) (%s)" % SC_M, V1 in SC_M and V2 in SC_M)
ok("الأسلاف المفعّلة لسه في النطاق (المركز، المحافظة) (%s)" % SC_G, M in SC_G and G in SC_G)
ok("صف الدولة ما زال مستثنى من النطاق", ROOT not in SC_G)
ok("المحلات: عميل المحافظة ما بقاش يشوف محل المنطقة المقفولة (%s)" % [x["id"] for x in shops("", cg)[1]["items"]],
   S_CLOSED not in [x["id"] for x in shops("", cg)[1]["items"]])
ok("والمحلات المفعّلة لسه ظاهرة (V1, V2)", set([S_V1, S_V2]) <= set(x["id"] for x in shops("", cg)[1]["items"]))
ok("الصيدليات: صيدلية المنطقة المقفولة خرجت (%s)" % ids("/medical/pharmacies?region_id=%d" % G), P_CLOSED not in ids("/medical/pharmacies?region_id=%d" % G))
ok("والصيدلية المفعّلة لسه ظاهرة", P_V1 in ids("/medical/pharmacies?region_id=%d" % G))
ok("الأطباء: دكتور المنطقة المقفولة خرج (%s)" % ids("/doctors?region_id=%d" % G), D_CLOSED not in ids("/doctors?region_id=%d" % G))
ok("والدكتور المفعّل لسه ظاهر", D_V1 in ids("/doctors?region_id=%d" % G))
ok("المعامل: معمل المنطقة المقفولة خرج (%s)" % ids("/labs?region_id=%d" % G), L_CLOSED not in ids("/labs?region_id=%d" % G))
ok("والمعمل المفعّل لسه ظاهر", L_V1 in ids("/labs?region_id=%d" % G))
ok("السوق: إعلان المنطقة المقفولة خرج (%s)" % ids("/listings?region_id=%d" % G), LST_CLOSED not in ids("/listings?region_id=%d" % G))
ok("وإعلان القرية المفعّلة لسه ظاهر", LST_V1 in ids("/listings?region_id=%d" % G))
_bn = [x["title"] for x in call("GET", "/home-campaigns?region_id=%d" % G)[1]]
ok("إعلانات الرئيسية: بانر المنطقة المقفولة خرج (%s)" % _bn, "بانر المنطقة المقفولة" not in _bn and "بانر عام" in _bn)
_admsh = call("GET", "/admin/shops?status=all", None, at)[1]
ok("الأدمن لسه شايف كل المحلات (بما فيها المقفولة) (%s)" % [x["id"] for x in _admsh],
   S_CLOSED in [x["id"] for x in _admsh] and S_V1 in [x["id"] for x in _admsh])
ok("الأدمن بيفتح صفحة محل في منطقة مقفولة (200)", call("GET", "/shops/%d/profile" % S_CLOSED, None, at)[0] == 200)
ok("الحساب اللي منطقته نفسها مقفولة لسه يشوف منطقته (%s)" % region_scope.scope(sqlite3.connect(DB), CLOSED).__contains__(CLOSED),
   CLOSED in region_scope.scope(sqlite3.connect(DB), CLOSED))

# =========================================================
# البند 3: صف الدولة مرفوض كنطاق
# =========================================================
print("\n== البند 3: صف الدولة region_id=1", flush=True)
s, r = shops("?region_id=%d" % ROOT)
ok("زائر + region_id=صف الدولة: فاضي + needs_region (مش كل مصر) (%s)" % (r,), s == 200 and r["items"] == [] and r.get("needs_region") is True)
s, r = shops("?region_id=%d" % ROOT, c1)
ok("عميل قرية 1 + region_id=صف الدولة: نطاقه العادي (%s)" % [x["id"] for x in r["items"]], [x["id"] for x in r["items"]] == [S_V1])
s, r = shops("?region_id=%d" % ROOT, at)
ok("أدمن + region_id=صف الدولة: يتعامل كـ«مفيش منطقة» (فاضي + needs_region) (%s)" % (r,), r["items"] == [] and r.get("needs_region") is True)
s, r, h = call("GET", "/medical/pharmacies?region_id=%d" % ROOT)
ok("الصيدليات: صف الدولة -> [] + X-Laqino-Scope=none (%s / %s)" % (r, h.get("X-Laqino-Scope")), s == 200 and r == [] and h.get("X-Laqino-Scope") == "none")
s, r, h = call("GET", "/medical/pharmacies?with_meta=1&region_id=%d" % ROOT)
ok("الصيدليات with_meta: scope=none + needs_region (%s)" % {k: r.get(k) for k in ("scope", "needs_region")},
   r.get("scope") == "none" and r.get("needs_region") is True and r.get("items") == [])
s, r, h = call("GET", "/listings?with_meta=1&region_id=%d" % ROOT)
ok("السوق: صف الدولة -> scope=none + needs_region (%s)" % {k: r.get(k) for k in ("scope", "needs_region", "total")},
   r.get("scope") == "none" and r.get("needs_region") is True and r.get("total") == 0)
s, r, h = call("GET", "/listings?region_id=%d" % ROOT)
ok("السوق (الشكل القديم): [] + هيدر النطاق none (%s / %s)" % (r, h.get("X-Laqino-Scope")), r == [] and h.get("X-Laqino-Scope") == "none")
s, r, h = call("GET", "/doctors?region_id=%d" % ROOT)
ok("الأطباء: صف الدولة مش بيرجّع كل مصر (%s)" % r, s == 200 and r == [])
s, r, h = call("GET", "/labs?region_id=%d" % ROOT)
ok("المعامل: صف الدولة مش بيرجّع كل مصر (%s)" % r, s == 200 and r == [])
s, r, h = call("GET", "/doctors?region_id=%d" % ROOT, None, c1)
ok("عميل قرية 1 + region_id=صف الدولة: نطاقه هو (%s)" % [x["id"] for x in r], [x["id"] for x in r] == [D_V1])
_bn = [x["title"] for x in call("GET", "/home-campaigns?region_id=%d" % ROOT)[1]]
ok("إعلانات الرئيسية: صف الدولة -> العام بس (%s)" % _bn, _bn == ["بانر عام"])
ok("المسار الشرعي لسه شغال: region_id=المركز -> أطباء المركز وفروعه (%s)" % sorted(ids("/doctors?region_id=%d" % M)),
   sorted(ids("/doctors?region_id=%d" % M)) == [D_V1])
ok("المسار الشرعي: region_id=المحافظة -> نفس الشيء", sorted(ids("/doctors?region_id=%d" % G)) == [D_V1])
ok("region_id غير رقمي لسه 400 (الشكل القديم)", call("GET", "/shops?region_id=abc")[0] == 400 and call("GET", "/listings?region_id=abc")[0] == 400)

# =========================================================
# البند 4: بوابة المنطقة على الزائر في صفحات التفاصيل
# =========================================================
print("\n== البند 4: بوابة الزائر", flush=True)
def det(path, t=None, hd=None):
    s, r, _ = call("GET", path, None, t, hd); return s, r
# المحل
s, r = det("/shops/%d/profile?region_id=%d" % (S_V1, V1))
ok("محل: زائر بمنطقة المحل -> 200 (%s)" % s, s == 200 and r.get("id") == S_V1)
s, r = det("/shops/%d/profile?region_id=%d" % (S_V1, V2))
ok("محل: زائر بمنطقة تانية -> 403 OUT_OF_REGION (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/shops/%d/profile" % S_V1)
ok("محل: زائر بلا منطقة -> 403 REGION_REQUIRED (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "REGION_REQUIRED" and "اختار" in str(r.get("error")))
s, r = det("/shops/%d/profile" % S_V1, hd={"X-Region-Id": str(V1)})
ok("محل: المنطقة من هيدر X-Region-Id -> 200", s == 200)
s, r = det("/shops/%d/profile" % S_V1, c1)
ok("محل: عميل في نفس القرية -> 200", s == 200)
s, r = det("/shops/%d/profile?region_id=%d" % (S_V1, V1), c2)
ok("محل: عميل قرية 2 بيبعت region_id بتاع قرية 1 -> 403 (بارام مايوسّعش نطاق المسجّل) (%s)" % s, s == 403)
s, r = det("/shops/%d/profile" % S_V1, at)
ok("محل: الأدمن -> 200", s == 200)
# الطبيب
s, r = det("/doctors/%d?region_id=%d" % (D_V1, V1))
ok("طبيب: زائر بمنطقة الطبيب -> 200", s == 200)
s, r = det("/doctors/%d?region_id=%d" % (D_V1, V2))
ok("طبيب: زائر بمنطقة تانية -> 403 OUT_OF_REGION (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/doctors/%d" % D_V1)
ok("طبيب: زائر بلا منطقة -> 403 REGION_REQUIRED", s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/doctors/%d" % D_V1, c1)
ok("طبيب: عميل نفس المنطقة -> 200", s == 200)
s, r = det("/doctors/%d" % D_V1, at)
ok("طبيب: الأدمن -> 200", s == 200)
# المعمل
s, r = det("/labs/%d?region_id=%d" % (L_V1, V1))
ok("معمل: زائر بمنطقة المعمل -> 200", s == 200)
s, r = det("/labs/%d?region_id=%d" % (L_V1, V3))
ok("معمل: زائر بمحافظة تانية -> 403 OUT_OF_REGION (%s)" % s, s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/labs/%d" % L_V1)
ok("معمل: زائر بلا منطقة -> 403 REGION_REQUIRED", s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/labs/%d" % L_V1, at)
ok("معمل: الأدمن -> 200", s == 200)
# الإعلان
s, r = det("/listings/%d?region_id=%d" % (LST_V1, V1))
ok("إعلان: زائر بمنطقة الإعلان -> 200", s == 200)
s, r = det("/listings/%d?region_id=%d" % (LST_V1, V2))
ok("إعلان: زائر بمنطقة تانية -> 403 OUT_OF_REGION (%s)" % s, s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/listings/%d" % LST_V1)
ok("إعلان: زائر بلا منطقة -> 403 REGION_REQUIRED", s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/listings/%d" % LST_V1, c1)
ok("إعلان: عميل نفس المنطقة -> 200", s == 200)
# الصيدلية
s, r = det("/medical/pharmacies/%d?region_id=%d" % (P_V1, V1))
ok("صيدلية: زائر بمنطقة الصيدلية -> 200", s == 200)
s, r = det("/medical/pharmacies/%d?region_id=%d" % (P_V1, V2))
ok("صيدلية: زائر بمنطقة تانية -> 403 OUT_OF_REGION (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "OUT_OF_REGION" and "الصيدلية" in str(r.get("error")))
s, r = det("/medical/pharmacies/%d" % P_V1)
ok("صيدلية: زائر بلا منطقة -> 403 REGION_REQUIRED", s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/medical/pharmacies/%d" % P_V1, c1)
ok("صيدلية: عميل نفس المنطقة -> 200", s == 200)
s, r = det("/medical/pharmacies/%d" % P_V1, at)
ok("صيدلية: الأدمن -> 200", s == 200)
# عدّاد أقسام الصيدلية بيمرّ بنفس البوابة
s, r = det("/medical/pharmacies/%d/category-counts" % P_V1)
ok("عدّاد أقسام الصيدلية: زائر بلا منطقة -> 403 REGION_REQUIRED", s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/medical/pharmacies/%d/category-counts?region_id=%d" % (P_V1, V1))
ok("عدّاد أقسام الصيدلية: زائر بمنطقتها -> 200", s == 200)
# صفحات التفاصيل لسه بتشتغل للمسجّل زي الأول
s, r = det("/shops/%d/profile" % S_V2, c2)
ok("المسار الشرعي: عميل قرية 2 بيفتح محل قريته", s == 200)
s, r = det("/listings/%d" % LST_V1, cg)
ok("المسار الشرعي: عميل المحافظة بيفتح إعلان القرية (سلف)", s == 200)

# =========================================================
# البند 5 (الكلاينت): منطقة الحساب من /me — صف الدولة أو منطقة مش موجودة = «مفيش منطقة»
# =========================================================
print("\n== البند 5: الكلاينت وفلاتر المنطقة", flush=True)
_ij = open("static/js/index.js", encoding="utf-8").read()
ok("index.js: دالة تحقق نطاق المنطقة موجودة", "async function regionScopeOk(id)" in _ij)
ok("index.js: التحقق بيعتمد على scope=region من السيرفر (نفس قاعدة الخادم)", "r.scope==='region'" in _ij)
ok("index.js: /me بيتحقق منه ويتبنّى لو نطاق صالح", "adoptAccountRegion(me)" in _ij)
ok("index.js: المنطقة المحفوظة غير الصالحة بتتشال قبل الرندر", "sanitizeStoredRegion()" in _ij and "localStorage.removeItem('rg')" in _ij)
ok("index.js: شيل المنطقة بيرجّع «اختار منطقتك» (بوابة الاختيار)", "function clearRegion(){R=0;" in _ij and "chip()" in _ij)
_sj = open("static/js/shops.js", encoding="utf-8").read()
ok("shops.js: «كل المناطق» بتظهر للأدمن/الموظف بس", "const STAFF=role==='admin'||role==='staff';if(!STAFF)ALL=0;" in _sj)
ok("shops.js: لسه بتبعت all_regions=1 للأدمن", "if(ALL)qs.push('all_regions=1')" in _sj)
ok("shops.js: بتبعت المنطقة في هيدر X-Region-Id لبوابة الزائر", 'rgHdr' in _sj and "X-Region-Id" in _sj)
ok("index.js: بتبعت المنطقة في هيدر X-Region-Id لبوابة الزائر", "X-Region-Id" in _ij)
ok("market.js: بتبعت المنطقة في هيدر X-Region-Id", "X-Region-Id" in open("static/js/market.js", encoding="utf-8").read())


# =========================================================
# البند 6 (تكملة بقرار المالك): النطاق من الحساب/الهيدر بس + منيو المحل + الأسلاف المقفولة
# =========================================================
print("\n== البند 6: النطاق من الحساب مش من بارام حر", flush=True)

# (أ) الأطباء والمعامل: بلا منطقة = فاضي + إشارة، مش القايمة الوطنية
s, r, h = call("GET", "/doctors")
ok("الأطباء: زائر بلا منطقة -> [] + X-Needs-Region (%s / %s)" % (r, h.get("X-Needs-Region")), s == 200 and r == [] and h.get("X-Needs-Region") == "1")
s, r, h = call("GET", "/labs")
ok("المعامل: زائر بلا منطقة -> [] + X-Needs-Region (%s / %s)" % (r, h.get("X-Needs-Region")), s == 200 and r == [] and h.get("X-Needs-Region") == "1")
s, r, h = call("GET", "/doctors", None, cn)
ok("الأطباء: عميل بلا منطقة -> [] (مش القايمة الوطنية) (%s)" % r, s == 200 and r == [])
s, r, h = call("GET", "/labs", None, cn)
ok("المعامل: عميل بلا منطقة -> [] (%s)" % r, s == 200 and r == [])
ok("والمسار الشرعي: زائر بمنطقة القرية لسه بيشوف دكاترتها (%s)" % ids("/doctors?region_id=%d" % V1),
   ids("/doctors?region_id=%d" % V1) == [D_V1])
ok("والمسار الشرعي: زائر بمنطقة القرية لسه بيشوف معملها", ids("/labs?region_id=%d" % V1) == [L_V1])

# (ب) عميل مسجّل: region_id الحر لمنطقة تانية ما بيغيّرش نطاقه — لا في القوايم ولا في العدّادات
def _items(path):
    body = call("GET", path + "?region_id=%d" % V3, None, c1)[1]
    return body["items"] if isinstance(body, dict) else body
ok("المحلات: عميل قرية 1 + region_id=قرية تانية -> محله هو (%s)" % [x["id"] for x in _items("/shops")], [x["id"] for x in _items("/shops")] == [S_V1])
ok("الأطباء: عميل قرية 1 + region_id=قرية تانية -> دكاترته (%s)" % [x["id"] for x in _items("/doctors")], [x["id"] for x in _items("/doctors")] == [D_V1])
ok("المعامل: عميل قرية 1 + region_id=قرية تانية -> معمله (%s)" % [x["id"] for x in _items("/labs")], [x["id"] for x in _items("/labs")] == [L_V1])
ok("الصيدليات: عميل قرية 1 + region_id=قرية تانية -> صيدليته (%s)" % [x["id"] for x in _items("/medical/pharmacies")], [x["id"] for x in _items("/medical/pharmacies")] == [P_V1])
ok("السوق: عميل قرية 1 + region_id=قرية تانية -> إعلان قريته (%s)" % [x["id"] for x in _items("/listings")], [x["id"] for x in _items("/listings")] == [LST_V1])
ok("إعلانات الرئيسية: عميل قرية 1 + region_id=قرية تانية -> بانر منطقته/العام (%s)" % [x["title"] for x in _items("/home-campaigns")],
   [x["title"] for x in _items("/home-campaigns")] == ["بانر عام"])
s, r = shops("?region_id=%d" % V3, c2)
ok("المحلات: عميل قرية 2 + region_id=قرية تانية -> محله هو (%s)" % [x["id"] for x in r["items"]], [x["id"] for x in r["items"]] == [S_V2])
s, r, h = call("GET", "/medical/pharmacies?with_meta=1&region_id=%d" % V3, None, c1)
ok("الصيدليات with_meta: عميل + بارام حر -> region_id بتاعه هو (%s)" % {k: r.get(k) for k in ("scope", "region_id")},
   r.get("scope") == "region" and r.get("region_id") == V1)

# (ج) الهيدر المُتحقَّق منه هو اللي بيوسّع النطاق لو الحساب بلا منطقة
s, r, h = call("GET", "/doctors", None, cn, {"X-Region-Id": str(V1)})
ok("الأطباء: عميل بلا منطقة + هيدر منطقته -> دكاترتها (%s)" % [x["id"] for x in r], [x["id"] for x in r] == [D_V1])
s, r, h = call("GET", "/doctors", None, cn, {"X-Region-Id": str(ROOT)})
ok("الأطباء: هيدر بصف الدولة مرفوض -> [] (%s)" % r, r == [])
s, r, _h = call("GET", "/shops", None, None, {"X-Region-Id": str(V3)})
ok("المحلات: زائر بهيدر X-Region-Id بس (بلا بارام) -> محلات المنطقة (%s)" % [x["id"] for x in r.get("items", [])],
   [x["id"] for x in r.get("items", [])] == [S_V3])
s, r, _h = call("GET", "/shops", None, None, {"X-Region-Id": str(ROOT)})
ok("المحلات: هيدر بصف الدولة مرفوض -> فاضي + needs_region (%s)" % (r,), r.get("items") == [] and r.get("needs_region") is True)

# (د) منيو المحل: نفس بوابة /profile بالظبط
s, r = det("/shops/%d/menu" % S_V1)
ok("منيو: زائر بلا منطقة -> 403 REGION_REQUIRED (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r), s == 403 and r.get("code") == "REGION_REQUIRED")
s, r = det("/shops/%d/menu?region_id=%d" % (S_V1, V2))
ok("منيو: زائر بمنطقة تانية -> 403 OUT_OF_REGION (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r), s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/shops/%d/menu?region_id=%d" % (S_V1, V1))
ok("منيو: زائر بمنطقة المحل -> 200 وفيه أصنافه (%s)" % s, s == 200 and isinstance(r, dict) and "items" in r)
s, r = det("/shops/%d/menu" % S_V1, c1)
ok("منيو: عميل نفس المنطقة -> 200 (%s)" % s, s == 200 and "items" in r)
s, r = det("/shops/%d/menu" % S_V3, c1)
ok("منيو: عميل منطقة تانية -> 403 OUT_OF_REGION (%s %s)" % (s, r.get("code") if isinstance(r, dict) else r), s == 403 and r.get("code") == "OUT_OF_REGION")
s, r = det("/shops/%d/menu" % S_V1, at)
ok("منيو: الأدمن -> 200 زي الأول (%s)" % s, s == 200)

# (هـ) الأسلاف المقفولة تخرج من النطاق كمان
G3 = region(ROOT, "governorate", "gd-gov3", "محافظة الأسلاف")
M3 = region(G3, "markaz", "gd-m3", "مركز مقفول")
V4 = region(M3, "zone", "gd-v4", "قرية تحت مركز مقفول")
S_M3 = shop("محل المركز المقفول", M3)
c4, C4 = newuser(); call("POST", "/me/region", {"region_id": V4}, c4)
ok("قبل الإقفال: القرية بتشوف محل المركز اللي فوقها (%s)" % [x["id"] for x in shops("", c4)[1]["items"]],
   S_M3 in [x["id"] for x in shops("", c4)[1]["items"]])
call("POST", "/admin/regions/%d/active" % M3, {"is_active": False}, at)
_c = sqlite3.connect(DB); _c.row_factory = sqlite3.Row
SC_V4 = region_scope.scope(_c, V4); SC_G3 = region_scope.scope(_c, G3); _c.close()
ok("scope(القرية) ما فيهوش المركز المقفول (%s)" % SC_V4, M3 not in SC_V4)
ok("scope(القرية) فيه القرية والمحافظة المفعّلة (%s)" % SC_V4, V4 in SC_V4 and G3 in SC_V4)
ok("scope(المحافظة) ما فيهوش المركز المقفول، وفروعه المفعّلة لسه فيه (%s)" % SC_G3, M3 not in SC_G3 and V4 in SC_G3)
ok("والمحتوى: القرية ما بقتش تشوف محل المركز المقفول (%s)" % [x["id"] for x in shops("", c4)[1]["items"]],
   S_M3 not in [x["id"] for x in shops("", c4)[1]["items"]])
ok("الأدمن لسه شايف محل المركز المقفول", S_M3 in [x["id"] for x in call("GET", "/admin/shops?status=all", None, at)[1]])
call("POST", "/admin/regions/%d/active" % M3, {"is_active": True}, at)

print(("\nFAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "\nALL PASSED")
sys.exit(1 if F else 0)
