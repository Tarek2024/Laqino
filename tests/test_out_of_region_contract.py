import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""عقد OUT_OF_REGION الموحد (حوكمة المنطقة الحاكمة):
المنطقة الحاكمة = اللي التطبيق بيبعتها مع الطلب، وإلا منطقة الحساب.
محل/صيدلية برّا شجرة المنطقة الحاكمة = 403 {"code":"OUT_OF_REGION","error":<نص عربي فيه المنطقتين>,"shop_region_id","shop_region_name","active_region_id"}.
القوايم الواسعة (المحلات، الإعلانات، الأطباء، المعامل، البحث) تفضل شجرة المنطقة لكن كل عنصر بياخد out_of_region + region_name.
قاعدة مؤقتة بالكامل، بلا أي اتصال خارجي."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error, urllib.parse
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, market
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8996; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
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
GA = region(ROOT, "governorate", "oo-gov-a", "محافظة ألف")
GB = region(ROOT, "governorate", "oo-gov-b", "محافظة باء")
A1 = region(GA, "markaz", "oo-city-a1", "مدينة ألف-1")

setting("shops_enabled", 1); setting("cart_enabled", 1)
now = int(time.time())
tid = ins("shop_types", name_ar="بقالة", slug="baqala", is_active=1, created_at=now)
ow, owid = user("01550002222")
cu, cuid = user("01550001111")
ok("ضبط منطقة الحساب للعميل", call("POST", "/me/region", {"region_id": GA}, cu)[0] == 200)

shb = ins("shops", owner_id=owid, type_id=tid, name_ar="محل باء", name_norm="محل باء", address="شارع باء", phone="01000000002", region_id=GB, status="approved", is_open=1, created_at=now, updated_at=now)
itb = ins("shop_items", shop_id=shb, name_ar="صنف باء", price=10, is_available=1, status="active", sort=0, created_at=now, updated_at=now)
shg = ins("shops", owner_id=owid, type_id=tid, name_ar="محل ألف", name_norm="محل ألف", address="شارع ألف", phone="01000000003", region_id=GA, status="approved", is_open=1, created_at=now, updated_at=now)
itg = ins("shop_items", shop_id=shg, name_ar="صنف ألف", price=12, is_available=1, status="active", sort=0, created_at=now, updated_at=now)
sh1 = ins("shops", owner_id=owid, type_id=tid, name_ar="محل ألف-1", name_norm="محل ألف-1", address="شارع ألف-1", phone="01000000004", region_id=A1, status="approved", is_open=1, created_at=now, updated_at=now)
it1 = ins("shop_items", shop_id=sh1, name_ar="صنف ألف-1", price=14, is_available=1, status="active", sort=0, created_at=now, updated_at=now)

# ---- 1) قرار المالك (8 ديسمبر 2026): مفيش إضافة للسلة من محل برّه نطاق منطقة العميل (قبل كده كان مسموح)
s, r, _ = call("POST", "/cart/items", {"shop_id": shb, "item_id": itb, "qty": 1, "region_id": GA}, cu)
ok("سلة: محل في منطقة تانية غير منطقة الحساب = 403 CART_SHOP_OUT_OF_REGION", s == 403 and r.get("code") == "CART_SHOP_OUT_OF_REGION", (s, r))
s, r, _ = call("POST", "/cart/items", {"shop_id": shb, "item_id": itb, "qty": 1, "region_id": 999999}, cu)
ok("سلة: جسم مزوّر بمنطقة تالتة مش بيعدّي (منطقة الحساب هي الحاكمة)", s == 403 and r.get("code") == "CART_SHOP_OUT_OF_REGION", (s, r))
s2, r2, _ = call("POST", "/cart/items", {"shop_id": shb, "item_id": itb, "qty": 1}, cu)
ok("سلة بلا region_id: نفس الرفض", s2 == 403 and r2.get("code") == "CART_SHOP_OUT_OF_REGION", (s2, r2))
s3, r3, _ = call("POST", "/cart/items", {"shop_id": shg, "item_id": itg, "qty": 1}, cu)
ok("سلة: محل في نفس منطقة الحساب = 200", s3 == 200 and r3.get("ok") is True, (s3, r3))
_cart = call("GET", "/cart", None, cu)[1]
ok("سلة فيها محل واحد بس (محل ألف) — المحل التاني اترفض", [g["shop_id"] for g in _cart["shops"]] == [shg], _cart)

