import os as _o, sys as _s

_R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__)))
_s.path.insert(0, _R)
_o.chdir(_R)
"""استثناء حسابات التست من REGION_TEST عبر LAQINO_QA_PHONES (١٢ ديسمبر ٢٠٢٦).

الخلفية: قرار المالك ٨ ديسمبر إن مناطق التجربة تخرج من كل المسارات، فـPOST /api/me/region
بيرفض أي حساب بكود REGION_TEST — وده كان بيمنع أي QA على منطقة التجربة. الحارس نفسه سليم
ومش بنشيله؛ الإضافة إن أرقام محددة من متغير بيئة بس تعدّي.

الفحوص:
1. من غير المتغير: السلوك القديم بالحرف — منطقة تجربة = 400 REGION_TEST.
2. المتغير فيه رقم الحساب: نفس الحساب بيعدّي (200) ويختار منطقة التجربة.
3. حساب تاني مش في القايمة: لسه 400 REGION_TEST (الاستثناء للحسابات المحددة بس).
4. الصيغة مش مهمة: 2010... و010... بيمثلوا نفس الرقم.
5. المتغير فاضي (فواصل/مسافات بس): السلوك القديم.
"""
import os, sys, json, tempfile, threading, socket, time, re, urllib.request, urllib.error

os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db")
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
os.environ["LAQINO_WA_VERIFY"] = "0"
os.environ.pop("LAQINO_QA_PHONES", None)
import server
from http.server import ThreadingHTTPServer

F = []
N = [0]


def ok(name, cond, note=""):
    N[0] += 1
    print(("PASS " if cond else "FAIL ") + name + (" :: " + str(note) if note and not cond else ""), flush=True)
    if not cond:
        F.append(name)


server.init("01000000000", "AdminPass123")
_s = socket.socket()
_s.bind(("127.0.0.1", 0))
PORT = _s.getsockname()[1]
_s.close()
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.3)


def call(method, path, data=None, tok=None):
    body = json.dumps(data).encode() if data is not None else None
    r = urllib.request.Request(BASE + path, body, {"Content-Type": "application/json", **({"Authorization": "Bearer " + tok} if tok else {})}, method=method)
    try:
        x = urllib.request.urlopen(r, timeout=15)
        return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def reg_login(phone):
    call("POST", "/api/register", {"phone": phone, "name": "qa" + phone[-2:], "password": "password1"})
    st, j = call("POST", "/api/login", {"phone": phone, "password": "password1"})
    return j.get("token")


# منطقة تجربة: بنعملها بنفسنا في القاعدة المؤقتة (سلَج zzqa-test) عشان الفحص مستقل عن بيانات الإقلاع
import sqlite3
c = sqlite3.connect(os.environ["LAQINO_DB"])
c.row_factory = sqlite3.Row
parent = c.execute("SELECT id FROM regions WHERE level IN ('governorate','country') ORDER BY id LIMIT 1").fetchone()
parent_id = parent["id"] if parent else None
cur = c.execute("INSERT INTO regions(name_ar,name_en,slug,level,parent_id,is_active,sort) VALUES(?,?,?,?,?,1,999)",
                ("منطقة تجربة", "zzqa test", "zzqa-test", "markaz", parent_id))
test_rid = cur.lastrowid
c.commit()
c.close()
ok("found a test region in the seeded DB", test_rid is not None, test_rid)

AT = reg_login("01066660021")
BT = reg_login("01066660022")
ok("two customers registered", bool(AT) and bool(BT))

st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("no env var: test region still refused with REGION_TEST", st == 400 and j.get("code") == "REGION_TEST", (st, j))

os.environ["LAQINO_QA_PHONES"] = "01066660021"
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("listed phone: test region accepted", st == 200, (st, j))

st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=BT)
ok("unlisted phone: still REGION_TEST", st == 400 and j.get("code") == "REGION_TEST", (st, j))

os.environ["LAQINO_QA_PHONES"] = "201066660021"  # نفس الرقم بصيغة دولية
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=BT)
ok("international format matches the same phone", st == 400, (st, j))  # BT مش في القايمة
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("international format of the listed phone accepted", st == 200, (st, j))

