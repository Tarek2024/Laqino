import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# عطل 2026-12-05: مستخدم ساكن في حي (zone) تحت مركز الرياض كان بيشوف صفر معامل وصفر أطباء،
# لأن فلتر المنطقة في /api/labs و/api/doctors كان بيوسّع للفروع بس (COVER) — نزول من غير صعود.
# القاعدة: نفس اتساع الصيدليات (المنطقة + أسلافها + فروعها)، بس بسقف المحافظة: صف الدولة ما يدخلش.
import os, json, threading, urllib.request, urllib.error, urllib.parse, tempfile, time
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8792), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
B = "http://127.0.0.1:8792"
def call(m, p, d=None, t=None):
    r = urllib.request.Request(B + "/api" + urllib.parse.quote(p, safe="/?=&"), json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ids = lambda p: [x["id"] for x in (call("GET", p)[1] if isinstance(call("GET", p)[1], list) else call("GET", p)[1].get("items", []))]

def mkregion(parent, level, slug, name):
    st, r = call("POST", "/admin/regions", {"parent_id": parent, "level": level, "slug": slug, "name_ar": name, "is_active": True}, at)
    assert st in (200, 201), (st, r); return r["id"]

# محافظة → مركز → حي، ومحافظة تانية للمقارنة
G = mkregion(1, "governorate", "z-gov", "محافظة اختبار الحي")
M = mkregion(G, "markaz", "z-markaz", "مركز اختبار الحي")
# القرار (6 ديسمبر 2026): zone مبقاش مستوى يتعمل من الـAPI والمركز آخر مستوى؛
# الصفوف القديمة بتفضل وبتشتغل، فبنزرع صف الحي مباشرة في القاعدة (زي بيانات الإنتاج).
from testutil import legacy_zone
Z = legacy_zone(M, "z-zone", "حي اختبار")
G2 = mkregion(1, "governorate", "z-gov2", "محافظة تانية")
M2 = mkregion(G2, "markaz", "z-markaz2", "مركز تاني")

def addlab(rid, name):
    st, r = call("POST", "/admin/labs", {"name_ar": name, "region_id": rid, "address": "شارع الاختبار", "hours": "يوميًا", "tests": "صورة دم", "phone": "0473111111"}, at)
    assert st == 201, (st, r)
    lid = r["id"]; assert call("POST", "/admin/labs/%d/publish" % lid, {"published": True}, at)[0] == 200
    return lid

st, sp = call("POST", "/admin/specialties", {"name_ar": "تخصص اختبار"}, at)
SID = sp["id"] if st in (200, 201) else sp.get("id")
def adddoc(rid, name):
    st, r = call("POST", "/admin/doctors", {"name_ar": name, "specialty_id": SID, "region_id": rid, "address": "شارع الاختبار", "phone": "0473111111"}, at)
    assert st == 201, (st, r)
    did = r["id"]; assert call("POST", "/admin/doctors/%d/publish" % did, {"published": True}, at)[0] == 200, "publish failed"
    return did

lab_m = addlab(M, "معمل المركز")      # على مستوى المركز
lab_g2 = addlab(M2, "معمل محافظة تانية")
doc_m = adddoc(M, "د. المركز")
doc_g2 = adddoc(M2, "د. محافظة تانية")

print("regions: G=%d M=%d Z=%d G2=%d M2=%d" % (G, M, Z, G2, M2))
ok("ساكن الحي يشوف معمل المركز اللي فوقه", lab_m in ids("/labs?region_id=%d" % Z))
ok("ساكن الحي يشوف دكتور المركز اللي فوقه", doc_m in ids("/doctors?region_id=%d" % Z))
ok("ساكن الحي مش شايف معمل محافظة تانية", lab_g2 not in ids("/labs?region_id=%d" % Z))
ok("ساكن الحي مش شايف دكتور محافظة تانية", doc_g2 not in ids("/doctors?region_id=%d" % Z))
ok("المركز نفسه لسه شايف اللي عليه", lab_m in ids("/labs?region_id=%d" % M) and doc_m in ids("/doctors?region_id=%d" % M))
ok("المحافظة لسه شايفة فروعها", lab_m in ids("/labs?region_id=%d" % G) and doc_m in ids("/doctors?region_id=%d" % G))
ok("مفيش تسريب من صف الدولة: المحافظة التانية مش شايفة معمل المركز", lab_g2 in ids("/labs?region_id=%d" % M2) and lab_m not in ids("/labs?region_id=%d" % M2))
ok("ومنطقة تانية (مركز تاني) مش شايفة دكتور المركز", doc_m not in ids("/doctors?region_id=%d" % M2))
ok("مفيش تكرار في النتايج", len(ids("/labs?region_id=%d" % G)) == len(set(ids("/labs?region_id=%d" % G))) and len(ids("/doctors?region_id=%d" % G)) == len(set(ids("/doctors?region_id=%d" % G))))
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
