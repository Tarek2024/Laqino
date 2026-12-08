import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""قرار المالك 8 ديسمبر 2026 بدّل معنى الاختبار ده: قبل كده كان بيثبت إن عميل حسابه GA يطلب من محل GB والطلب يتسجل على GB.
دلوقتي: الإضافة من محل خارج منطقة العميل بترجع 403 CART_SHOP_OUT_OF_REGION، والطلب مايتسجلش غير على منطقة العميل
(body region مختلف = 400 DELIVERY_REGION_NOT_YOURS)، والسلة القديمة مبتتفضاش. التصفح لسه بيتبع users.region_id."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error, urllib.parse
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, market
from testutil import apply_docs
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8997; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

F = []
def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); b = x.read(); h = dict(x.headers)
        try: return x.status, json.loads(b), h
        except Exception: return x.status, b, h
    except urllib.error.HTTPError as e:
        b = e.read(); h = dict(e.headers)
        try: return e.code, json.loads(b), h
        except Exception: return e.code, b, h

def ok(n, c, extra=""):
    print(("PASS " if c else "FAIL ") + n + (("  << " + str(extra)) if (not c and extra) else ""), flush=True)
    if not c: F.append(n)

def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def ins(table, **kw):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    cols = {r[1] for r in c.execute("PRAGMA table_info(%s)" % table).fetchall()}
    kw = {k: v for k, v in kw.items() if k in cols}
    cur = c.execute("INSERT INTO %s(%s) VALUES(%s)" % (table, ",".join(kw), ",".join("?" * len(kw))), list(kw.values()))
    c.commit(); i = cur.lastrowid; c.close(); return i

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

def setting(k, v):
    sql("INSERT INTO settings(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", k, str(v))

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
def region(pid, lv, slug, nm):
    s, r, _ = call("POST", "/admin/regions", {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": True}, at)
    assert s == 201, (s, r)
    return r["id"]

GA = region(ROOT, "governorate", "rs-a", "محافظة 13"); GB = region(ROOT, "governorate", "rs-b", "محافظة 14"); GC = region(ROOT, "governorate", "rs-c", "محافظة 15")
setting("shops_enabled", 1); setting("cart_enabled", 1)
now = int(time.time()); tid = ins("shop_types", name_ar="بقالة", slug="baqala", is_active=1, created_at=now)
ow, owid = user("01550002222"); cu, cuid = user("01550001111")
ok("account region = A", call("POST", "/me/region", {"region_id": GA}, cu)[0] == 200)
def mk(rid, nm, ph):
    s = ins("shops", owner_id=owid, type_id=tid, name_ar=nm, name_norm=nm, address="ش", phone=ph, region_id=rid, status="approved", is_open=1, created_at=now, updated_at=now)
    i = ins("shop_items", shop_id=s, name_ar="صنف " + nm, price=10, is_available=1, status="active", sort=0, created_at=now, updated_at=now); return s, i
sa, ia = mk(GA, "محل13", "01000000003"); sb, ib = mk(GB, "محل14", "01000000002"); sb2, ib2 = mk(GB, "محل14ب", "01000000005")
cb, cbid = user("01550003333"); ca, caid = user("01550004444")
for t, uid, rg in ((cb, cbid, GB), (ca, caid, GA)):
    apply_docs(call, t, rg); call("POST", "/admin/couriers/%d/review" % uid, {"status": "approved"}, at)
    call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "RS%04d" % uid}, t)
for tp in call("GET", "/admin/topups", None, at)[1]: call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
for t in (cb, ca): call("POST", "/courier/online", {"online": True}, t)

# 1) الإضافة من محل 14 لعميل حسابه 13 = رفض (الجسم 14 أو جسم مزوّر 15)
for body_rid in (GB, GC):
    s, r, _ = call("POST", "/cart/items", {"shop_id": sb, "item_id": ib, "qty": 1, "region_id": body_rid}, cu)
    ok("add from shop B (account A, body %s) = 403 CART_SHOP_OUT_OF_REGION" % body_rid,
       s == 403 and r.get("code") == "CART_SHOP_OUT_OF_REGION", (s, r))
cart = call("GET", "/cart", None, cu)[1]
ok("cart still empty after rejected adds", "shop_id" not in json.dumps(cart, ensure_ascii=False), cart)

# 2) محل من منطقة العميل: الطلب يتسجل على منطقة العميل، وأي region_id في الجسم غير منطقته = رفض
s, r, _ = call("POST", "/cart/items", {"shop_id": sa, "item_id": ia, "qty": 1}, cu)
ok("add from shop A (account A) = 200", s == 200, (s, r))
s, r, _ = call("POST", "/cart/checkout", {"region_id": GB, "dropoff_text": "ش 1", "request_key": "rk-own"}, cu)
ok("checkout from shop A (account A) = 201", s == 201, (s, r))
ok("order region = customer region A, body region B ignored",
   s == 201 and sql("SELECT region_id FROM cart_orders WHERE id=?", r["id"])[0][0] == GA, r)
va = call("GET", "/cart/courier/available", None, ca)[1]; vb = call("GET", "/cart/courier/available", None, cb)[1]
ids = lambda v: [x["id"] for x in (v["items"] if isinstance(v, dict) and "items" in v else v)]
ok("courier of A sees the order (count=%d)" % len(ids(va)), len(ids(va)) == 1, va)
ok("courier of B sees zero (count=%d)" % len(ids(vb)), len(ids(vb)) == 0, vb)
ok("customer account region unchanged by ordering", sql("SELECT region_id FROM users WHERE id=?", cuid)[0][0] == GA)
call("POST", "/cart/clear", {}, cu)

# 3) التصفح من users.region_id: عدّ العناصر ومناطقها
def browse(body_region=None):
    q = "/shops" + (("?region_id=%d" % body_region) if body_region else "")
    s, r, _ = call("GET", q, None, cu); return r["items"]
it = browse()
regs = [x["region_id"] for x in it]
ok("browse as account A: %d shops, regions=%s" % (len(it), sorted(set(regs))), len(it) == 1 and set(regs) == {GA} and regs.count(GB) == 0, regs)
ok("A customer sees zero from region B", sum(1 for x in it if x["region_id"] == GB) == 0)
# 4) تغيير المنطقة يدويًا والتصفح يتبع
ok("manual region change to B = 200", call("POST", "/me/region", {"region_id": GB}, cu)[0] == 200)
it = browse(); regs = [x["region_id"] for x in it]
ok("browse after manual change: %d shops all in B, zero from A" % len(it), len(it) == 2 and set(regs) == {GB}, regs)

# 5) سلة قديمة من منطقة: الإضافة من منطقة تانية بترفض والسلة القديمة بتفضل زي ما هي (مش بتتفضى)
s, r, _ = call("POST", "/cart/items", {"shop_id": sb, "item_id": ib, "qty": 1}, cu)
ok("add from shop B after moving account to B = 200", s == 200, (s, r))
s, r, _ = call("POST", "/cart/items", {"shop_id": sa, "item_id": ia, "qty": 1}, cu)
ok("add from shop A (account B) = 403 CART_SHOP_OUT_OF_REGION", s == 403 and r.get("code") == "CART_SHOP_OUT_OF_REGION", (s, r))
cart = json.dumps(call("GET", "/cart", None, cu)[1], ensure_ascii=False)
ok("old cart from region B kept, not emptied", ('"shop_id": %d' % sb) in cart, cart[:400])

print("FAILS:", F or "لا شيء"); sys.exit(1 if F else 0)
