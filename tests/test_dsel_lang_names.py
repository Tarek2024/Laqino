import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# أسماء التخصص/المنطقة في /api/doctors تتبع لغة الطلب (X-Lang)، والداتا نفسها ما بتتغيّرش:
#   - طلب عربي: الاسم العربي الأول (ما يظهرش "Internal medicine" جوه واجهة عربية).
#   - طلب إنجليزي: الاسم الإنجليزي الأول.
import os, json, threading, urllib.request, tempfile, time, sqlite3
from urllib.parse import quote
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; F = []
HDR = {}  # منطقة الزائر — بتتظبط بعد ما المنطقة تتعمل تحت
def call(m, p, d=None, hdr=None):
    # سبب التحديث (8 ديسمبر): بوابة المنطقة بقت على القوايم كمان. الاختبار كان بيفترض إن الزائر
    # بيشوف كل الأطباء بلا منطقة (الرياض الافتراضية القديمة)؛ بقى بيبعت X-Region-Id بمنطقة الاختبار.
    b = json.dumps(d).encode() if d is not None else None
    r = urllib.request.Request(BASE + p, data=b, method=m, headers={"Content-Type": "application/json", **HDR, **(hdr or {})})
    try:
        with urllib.request.urlopen(r, timeout=8) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
def ok(c, m): F.append(m) if c else (_ for _ in ()).throw(AssertionError(m))

db = sqlite3.connect(os.environ["LAQINO_DB"]); db.row_factory = sqlite3.Row
c = db.cursor()
c.execute("INSERT INTO regions(name_ar,name_en,slug,level,is_active) VALUES('مركز الرياض','Riyadh Center','riyadh-center','markaz',1)")
rid = c.lastrowid
c.execute("INSERT INTO specialties(name_ar,name_norm,name_en) VALUES('باطنة','باطنه','Internal medicine')")
sid = c.lastrowid
c.execute("INSERT INTO doctors(name_ar,name_norm,name_en,specialty_id,region_id,is_published,created_at,updated_at) VALUES('د. أحمد','د احمد','Dr Ahmed',?,?,1,0,0)", (sid, rid))
did = c.lastrowid
db.commit()
HDR["X-Region-Id"] = str(rid)  # منطقة الزائر للبوابة

s, rows = call("GET", "/doctors")
ok(s == 200, "GET /doctors 200 (got %s)" % s)
d = [r for r in rows if r.get("id") == did][0]
ok(d["specialty"] == "باطنة", "طلب عربي → التخصص بالعربي (got %r)" % d["specialty"])
ok(d["region_name"] == "مركز الرياض", "طلب عربي → المنطقة بالعربي (got %r)" % d["region_name"])

s, rows = call("GET", "/doctors", hdr={"X-Lang": "en"})
d = [r for r in rows if r.get("id") == did][0]
ok(d["specialty"] == "Internal medicine", "طلب إنجليزي → التخصص بالإنجليزي (got %r)" % d["specialty"])
ok(d["region_name"] == "Riyadh Center", "طلب إنجليزي → المنطقة بالإنجليزي (got %r)" % d["region_name"])
# نفس الحاجة في البحث الشامل /api/search (نفس اللي بيظهر في شاشة البحث)
s, res = call("GET", "/search?q=" + quote("أحمد") + "&region_id=%d" % rid)
ok(s == 200, "GET /search 200 (got %s)" % s)
_d = [r for r in (res.get("doctors") or []) if r.get("id") == did][0]
ok(_d["specialty"] == "باطنة", "بحث عربي → التخصص بالعربي (got %r)" % _d["specialty"])
ok(_d["region_name"] == "مركز الرياض", "بحث عربي → المنطقة بالعربي (got %r)" % _d["region_name"])

s, res = call("GET", "/search?q=" + quote("أحمد") + "&region_id=%d" % rid, hdr={"X-Lang": "en"})
_d = [r for r in (res.get("doctors") or []) if r.get("id") == did][0]
ok(_d["specialty"] == "Internal medicine", "بحث إنجليزي → التخصص بالإنجليزي (got %r)" % _d["specialty"])
ok(_d["region_name"] == "Riyadh Center", "بحث إنجليزي → المنطقة بالإنجليزي (got %r)" % _d["region_name"])
# قسم «صيدليات» في البحث: منطقة الصيدلية بلغة الطلب زي الأطباء والمعامل
c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,created_at) VALUES('01099998888','صيدلية النور','x','y','medical_provider',0)")
uid = c.lastrowid
c.execute("INSERT INTO providers(user_id,name_ar,name_en,kind,region_id,status,created_at) VALUES(?,?,?,?,?,?,?)",
          (uid, 'صيدلية النور', 'Nour Pharmacy', 'pharmacy', rid, 'approved', 0))
db.commit()
s, res = call("GET", "/search?q=" + quote("صيدلية النور") + "&region_id=%d" % rid)
_ph = res.get("pharmacies") or []
ok(bool(_ph), "بحث الصيدليات رجّع صف (got %r)" % (_ph,))
ok(_ph[0]["region_name"] == "مركز الرياض", "بحث عربي → منطقة الصيدلية بالعربي (got %r)" % _ph[0]["region_name"])

s, res = call("GET", "/search?q=" + quote("صيدلية النور") + "&region_id=%d" % rid, hdr={"X-Lang": "en"})
_ph = res.get("pharmacies") or []
ok(_ph[0]["region_name"] == "Riyadh Center", "بحث إنجليزي → منطقة الصيدلية بالإنجليزي (got %r)" % _ph[0]["region_name"])
print("PASS test_dsel_lang_names.py")
