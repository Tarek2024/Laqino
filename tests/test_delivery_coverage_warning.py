import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""تحذير التغطية: طلب توصيل في منطقة مفيهاش مندوب معتمد بيرجع 201 عادي + courier_coverage (تحذير مش منع).
بيثبت إن مسار إنشاء الطلب ما اتغيرش: نفس الحالة ونفس المفاتيح، والتحذير بيختفي لما يبقى فيه مندوب مغطي."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]
DB = os.environ["LAQINO_DB"]
F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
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
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

q = lambda sql, *a: sqlite3.connect(DB).execute(sql, a).fetchall()
at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
cu = user("01012345678")
order = lambda pk: call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": pk, "dropoff_text": "عنوان التسليم"}, cu)

# --- 1) مفيش مندوب معتمد في المنطقة: الطلب يمشي عادي مع تحذير
s, r = order("استلام أول")
ok("الطلب اتعمل عادي 201 مع التحذير (%s)" % (s,), s == 201 and isinstance(r, dict) and isinstance(r.get("courier_coverage"), dict))
cc = (r or {}).get("courier_coverage") or {}
ok("كود التحذير NO_COURIER_COVERAGE", cc.get("code") == "NO_COURIER_COVERAGE")
ok("التحذير فيه المنطقة واسمها", cc.get("region_id") == 3 and bool(cc.get("region_name")))
ok("السلوك القديم زي ما هو: status=searching ورقم تسليم 6 أرقام",
   r.get("status") == "searching" and len(str(r.get("delivery_code"))) == 6)
ok("مفاتيح الرد = القديمة + courier_coverage بس", sorted(r.keys()) == ["courier_coverage", "delivery_code", "id", "status"])
ok("مفيش region_mismatch (مفيش GPS في الطلب)", "region_mismatch" not in r)
oid = r["id"]
ok("الطلب محفوظ بحالته الطبيعية في القاعدة", q("select status from delivery_orders where id=?", oid)[0][0] == "searching")
ok("العميل شايف طلبه في قائمته", any(x["id"] == oid for x in call("GET", "/delivery/orders", None, cu)[1]))
ok("مفيش محفظة/عمولة اتلمست عند الإنشاء", q("select count(*) from wallet_entries")[0][0] == 0)

# --- 2) بعد اعتماد مندوب يغطي نفس المنطقة: نفس الطلب بلا تحذير
cr = user("01011111111"); cid = call("GET", "/me", None, cr)[1]["id"]
apply_docs(call, cr); call("POST", "/admin/couriers/%d/review" % cid, {"status": "approved"}, at)
s2, r2 = order("استلام تاني")
ok("مع مندوب مغطي: 201 وبلا courier_coverage (%s %s)" % (s2, sorted((r2 or {}).keys())),
   s2 == 201 and "courier_coverage" not in r2 and sorted(r2.keys()) == ["delivery_code", "id", "status"])
ok("الطلب التاني كمان searching", r2.get("status") == "searching")

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
