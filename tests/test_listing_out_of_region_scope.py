import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""وسم «برّا المنطقة» في /api/listings لازم يتحسب بنفس نطاق بوابة التفاصيل (_region_gate):
عضوية في region_scope.scope، مش مقارنة region_id بالحرف."""
import os, sys, json, threading, time, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, lv, slug, nm):
    if lv == "zone": return legacy_zone(pid, slug, nm)
    s, r = call("POST", "/admin/regions", {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": True}, at)
    assert s == 201, (s, r); return r["id"]
G = region(ROOT, "governorate", "oos-gov", "محافظة الوسم")
M = region(G, "markaz", "oos-markaz", "مركز الوسم")
V1 = region(M, "zone", "oos-v1", "قرية الوسم")
G2 = region(ROOT, "governorate", "oos-gov2", "محافظة تانية للوسم")
M2 = region(G2, "markaz", "oos-markaz2", "مركز المحافظة التانية")
seller = user("01197000201")
cid = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "oos-cat", "name_ar": "تصنيف الوسم", "is_active": True}, at)[1]["id"]
call("POST", "/admin/categories/%d/fields" % cid, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
def listing(title, rid):
    s, r = call("POST", "/listings", {"category_id": cid, "region_id": rid, "title": title, "description": "وصف", "fields": {"price": 500}}, seller)
    assert s == 201, (s, r)
    call("POST", "/admin/listings/%d/review" % r["id"], {"status": "approved"}, at); return r["id"]
L_M = listing("إعلان على مستوى المركز", M)
L_V1 = listing("إعلان في القرية نفسها", V1)
L_M2 = listing("إعلان في شجرة تانية", M2)
def rows(rid):
    s, r = call("GET", "/listings?region_id=%d" % rid)
    assert s == 200, (s, r); return {x["id"]: x for x in r}
cu = user("01197000202")
ok("ضبط منطقة حساب العميل على القرية", call("POST", "/me/region", {"region_id": V1}, cu)[0] == 200)

def rows_user():
    s, r = call("GET", "/listings", None, cu)
    assert s == 200, (s, r); return {x["id"]: x for x in r}

r1 = rows(V1)
ok("إعلان المركز (سلف) ظاهر لعميل القرية", L_M in r1)
ok("إعلان القرية ظاهر", L_V1 in r1)
ok("إعلان شجرة تانية مش ظاهر في القايمة", L_M2 not in r1)
ok("إعلان المركز مش موسوم «برّا المنطقة» (كان True قبل الإصلاح)", r1.get(L_M, {}).get("out_of_region") is False)
ok("إعلان القرية نفسه مش موسوم", r1.get(L_V1, {}).get("out_of_region") is False)
ok("مفيش أي صف في القايمة موسوم — الوسم مايتناقضش مع الفلترة", all(x.get("out_of_region") is False for x in r1.values()))
ru = rows_user()
ok("قايمة العميل المسجّل (من غير region_id في الطلب): إعلان المركز ظاهر ومش موسوم",
   ru.get(L_M, {}).get("out_of_region") is False)
ok("وقايمته مفيش فيها صف موسوم", all(x.get("out_of_region") is False for x in ru.values()))
s, d = call("GET", "/listings/%d?region_id=%d" % (L_M, V1))
ok("زائر بمنطقة القرية: إعلان المركز (سلف) بيفتح 200 (البوابة متسقة مع الوسم)", s == 200)
s, d = call("GET", "/listings/%d" % L_M)
ok("زائر بلا منطقة: 403 REGION_REQUIRED (بوابة المنطقة بقت على الزائر كمان)", s == 403 and isinstance(d, dict) and d.get("code") == "REGION_REQUIRED")
s, d = call("GET", "/listings/%d" % L_M2, None, cu)
ok("إعلان شجرة تانية: 403 OUT_OF_REGION للعميل المسجّل", s == 403 and isinstance(d, dict) and d.get("code") == "OUT_OF_REGION")
s, d = call("GET", "/listings/%d" % L_M, None, cu)
ok("وإعلان المركز (سلف) بيفتح 200 لنفس العميل", s == 200)
r2 = rows(M2)
ok("من ناحية الشجرة التانية: إعلانها ظاهر ومش موسوم", r2.get(L_M2, {}).get("out_of_region") is False)
ok("ومن ناحيتها إعلان المركز مش ظاهر", L_M not in r2)
print(("ALL PASS" if not F else "FAILED: %s" % F))
sys.exit(0 if not F else 1)
