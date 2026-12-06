import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""بحث /api/search: إعلانات السوق لازم تتفلتر بنفس شجرة المنطقة اللي /api/listings بيستخدمها
(المنطقة + أسلافها + فروعها). قبل الإصلاح كان البحث بيستخدم الفروع بس، فإعلان في المركز
مكانش يظهر لعميل في قرية تابعة له، رغم إنه ظاهر في صفحة السوق. قاعدة مؤقتة بالكامل."""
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
G = region(ROOT, "governorate", "tree-gov", "محافظة الشجرة")
M = region(G, "markaz", "tree-markaz", "مركز الشجرة")
V1 = region(M, "zone", "tree-v1", "قرية الشجرة الأولى")
V2 = region(M, "zone", "tree-v2", "قرية الشجرة التانية")
G2 = region(ROOT, "governorate", "tree-gov2", "محافظة تانية للشجرة")
M2 = region(G2, "markaz", "tree-markaz2", "مركز المحافظة التانية")
seller = user("01197000101")
cid = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "tree-cat", "name_ar": "تصنيف الشجرة", "is_active": True}, at)[1]["id"]
call("POST", "/admin/categories/%d/fields" % cid, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
def listing(title, rid):
    s, r = call("POST", "/listings", {"category_id": cid, "region_id": rid, "title": title, "description": "وصف", "fields": {"price": 500}}, seller)
    assert s == 201, (s, r)
    call("POST", "/admin/listings/%d/review" % r["id"], {"status": "approved"}, at); return r["id"]
L_M = listing("دراجة هوائية في المركز", M)      # إعلان على مستوى المركز
L_G2 = listing("دراجة هوائية محافظة تانية", M2)  # إعلان في شجرة مختلفة
def search(q, rid):
    s, r = call("GET", "/search?q=" + urllib.request.quote(q) + "&region_id=%d" % rid)
    assert s == 200, (s, r); return [x["id"] for x in r["listings"]]
def market(rid):
    s, r = call("GET", "/listings?region_id=%d" % rid)
    assert s == 200, (s, r); return [x["id"] for x in r]
ok("عميل القرية: إعلان المركز ظاهر في السوق (/api/listings) — المرجع", market(V1) == [L_M])
ok("عميل القرية: نفس الإعلان ظاهر في البحث (/api/search) — كان ناقص قبل الإصلاح", search("دراجة", V1) == [L_M])
ok("عميل المركز: البحث بيرجّع إعلان المركز", L_M in search("دراجة", M))
ok("عميل المحافظة (سلف): البحث بيرجّع إعلان المركز", L_M in search("دراجة", G))
ok("القرية التانية (نفس المركز): البحث بيرجّع إعلان المركز زي السوق", search("دراجة", V2) == market(V2) == [L_M])
ok("شجرة منطقة تانية: إعلان المركز مش ظاهر، وإعلانها هي ظاهر", search("دراجة", M2) == [L_G2])
ok("تطابق البحث والسوق على كل المستويات", all(search("دراجة", r) == market(r) for r in (G, M, V1, V2, G2, M2)))
print(("FAILED: %s" % json.dumps(F, ensure_ascii=False)) if F else "ALL PASSED")
sys.exit(1 if F else 0)
