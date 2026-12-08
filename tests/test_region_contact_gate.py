import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# بوابة المنطقة على مسار /contact (طبيب ومعمل): كانت البوابة جوه `if not m[2]` فمسار /contact كان بيفلت منها،
# وعميل في منطقة يفتح بيانات تواصل طبيب/معمل في منطقة تانية (200 وفيه phone/whatsapp) بدل 403 OUT_OF_REGION.
# الإصلاح: البوابة اتنقلت قبل التفريع في server.py (الأطباء والمعامل)، فبتشتغل على /contact كمان.
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=8) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read() or b"null")
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

now = int(time.time())
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
# منطقتان حقيقيتان (مش تجريبيتين) تحت صف الدولة
c.execute("INSERT INTO regions(id,name_ar,name_en,slug,level,parent_id,is_active) VALUES(101,'مركز الرياض','Riyadh Center','riyad-center-a','markaz',1,1)")
c.execute("INSERT INTO regions(id,name_ar,name_en,slug,level,parent_id,is_active) VALUES(102,'مركز سيدي سالم','Sidi Salem Center','sidi-salem-b','markaz',1,1)")
c.execute("INSERT INTO specialties(id,name_ar,name_norm,name_en) VALUES(1,'باطنة','باطنه','Internal medicine')")
doc = c.execute("INSERT INTO doctors(name_ar,name_norm,name_en,specialty_id,region_id,phone,whatsapp,is_published,created_at,updated_at) VALUES('د. أحمد','د احمد','Dr Ahmed',1,102,'01011112222','01011112222',1,?,?)", (now, now)).lastrowid
lab = c.execute("INSERT INTO labs(name_ar,name_norm,region_id,address,tests,phone,is_published,created_at,updated_at) VALUES('معمل النيل','معمل النيل',102,'شارع ٤','تحاليل دم','01033334444',1,?,?)", (now, now)).lastrowid
c.commit(); c.close()

tA, uA = user("01090000001")   # عميل في منطقة 101
tB, uB = user("01090000002")   # عميل في منطقة 102
for t, u, rid in ((tA, uA, 101), (tB, uB, 102)):
    s, r = call("POST", "/me/region", {"region_id": rid}, t)
    ok("تحديد منطقة الحساب %d للعميل %d (%s)" % (rid, u, s), s in (200, 201) and (call("GET", "/me", None, t)[1].get("region_id") == rid))

# 1) عميل منطقة 101 (الرياض) يطلب بيانات تواصل طبيب في منطقة 102 (سيدي سالم) => 403 OUT_OF_REGION
s, r = call("GET", "/doctors/%d/contact" % doc, None, tA)
ok("طبيب: عميل من منطقة تانية -> 403 OUT_OF_REGION (got %s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and isinstance(r, dict) and r.get("code") == "OUT_OF_REGION" and not r.get("phone"))
# 2) نفس الحاجة للمعمل
s, r = call("GET", "/labs/%d/contact" % lab, None, tA)
ok("معمل: عميل من منطقة تانية -> 403 OUT_OF_REGION (got %s %s)" % (s, r.get("code") if isinstance(r, dict) else r),
   s == 403 and isinstance(r, dict) and r.get("code") == "OUT_OF_REGION" and not r.get("phone"))
# 3) عميل نفس المنطقة (102) ياخد بيانات التواصل عادي
s, r = call("GET", "/doctors/%d/contact" % doc, None, tB)
ok("طبيب: عميل نفس المنطقة -> 200 وفيه رقم (got %s %s)" % (s, r.get("phone") if isinstance(r, dict) else r),
   s == 200 and isinstance(r, dict) and r.get("phone") == "01011112222")
s, r = call("GET", "/labs/%d/contact" % lab, None, tB)
ok("معمل: عميل نفس المنطقة -> 200 وفيه رقم (got %s %s)" % (s, r.get("phone") if isinstance(r, dict) else r),
   s == 200 and isinstance(r, dict) and r.get("phone") == "01033334444")
# 3b) حساب مسجّل بلا منطقة (region_id = NULL، حال أي حساب جديد): ممنوع يقرا بيانات تواصل أي حد
tN, uN = user("01090000003")
s, r = call("GET", "/doctors/%d/contact" % doc, None, tN)
ok("حساب بلا منطقة: طبيب -> 403 REGION_REQUIRED (got %s %s)" % (s, (r or {}).get("code") if isinstance(r, dict) else r),
   s == 403 and isinstance(r, dict) and r.get("code") == "REGION_REQUIRED" and not r.get("phone"))
s, r = call("GET", "/labs/%d/contact" % lab, None, tN)
ok("حساب بلا منطقة: معمل -> 403 REGION_REQUIRED (got %s %s)" % (s, (r or {}).get("code") if isinstance(r, dict) else r),
   s == 403 and isinstance(r, dict) and r.get("code") == "REGION_REQUIRED" and not r.get("phone"))
call("POST", "/me/region", {"region_id": 102}, tN)
s, r = call("GET", "/doctors/%d/contact" % doc, None, tN)
ok("حساب بلا منطقة حدد منطقته (102): 200 وفيه الرقم", s == 200 and isinstance(r, dict) and r.get("phone") == "01011112222")
call("POST", "/me/region", {"region_id": 101}, tN)
s, r = call("GET", "/doctors/%d/contact" % doc, None, tN)
ok("ونقل لمنطقة 101: 403 OUT_OF_REGION تاني", s == 403 and isinstance(r, dict) and r.get("code") == "OUT_OF_REGION")

# 4) القراءة العامة (بدون /contact) لسه محمية بنفس البوابة
s, r = call("GET", "/doctors/%d" % doc, None, tA)
ok("طبيب: القراءة العامة من منطقة تانية -> 403 OUT_OF_REGION (got %s)" % s, s == 403)

print(("ALL CONTACT GATE TESTS PASSED" if not F else "FAILS: %r" % (F,)))
sys.exit(1 if F else 0)
