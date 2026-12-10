import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""لوحة التبادل: الفلترة بالمنطقة بنفس قاعدة المحلات (region_scope).

العيب اللي بيتصلح هنا: /api/provider/exchange كان بياخد region_id من الاستعلام مباشرة، فأي صيدلية
تقدر تفتح لوحة أي محافظة بتمرير الرقم. بقى النطاق من region_scope.list_region (منطقة الحساب أولًا).

مقصود إن التبادل يفضل مطابقة المنطقة بالحرف (قرار منتج: الدايرة مبنية على ثقة منطقة بمنطقة)،
فالتست بيتأكد إن صيدلية على صف المحافظة ما بتظهرش لصيدلية في مركز تحتها — عكس المحلات.
"""
import os, sys, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3, datetime
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
import server
from http.server import ThreadingHTTPServer
from imgutil import png
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H); threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]
F = []
def ok(n, c, extra=""):
    print(("PASS " if c else "FAIL ") + n + (("  << " + str(extra)) if (not c and extra) else ""), flush=True)
    if not c: F.append(n)
def call(m, p, d=None, t=None):
    rq = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(rq); return x.status, json.loads(x.read() or b"{}")
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def sql(q, a=()):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, nm):
    call("POST", "/register", {"phone": ph, "name": nm, "password": "password1"}); t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
def pharmacy(ph, nm, rid):
    t, uid = user(ph, nm)
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": rid, "address": "x"}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return t, uid
exp = lambda d: (datetime.date.today() + datetime.timedelta(days=d)).isoformat()
def deal(t, title):
    fid = call("POST", "/listings/images", {"data": png()}, t)[1]["id"]
    s, b = call("POST", "/provider/exchange", {"title": title, "details": "تفاصيل", "qty": 5, "expiry_date": exp(200), "orig_price": 100, "price": 70, "image_file_ids": [fid]}, t)
    return b.get("id")
def approve(did):
    call("POST", "/admin/exchange/%d/review" % did, {"status": "approved"}, at)
def titles(t, qs=""):
    s, b = call("GET", "/provider/exchange" + qs, None, t)
    return [i["title"] for i in (b.get("items") or [])] if isinstance(b, dict) else []

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
# محافظة تانية + مركز تحتها (السييد فيه محافظة واحدة بس)
GOV_B = call("POST", "/admin/regions", {"parent_id": 1, "level": "governorate", "slug": "test-gov-b", "name_ar": "محافظة تانية", "is_active": True}, at)[1]["id"]
MK_B = call("POST", "/admin/regions", {"parent_id": GOV_B, "level": "markaz", "slug": "test-gov-b-markaz", "name_ar": "مركز المحافظة التانية", "is_active": True}, at)[1]["id"]
KFS, MK_A = 2, 3  # محافظة كفر الشيخ ومركز الرياض

ta, a = pharmacy("01077000001", "صيدلية أ", MK_A)      # مركز الرياض (تحت كفر الشيخ)
tb, b = pharmacy("01077000002", "صيدلية ب", MK_B)      # مركز في محافظة تانية
tc, c_ = pharmacy("01077000003", "صيدلية ج", KFS)      # على صف المحافظة نفسه

da, db, dc = deal(ta, "دواء أ - الرياض"), deal(tb, "دواء ب - محافظة تانية"), deal(tc, "دواء ج - كفر الشيخ")
for d in (da, db, dc): approve(d)

# ١) كل صيدلية تشوف إعلانها
ok("صيدلية أ تشوف إعلانها", "دواء أ - الرياض" in titles(ta), titles(ta))
ok("صيدلية ب تشوف إعلانها", "دواء ب - محافظة تانية" in titles(tb), titles(tb))

# ٢) صيدلية في مركز تشوف المحافظة اللي فوقها (زي المحلات)
ok("التبادل مطابقة بالحرف: أ ما تشوفش إعلان صيدلية على صف المحافظة (قرار منتج)", "دواء ج - كفر الشيخ" not in titles(ta), titles(ta))
ok("ب (محافظة تانية) ما تشوفش إعلانات كفر الشيخ", not any("كفر الشيخ" in x or "الرياض" in x for x in titles(tb)), titles(tb))

# ٣) بارام region_id الحر ما يفتحش لوحة منطقة تانية
ok("أ بتمرير region_id بتاع ب: لسه ما تشوفش إعلان ب", "دواء ب - محافظة تانية" not in titles(ta, "?region_id=%d" % MK_B), titles(ta, "?region_id=%d" % MK_B))
ok("ب بتمرير region_id بتاع أ: لسه ما تشوفش إعلان أ", "دواء أ - الرياض" not in titles(tb, "?region_id=%d" % MK_A), titles(tb, "?region_id=%d" % MK_A))

# ٤) حساب بلا منطقة محفوظة: النطاق بيرجع لمنطقة الصيدلية نفسها (مش لوحة كل الدولة)
td, d_ = pharmacy("01077000004", "صيدلية د", MK_A)
sql("UPDATE users SET region_id=NULL WHERE id=?", (d_,))
s, body = call("GET", "/provider/exchange", None, td)
_ts = [i["title"] for i in (body.get("items") or [])] if isinstance(body, dict) else []
ok("حساب بلا منطقة: النطاق من منطقة الصيدلية، ولسه ما بيشوفش محافظة تانية", s == 200 and "دواء أ - الرياض" in _ts and "دواء ب - محافظة تانية" not in _ts, _ts)

# ٥) البحث جوه اللوحة محصور في نفس النطاق
ok("بحث بالاسم ما بيجيبش من محافظة تانية", "دواء ب - محافظة تانية" not in titles(ta, "?q=%D8%AF%D9%88%D8%A7%D8%A1"), titles(ta, "?q=%D8%AF%D9%88%D8%A7%D8%A1"))

print("ALL PASSED" if not F else "FAILED: %s" % F)
sys.exit(1 if F else 0)
