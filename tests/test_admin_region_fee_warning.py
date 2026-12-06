import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تحذير الأدمن في تبويب المناطق: أي منطقة مفعّلة مفيهاش أجرة توصيل متعرّفة (ولا في أي أب لها) بيظهر عليها
تحذير واضح. تحذير عرض فقط — مفيش منع تفعيل ومفيش تغيير في رد API. الواجهة عبر test_ui_page_harness.js."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, subprocess, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import seed_zones
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
H = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "test_ui_page_harness.js")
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
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def ui(token, steps):
    r = subprocess.run(["node", H, "admin", BASE, token, json.dumps(steps)], capture_output=True, text=True, timeout=90)
    if r.returncode: print(r.stderr[:600])
    return json.loads(r.stdout)
WARN = "مفعّلة بلا أجرة توصيل"
def expected_warnings():
    rows = sql("SELECT id,parent_id,is_active FROM regions")
    fees = {r[0] for r in sql("SELECT region_id FROM region_fees")}
    by = {r[0]: r for r in rows}
    def has_fee(i):
        n = 0
        while i and n < 8:
            if i in fees: return True
            r = by.get(i); i = r[1] if r else None; n += 1
        return False
    return sum(1 for r in rows if r[2] == 1 and not has_fee(r[0]))
seed_zones()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
Z2 = sql("SELECT id FROM regions WHERE name_ar=?", "المجد 55")[0][0]

# ---- 1) مفيش أي أجرة متعرّفة: كل منطقة مفعّلة عليها التحذير
exp = expected_warnings()
r = ui(at, [{"js": "tab='regions';shell()", "wait": 1500, "snap": "v"}])
v = r.get("v") or ""
ok("UI: no script errors", r.get("errs") == [])
ok("عدد التحذيرات = عدد المناطق المفعّلة بلا أجرة (%d/%d)" % (v.count(WARN), exp), v.count(WARN) == exp and exp > 0)
ok("نص التحذير بيقول إن الدليفري مش هيشتغل في المنطقة", "الدليفري مش هيشتغل" in v)
ok("مفيش أي منع للتفعيل: زرار «إيقاف» لسه موجود على المناطق المفعّلة", "إيقاف" in v)

# ---- 2) شيل أجرة منطقة فرعية: التحذير يظهر عليها ويظهر عليها بس
ok("حذف أجرة المجد 55", call("POST", "/admin/region-fees/delete", {"region_id": Z2}, at)[0] == 200)
exp2 = expected_warnings()
r2 = ui(at, [{"js": "tab='regions';shell()", "wait": 1500, "snap": "v"}])
v2 = r2.get("v") or ""
ok("العدد زاد بواحد (%d/%d)" % (v2.count(WARN), exp2), v2.count(WARN) == exp2 == exp + 1)
i = v2.find("<b>المجد 55</b>"); seg = v2[i:i + 300] if i >= 0 else ""
ok("منطقة بلا أجرة عليها تحذير", i >= 0 and WARN in seg)

# ---- 3) أجرة على الأب: بتحمي المناطق الفرعية كلها (نفس قاعدة الوراثة في السيرفر)
ok("تحديد أجرة للمركز (الأب)", call("POST", "/admin/region-fees", {"region_id": 3, "fee": 40}, at)[0] in (200, 201))
exp3 = expected_warnings()
r3 = ui(at, [{"js": "tab='regions';shell()", "wait": 1500, "snap": "v"}])
v3 = r3.get("v") or ""
ok("مناطق تحت مركز مسعّر مالهاش تحذير (%d/%d)" % (v3.count(WARN), exp3), v3.count(WARN) == exp3 and exp3 < exp2)
i3 = v3.find("<b>المجد 55</b>"); seg3 = v3[i3:i3 + 300] if i3 >= 0 else ""
ok("المجد 55 اتغطت بأجرة الأب", i3 >= 0 and WARN not in seg3)

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