os.environ["LAQINO_QA_PHONES"] = " , "
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("blank env var: back to the old behaviour", st == 400 and j.get("code") == "REGION_TEST", (st, j))

# إعداد قاعدة البيانات qa_phones هو المصدر الأول (قرار المالك 12 ديسمبر 2026): مفيش وصول لـ.env على السيرفر.
def set_db(val):
    c = sqlite3.connect(os.environ["LAQINO_DB"])
    c.execute("INSERT INTO settings VALUES('qa_phones',?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", (val,))
    c.commit()
    c.close()


os.environ.pop("LAQINO_QA_PHONES", None)
set_db("01066660022")
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=BT)
ok("DB setting alone (no env var): listed phone accepted", st == 200, (st, j))
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("DB setting alone: other phone still REGION_TEST", st == 400 and j.get("code") == "REGION_TEST", (st, j))

os.environ["LAQINO_QA_PHONES"] = "01066660021"
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("DB setting wins over the env var", st == 400 and j.get("code") == "REGION_TEST", (st, j))
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=BT)
ok("DB setting still the accepted one while env lists another phone", st == 200, (st, j))

set_db(" , ")
os.environ["LAQINO_QA_PHONES"] = "01066660021"
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("blank DB setting means no exception at all (env ignored)", st == 400 and j.get("code") == "REGION_TEST", (st, j))

c0 = sqlite3.connect(os.environ["LAQINO_DB"])
c0.execute("DELETE FROM settings WHERE key='qa_phones'")
c0.commit()
c0.close()
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("no DB row at all: env var is the fallback", st == 200, (st, j))

# اللوحة: POST /api/admin/settings بمفتاح qa_phones (قرار المالك 12 ديسمبر 2026)
ADM = call("POST", "/api/login", {"phone": "01000000000", "password": "AdminPass123"})[1].get("token")
ok("admin logged in", bool(ADM))
os.environ.pop("LAQINO_QA_PHONES", None)
st, j = call("POST", "/api/admin/settings", {"qa_phones": "+20 106 666 0021"}, tok=AT)
ok("non-admin cannot set qa_phones", st in (401, 403), (st, j))
st, j = call("POST", "/api/admin/settings", {"qa_phones": "+20 106 666 0021, 01066660022"}, tok=ADM)
ok("admin sets qa_phones and the numbers are normalised", st == 200 and j.get("qa_phones") == "1066660021,1066660022", (st, j))
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("phone set from the admin panel is accepted", st == 200, (st, j))
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=BT)
ok("second phone from the admin panel is accepted too", st == 200, (st, j))
st, j = call("POST", "/api/admin/settings", {"qa_phones": ""}, tok=ADM)
ok("empty list from the admin panel = no exception", st == 200 and j.get("qa_phones") == "", (st, j))
os.environ["LAQINO_QA_PHONES"] = "01066660021"
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("empty list beats the env var: still REGION_TEST", st == 400 and j.get("code") == "REGION_TEST", (st, j))
os.environ.pop("LAQINO_QA_PHONES", None)
st, j = call("POST", "/api/admin/settings", {"qa_phones": ["123"]}, tok=ADM)
ok("too-short number is rejected", st == 400, (st, j))
st, j = call("POST", "/api/admin/settings", {"qa_phones": "01066660021"}, tok=ADM)
_c = sqlite3.connect(os.environ["LAQINO_DB"])
_a = _c.execute("SELECT detail FROM audit_log WHERE action='settings.qa_phones' ORDER BY id DESC LIMIT 1").fetchone()
_c.close()
ok("qa_phones change is written to the audit log", bool(_a) and "1066660021" in (_a[0] or ""), _a)

set_db("")
os.environ.pop("LAQINO_QA_PHONES", None)
st, j = call("POST", "/api/me/region", {"region_id": test_rid}, tok=AT)
ok("neither DB setting nor env var: old behaviour", st == 400 and j.get("code") == "REGION_TEST", (st, j))

ok("no phone numbers hardcoded in the helper", "01066660021" not in open(os.path.join(_R, "server.py"), encoding="utf-8").read())

print("== %d checks, %d failed ==" % (N[0], len(F)))
if F:
    print("FAILED:", "; ".join(F))
    raise SystemExit(1)
print("ALL PASSED")