# ---- 2) الدفع: منطقة الطلب = منطقة المحل = منطقة الحساب
s4, r4, _ = call("POST", "/cart/checkout", {"region_id": GA, "dropoff_text": "شارع الاختبار 5", "payment_method": "cash"}, cu)
ok("دفع: 201 والسلة فيها محل منطقة الحساب", s4 == 201, (s4, r4))
ok("دفع: الطلب اتسجل على منطقة الحساب/المحل", s4 == 201 and sql("SELECT region_id FROM cart_orders WHERE id=?", r4["id"])[0]["region_id"] == GA, r4)

# ---- 3) عقد OUT_OF_REGION على طلب الصيدلية
call("POST", "/providers/apply", {"name_ar": "صيدلية باء", "region_id": GB, "address": "شارع باء"}, ow)
puid = owid
call("POST", "/admin/providers/%d/review" % puid, {"status": "approved"}, at)
setting("products_enabled", 1); setting("pharmacy_products_enabled", 1)
s5, r5, _ = call("POST", "/medical/pharmacies/%d/order" % puid, {"region_id": GA, "items": [{"product_id": 1, "qty": 1}]}, cu)
ok("صيدلية: طلب من صيدلية برّا الحاكمة = 403 OUT_OF_REGION", s5 == 403 and r5.get("code") == "OUT_OF_REGION", (s5, r5))
ok("صيدلية: العقد كامل", isinstance(r5, dict) and r5.get("shop_region_id") == GB and r5.get("active_region_id") == GA and r5.get("shop_region_name") == "محافظة باء", r5)
s6, r6, _ = call("POST", "/medical/pharmacies/%d/order" % puid, {"region_id": GB, "items": [{"product_id": 1, "qty": 1}]}, cu)
ok("صيدلية: نفس الصيدلية مع منطقة باء مش 403", s6 != 403, (s6, r6))

# ---- 4) وسم القوايم الواسعة: المحلات (شجرة المنطقة تفضل زي ما هي + out_of_region + region_name)
s7, r7, _ = call("GET", "/shops?region_id=%d" % GA, None, cu)
items = {i["id"]: i for i in (r7.get("items") or [])} if isinstance(r7, dict) else {}
ok("محلات: محل في نفس المنطقة مش موسوم", shg in items and items[shg].get("out_of_region") is False, items.get(shg))
ok("محلات: محل في منطقة فرعية ظاهر وموسوم", sh1 in items and items[sh1].get("out_of_region") is True, items.get(sh1))
ok("محلات: region_name بيوصف منطقة المحل", sh1 in items and items[sh1].get("region_name") == "مدينة ألف-1", items.get(sh1))
ok("محلات: محل في منطقة تانية مش ظاهر في الشجرة", shb not in items, list(items))

# ---- 5) وسم البحث الشامل (الإعلانات/الصيدليات)
lid = ins("listings", user_id=owid, title="كرسي خشب", description="كرسي", price=100, category_id=int(sql("SELECT id FROM categories WHERE " + market.VISIBLE_CATEGORIES + " ORDER BY id LIMIT 1")[0]["id"]), region_id=A1, status="approved", created_at=now, condition="used", negotiable=0)
s8, r8, _ = call("GET", "/search?q=" + urllib.parse.quote("كرسي") + "&region_id=" + str(GA), None, cu)
ls = {x["id"]: x for x in (r8.get("listings") or [])} if isinstance(r8, dict) else {}
ok("بحث: إعلان من منطقة فرعية ظاهر وموسوم", lid in ls and ls[lid].get("out_of_region") is True, ls.get(lid))
ok("بحث: region_name للإعلان", lid in ls and ls[lid].get("region_name") == "مدينة ألف-1", ls.get(lid))
ok("بحث: مفاتيح الرد المتوقعة (بلا زيادات؛ scope وdoctors وlabs أضافهم البحث الذكي عن قصد)", isinstance(r8, dict) and sorted(r8.keys()) == sorted(["q", "region_id", "needs_region", "medicines", "pharmacies", "listings", "specialties", "products", "shop_items", "scope", "doctors", "labs"]), list(r8.keys()) if isinstance(r8, dict) else r8)

print("FAILS:", F if F else "لا شيء", flush=True)
sys.exit(1 if F else 0)
