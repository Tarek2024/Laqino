import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# إشعار «طلب توصيل جديد في منطقتك» (kind='order') للمناديب المعتمدين المتاحين في نفس المنطقة فقط،
# وممنوع أي نوع إشعار تاني يقع على نص المندوب (كان بيخلي العميل/المحل/الصيدلية يستلموا نص المندوب).
import os, re, sys, ast, json, glob, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, fcm
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8989; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: sys.exit(1)
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, name="u"):
    call("POST", "/register", {"phone": ph, "name": name, "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
sql("INSERT INTO regions(parent_id,level,slug,name_ar,is_active) VALUES(NULL,'governorate','far-zone','منطقة معزولة',1)")
FAR = sql("SELECT max(id) FROM regions")[0][0]  # منطقة معزولة: مش تابعة لمنطقة 3 ولا مجاورة لها
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)

# ---- 1) نصوص الإشعارات: نص المندوب لنوع 'order' فقط
def body(kind): return fcm.build_message("tok", kind, 60)["message"]["notification"]["body"]
COURIER = "طلب توصيل جديد في منطقتك"
ok("نوع order = نص المندوب", body("order") == COURIER)
ok("نوع cart_update مش نص المندوب", body("cart_update") != COURIER and "تحديث" in body("cart_update"))
ok("نوع delivery (صيدلية) مش نص المندوب", body("delivery") != COURIER)
ok("نوع community مش نص المندوب", body("community") != COURIER)
ok("نوع غير معروف = نص عام مش نص المندوب", body("something_new") != COURIER and body("something_new") == fcm.TEXTS["generic"])
ok("الـkind بيفضل زي ما هو في data (التطبيق يوجّه صح)",
   fcm.build_message("tok", "cart_update", 60)["message"]["data"] == {"kind": "cart_update"}
   and fcm.build_message("tok", "zzz", 60)["message"]["data"] == {"kind": "zzz"})
# كل نداء إشعار في الكود: _push(uids, kind, ...) / _push_to_users(..., kind=...) / _user_event_push(uid, kind, ...)
kinds = set()
for f in glob.glob("*.py") + glob.glob("domains/*.py"):
    for n in ast.walk(ast.parse(open(f, encoding="utf-8").read())):
        if not isinstance(n, ast.Call): continue
        fn = getattr(n.func, "id", getattr(n.func, "attr", ""))
        if fn in ("_push", "_user_event_push") and len(n.args) > 1 and isinstance(n.args[1], ast.Constant) and isinstance(n.args[1].value, str):
            kinds.add(n.args[1].value)
        if fn in ("_push", "_push_to_users", "_user_event_push", "send", "send_one", "build_message"):
            for kw in n.keywords:
                if kw.arg == "kind" and isinstance(kw.value, ast.Constant) and isinstance(kw.value.value, str):
                    kinds.add(kw.value.value)
ok("كل نوع إشعار مستخدم في الكود له نص في TEXTS (الناقص: %s)" % sorted(kinds - set(fcm.TEXTS)), kinds <= set(fcm.TEXTS))

# ---- 2) المستقبلون: مندوب معتمد متاح في نفس المنطقة فقط
cr_tok, cr_uid = user("01093000005", "courier-ok")
apply_docs(call, cr_tok); call("POST", "/admin/couriers/%d/review" % cr_uid, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFPR1"}, cr_tok)
cust_tok, cust_uid = user("01093000003", "customer")
shop_tok, shop_uid = user("01093000001", "shopowner")
pending_tok, pending_uid = user("01093000006", "courier-pending")
apply_docs(call, pending_tok)
away_tok, away_uid = user("01093000007", "courier-away")
apply_docs(call, away_tok); call("POST", "/admin/couriers/%d/review" % away_uid, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REFPR2"}, away_tok)
for tp in call("GET", "/admin/topups", None, at)[1]:
    if tp["status"] != "approved": call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
sql("UPDATE couriers SET is_available=1, region_id=3 WHERE user_id=?", cr_uid)
sql("UPDATE couriers SET is_available=1, region_id=? WHERE user_id=?", FAR, away_uid)  # منطقة تانية خالص
sql("UPDATE couriers SET is_available=0 WHERE user_id=?", cr_uid)  # غير متاح
now = int(time.time())
for uid in (cr_uid, cust_uid, shop_uid, pending_uid, away_uid):
    sql("INSERT OR REPLACE INTO fcm_tokens(token,user_id,platform,created_at,updated_at) VALUES(?,?,'android',?,?)", "tok-%d" % uid, uid, now, now)
st, o = call("POST", "/delivery/orders", {"region_id": 3, "pickup_text": "شارع 1", "dropoff_text": "شارع 10"}, cust_tok)
ok("الطلب اتعمل: %s %s" % (st, o), st in (200, 201))
oid = o["id"]
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
ok("مفيش حد بيوصله وهو غير متاح", cr_uid not in server.push_targets(c, oid))
sql("UPDATE couriers SET is_available=1 WHERE user_id=?", cr_uid)
t = server.push_targets(c, oid)
ok("المندوب المعتمد المتاح في نفس المنطقة هو الوحيد: %s" % t, t == [cr_uid])
ok("العميل صاحب الطلب مش بيوصله إشعار مناديب", cust_uid not in t)
ok("المحل/الصيدلية مش بيوصلهم إشعار مناديب", shop_uid not in t)
ok("مندوب لسه مش معتمد مش بيوصله", pending_uid not in t)
ok("مندوب في منطقة تانية مش بيوصله (بدون توسّع)", away_uid not in t)
# حساب مش مندوب عنده صف couriers معتمد ومتاح: ماينفعش يوصله إشعار مناديب
call("POST", "/admin/couriers/%d/review" % pending_uid, {"status": "approved"}, at)
sql("UPDATE couriers SET is_available=1, region_id=3 WHERE user_id=?", pending_uid)
sql("UPDATE users SET role='customer' WHERE id=?", pending_uid)
ok("حساب role مش courier مش بيوصله إشعار مناديب", pending_uid not in server.push_targets(c, oid))
c.close()
print("كل اختبارات مستقبلي إشعار الطلب نجحت", flush=True)
