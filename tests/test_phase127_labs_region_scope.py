import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
# عطل 2026-12-05: معامل كفر الشيخ معلّقة على المحافظة (region 2) ومستخدم في مركز الرياض (region 3) كان
# بيشوف «مفيش نتايج»، لأن فلتر المنطقة كان بيوسّع للفروع بس. القاعدة الجديدة: المنطقة + فروعها + أسلافها
# حتى المحافظة، وصف الدولة (country) ما يدخلش أبدًا في الاتساع لفوق. النشر والتفعيل زي ما هما.
import os, json, threading, urllib.request, urllib.error, urllib.parse, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8791), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
B = "http://127.0.0.1:8791"; DB = os.environ["LAQINO_DB"]
def call(m, p, d=None, t=None):
    r = urllib.request.Request(B + "/api" + urllib.parse.quote(p, safe="/?=&"), json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]

def mkregion(parent, level, slug, name):
    st, r = call("POST", "/admin/regions", {"parent_id": parent, "level": level, "slug": slug, "name_ar": name, "is_active": True}, at)
    assert st in (200, 201), (st, r)
    return r["id"]

def addlab(rid, name, published=True):
    st, r = call("POST", "/admin/labs", {"name_ar": name, "region_id": rid, "address": "شارع الاختبار", "hours": "يوميًا", "tests": "صورة دم", "phone": "0473111111"}, at)
    assert st == 201, (st, r)
    lid = r["id"]
    if published:
        assert call("POST", "/admin/labs/%d/publish" % lid, {"published": True}, at)[0] == 200
    return lid

# المشهد: محافظة كفر الشيخ (2) فيها مركز الرياض (3) وفيها حي (4). ومحافظة تانية (G) فيها مركز (M).
ids = lambda p: [x["id"] for x in call("GET", p)[1]]
G = mkregion(1, "governorate", "gov-test", "محافظة اختبار")
M = mkregion(G, "markaz", "gov-test-markaz", "مركز اختبار")
lab_gov2 = addlab(2, "معمل محافظة كفر الشيخ")      # على مستوى المحافظة
lab_govG = addlab(G, "معمل محافظة تانية")          # على مستوى محافظة تانية
lab_country = addlab(1, "معمل على مستوى الدولة")   # على صف الدولة نفسه

ok("مستخدم في مركز الرياض (3) يشوف معمل محافظته (2)", lab_gov2 in ids("/labs?region_id=3"))
ok("ومش شايف معمل محافظة تانية", lab_govG not in ids("/labs?region_id=3"))
ok("حي تحت المركز (4) يشوف معمل المحافظة كمان", lab_gov2 in ids("/labs?region_id=4"))
ok("مركز تحت محافظة تانية يشوف معمل محافظته بس", ids("/labs?region_id=%d" % M) == [lab_govG])
ok("صف الدولة ما بيتسحبش لفوق: معمل الدولة مش ظاهر لمركز", lab_country not in ids("/labs?region_id=3"))
ok("ومش ظاهر لمحافظة تانية", lab_country not in ids("/labs?region_id=%d" % G))
# 8 ديسمبر 2026: صف الدولة «مصر» مرفوض كنطاق — كان بيرجّع كل الدولة (السلوك القديم ده اتغيّر بقرار المالك)
ok("صف الدولة مرفوض كنطاق: مش بيرجّع كل الدولة (%s)" % ids("/labs?region_id=1"), ids("/labs?region_id=1") == [])
ok("الفلتر لسه بيمنع التكرار (كل معمل مرة واحدة)", len(ids("/labs?region_id=3")) == len(set(ids("/labs?region_id=3"))))

# is_published و is_active زي ما هما
hidden = addlab(2, "معمل مش منشور", published=False)
ok("غير المنشور مش بيظهر لمركز تحت المحافظة", hidden not in ids("/labs?region_id=3"))
assert call("POST", "/admin/labs/%d/publish" % hidden, {"published": True}, at)[0] == 200
ok("لما ينشر يظهر", hidden in ids("/labs?region_id=3"))
call("POST", "/admin/regions/%d/active" % G, {"is_active": False}, at)
ok("محافظة متعطّلة تخفي معاملها عن مركزها", ids("/labs?region_id=%d" % M) == [])
call("POST", "/admin/regions/%d/active" % G, {"is_active": True}, at)
ok("ولما ترجع تظهر تاني", ids("/labs?region_id=%d" % M) == [lab_govG])

# البلا فلتر زي ما هو، والبحث ما اتغيّرش
ok("بلا فلتر منطقة: ما نعرضش القايمة الوطنية — فاضي لحد ما يختار منطقته", ids("/labs") == [])
ok("البحث بالاسم لسه شغال جوه المنطقة", ids("/labs?q=كفر الشيخ&region_id=3") == [lab_gov2])
ok("قيمة منطقة غير صالحة 400 مش انهيار", call("GET", "/labs?region_id=x")[0] == 400)
print("ALL PASSED")

# خروج صريح بعد الطباعة: خيوط السيرفر الـdaemon بتكتب على stderr وقت إنهاء المفسّر،
# وده كان بيولّد "Fatal Python error: _enter_buffered_busy" وexit 134 بعد نجاح كل التأكيدات.
import os as _os, sys as _sys; _sys.stdout.flush(); _sys.stderr.flush(); _os._exit(0)
