import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""فلترة المنطقة شاملة: الأطباء + المعامل + البانرات (وبوابة التبادل في تستها).

كل سطح بيتقاس على نفس قاعدة المحلات (region_scope.list_region + region_scope.scope):
- منطقة الحساب المحفوظة أولًا، وبعدها الهيدر للزائر؛ بارام region_id الحر ما يفتحش منطقة تانية.
- النطاق = المنطقة + أسلافها حتى المحافظة + فروعها المفعّلة.
- «كل المناطق» (all_regions=1) للأدمن/الموظف بس.
"""
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]
F = []
def ok(n, c, extra=""):
    print(("PASS " if c else "FAIL ") + n + (("  << " + str(extra)) if (not c and extra) else ""), flush=True)
    if not c: F.append(n)
def call(m, p, d=None, t=None, hdrs=None):
    h = {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {}), **(hdrs or {})}
    rq = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, h, method=m)
    try:
        x = urllib.request.urlopen(rq); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read())
        except Exception: return e.code, {}
def names(t, path, hdrs=None):
    s, b = call("GET", path, None, t, hdrs)
    return [i.get("name_ar") or i.get("title") for i in (b if isinstance(b, list) else [])]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
def user(ph, nm, rid=None):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if rid: call("POST", "/me/region", {"region_id": rid}, t)
    return t, uid
KFS, MK_A = 2, 3
GOV_B = call("POST", "/admin/regions", {"parent_id": 1, "level": "governorate", "slug": "gov-b-parity", "name_ar": "محافظة الشرقية", "is_active": True}, at)[1]["id"]
MK_B = call("POST", "/admin/regions", {"parent_id": GOV_B, "level": "markaz", "slug": "mk-b-parity", "name_ar": "مركز الزقازيق", "is_active": True}, at)[1]["id"]
SPEC = call("POST", "/admin/specialties", {"name_ar": "باطنة"}, at)[1]["id"]  # السييد مافيهوش تخصصات
ca, _ = user("01088000001", "عميل أ", MK_A)
cb, _ = user("01088000002", "عميل ب", MK_B)
cn, _ = user("01088000003", "عميل بلا منطقة")

def doctor(nm, rid):
    s, b = call("POST", "/admin/doctors", {"name_ar": nm, "specialty_id": SPEC, "region_id": rid, "phone": "01000000009", "clinic_name": "عيادة", "address": "شارع"}, at)
    assert s == 201, (s, b)
    call("POST", "/admin/doctors/%d/publish" % b["id"], {"published": 1}, at)
    return b["id"]
def lab(nm, rid):
    s, b = call("POST", "/admin/labs", {"name_ar": nm, "region_id": rid, "address": "شارع", "hours": "9-5", "tests": "تحاليل", "phone": "01000000009", "whatsapp": "01000000009"}, at)
    assert s == 201, (s, b)
    call("POST", "/admin/labs/%d/publish" % b["id"], {"published": 1}, at)
    return b["id"]
def camp(title, rid):
    s, b = call("POST", "/admin/home-campaigns", {"title": title, "description": "وصف", "destination_type": "home", "destination_value": "", "is_active": True, "region_id": rid, "sort_order": 1}, at)
    assert s == 201, (s, b)
    return b["id"]

doctor("دكتور الرياض", MK_A); doctor("دكتور المحافظة التانية", MK_B)
lab("معمل الرياض", MK_A); lab("معمل المحافظة التانية", MK_B)
camp("بانر الرياض", MK_A); camp("بانر المحافظة التانية", MK_B); camp("بانر عام", None)

# ---- الأطباء
_a = names(ca, "/doctors"); _b = names(cb, "/doctors")
ok("أطباء: العميل في الرياض يشوف دكتور منطقته", "دكتور الرياض" in _a, _a)
ok("أطباء: ما يشوفش دكتور محافظة تانية", "دكتور المحافظة التانية" not in _a, _a)
ok("أطباء: العميل التاني يشوف دكتوره بس", "دكتور المحافظة التانية" in _b and "دكتور الرياض" not in _b, _b)
ok("أطباء: بارام region_id الحر ما يسرّبش", "دكتور المحافظة التانية" not in names(ca, "/doctors?region_id=%d" % MK_B), names(ca, "/doctors?region_id=%d" % MK_B))
ok("أطباء: all_regions للعميل بتُتجاهل", "دكتور المحافظة التانية" not in names(ca, "/doctors?all_regions=1"))
ok("أطباء: all_regions للأدمن تجيب الكل", "دكتور المحافظة التانية" in names(at, "/doctors?all_regions=1"), names(at, "/doctors?all_regions=1"))
ok("أطباء: الزائر بالهيدر يشوف نطاقه بس", "دكتور الرياض" in names(None, "/doctors", {"X-Region-Id": str(MK_A)}) and "دكتور المحافظة التانية" not in names(None, "/doctors", {"X-Region-Id": str(MK_A)}))
ok("أطباء: بلا منطقة = فاضي (مش القايمة الوطنية)", names(cn, "/doctors") == [], names(cn, "/doctors"))

# ---- المعامل
_a = names(ca, "/labs"); _b = names(cb, "/labs")
ok("معامل: العميل في الرياض يشوف معمل منطقته", "معمل الرياض" in _a, _a)
ok("معامل: ما يشوفش معمل محافظة تانية", "معمل المحافظة التانية" not in _a, _a)
ok("معامل: بارام region_id الحر ما يسرّبش", "معمل المحافظة التانية" not in names(ca, "/labs?region_id=%d" % MK_B))
ok("معامل: all_regions للأدمن تجيب الكل", "معمل المحافظة التانية" in names(at, "/labs?all_regions=1"), names(at, "/labs?all_regions=1"))
ok("معامل: بلا منطقة = فاضي", names(cn, "/labs") == [], names(cn, "/labs"))

# ---- البانرات
_a = names(ca, "/home-campaigns"); _b = names(cb, "/home-campaigns")
ok("بانرات: عميل الرياض يشوف بانر منطقته", "بانر الرياض" in _a, _a)
ok("بانرات: ما يشوفش بانر محافظة تانية", "بانر المحافظة التانية" not in _a, _a)
ok("بانرات: البانر العام يظهر للكل", "بانر عام" in _a and "بانر عام" in _b, (_a, _b))
ok("بانرات: الزائر بلا منطقة يشوف العام بس", names(None, "/home-campaigns") == ["بانر عام"], names(None, "/home-campaigns"))
ok("بانرات: الزائر بالهيدر يشوف نطاقه + العام", "بانر الرياض" in names(None, "/home-campaigns", {"X-Region-Id": str(MK_A)}))

print("ALL PASSED" if not F else "FAILED: %s" % F)
sys.exit(1 if F else 0)
