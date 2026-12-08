import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""البحث الإنجليزي في كل مكان: كل بحث بيطابق الاسم/العنوان الإنجليزي (name_en/title_en) جنب العربي،
وصنف من غير اسم إنجليزي ما بيتلاقاش بالإنجليزي، والبحث العربي زي ما هو."""
import os, json, threading, tempfile, time, sqlite3, datetime, urllib.request, urllib.error, urllib.parse

DB = tempfile.mktemp(prefix="laqino-en-search-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-en-search-up-")
os.environ["LAQINO_WA_VERIFY"] = "0"  # التسجيل بدون تحقق من الهاتف (تست)
import server
from core.helpers import norm_ar
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8879), server.H).serve_forever, daemon=True).start(); time.sleep(.4)
B = "http://127.0.0.1:8879"
now = int(time.time())
region = 3


def call(m, p, d=None, t=None, hdr=None):
    # سبب التحديث (8 ديسمبر): بوابة المنطقة بقت على القوايم كمان، فالزائر لازم يبعت X-Region-Id.
    # الاختبار ده كان بيفترض إن القوايم مفتوحة للزائر بلا منطقة، وده اتغيّر مع عقد REGION_REQUIRED.
    r = urllib.request.Request(B + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", "X-Region-Id": str(region), **({"Authorization": "Bearer " + t} if t else {}), **(hdr or {})}, method=m)
    try:
        return json.loads(urllib.request.urlopen(r).read())
    except urllib.error.HTTPError as e:
        raise SystemExit("%s %s -> %s %s" % (m, p, e.code, e.read().decode()[:400]))


def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return call("POST", "/login", {"phone": ph, "password": "password1"})["token"]


at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})["token"]
_c0 = sqlite3.connect(DB)
_c0.execute("INSERT OR IGNORE INTO regions(id,parent_id,level,slug,name_ar,is_active) SELECT 99,parent_id,'markaz','eg-en-search-99','منطقة تانية',1 FROM regions WHERE id=?", (region,))
_c0.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('shops_enabled','1')")
_c0.commit(); _c0.close()

ta = user("01011110001"); pa = call("GET", "/me", None, ta)["id"]
tb = user("01011110002"); pb = call("GET", "/me", None, tb)["id"]
ts = user("01011110003"); shop_owner = call("GET", "/me", None, ts)["id"]
cust = call("GET", "/me", None, user("01011110004"))["id"]
call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": region, "address": "شارع ١"}, ta)
call("POST", "/providers/apply", {"name_ar": "صيدلية برة", "region_id": 99, "address": "شارع ٢"}, tb)
call("POST", "/admin/providers/%d/review" % pa, {"status": "approved"}, at)
call("POST", "/admin/providers/%d/review" % pb, {"status": "approved"}, at)
call("POST", "/admin/providers/%d/settings" % pa, {"name_en": "Al Noor Pharmacy"}, at)
call("POST", "/admin/features", {"products": True, "products_global_list": True}, at)
call("POST", "/admin/products/seed-categories", {}, at)
cat = call("GET", "/medical/product-categories?region_id=%d" % region)[0]["id"]


def product(tok, title, title_en):
    oid = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": 25}, tok)["id"]
    call("POST", "/admin/products/%d/review" % oid, {"status": "approved"}, at)
    call("POST", "/admin/products/%d/en" % oid, {"title_en": title_en}, at)
    return oid


oid_a = product(ta, "بنادول ٥٠٠", "Panadol 500")
oid_b = product(tb, "منتج برة المنطقة", "Zz Elsewhere Item")

c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
ttype = (c.execute("SELECT id FROM shop_types WHERE is_active=1 ORDER BY id LIMIT 1").fetchone() or [None])[0]
if not ttype:
    ttype = c.execute("INSERT INTO shop_types(slug,name_ar,sort,is_active) VALUES('en-search-shop','بقالة',1,1)").lastrowid
sid = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
                (shop_owner, ttype, "سوبر ماركت النور", "سوبر ماركت النور", "شارع ٣", "01011110003", region, now, now)).lastrowid
item_en = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (sid, "شاي", 20, now, now)).lastrowid
item_ar = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (sid, "سكر", 15, now, now)).lastrowid
c.execute("UPDATE shop_items SET name_en='Tea Pack' WHERE id=?", (item_en,))
spec = (c.execute("SELECT id FROM specialties WHERE is_active=1 ORDER BY id LIMIT 1").fetchone() or [None])[0]
if not spec:
    spec = c.execute("INSERT INTO specialties(name_ar,name_norm,is_active) VALUES(?,?,1)", ("باطنة", norm_ar("باطنة"))).lastrowid
did = c.execute("INSERT INTO doctors(name_ar,name_norm,name_en,specialty_id,region_id,clinic_name,clinic_name_en,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,1,?,?)",
                ("د. أحمد سيد", norm_ar("د. أحمد سيد"), "Dr Ahmed Sayed", spec, region, "عيادة النيل", "Nile Clinic", "01011110009", now, now)).lastrowid
labid = c.execute("INSERT INTO labs(name_ar,name_norm,region_id,address,tests,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,1,?,?)",
                  ("معمل النيل", norm_ar("معمل النيل"), region, "شارع ٤", "تحاليل دم", "01011110010", now, now)).lastrowid
c.execute("UPDATE labs SET name_en='Nile Lab' WHERE id=?", (labid,))
souq_cat = (c.execute("SELECT id FROM categories WHERE section='souq' AND parent_id IS NOT NULL AND is_active=1 ORDER BY id LIMIT 1").fetchone() or [None])[0]
if not souq_cat:
    root = (c.execute("SELECT id FROM categories WHERE section='souq' AND parent_id IS NULL ORDER BY id LIMIT 1").fetchone() or [None])[0]
    if not root:
        root = c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(NULL,'souq','souq-root','سوق',1,1)").lastrowid
    souq_cat = c.execute("INSERT INTO categories(parent_id,section,slug,name_ar,sort,is_active) VALUES(?,'souq','souq-en-search','أثاث',1,1)", (root,)).lastrowid
lid = c.execute("INSERT INTO listings(user_id,category_id,region_id,title,description,price,status,created_at) VALUES(?,?,?,?,?,?, 'approved',?)",
                (cust, souq_cat, region, "دراجة جبلية", "دراجة استخدام خفيف", 1500, now)).lastrowid
c.execute("UPDATE listings SET title_en='Mountain Bike' WHERE id=?", (lid,))
_exp = (datetime.date.today() + datetime.timedelta(days=400)).isoformat()
exid = c.execute("INSERT INTO exchange_deals(provider_id,title,details,qty,expiry_date,orig_price,price,status,created_at,updated_at) VALUES(?,?,?,1,?,100,50,'approved',?,?)",
                 (pa, "شامبو تريزمي", "شامبو وبلسم", _exp, now, now)).lastrowid
c.execute("UPDATE exchange_deals SET title_en='Tresemme Shampoo' WHERE id=?", (exid,))
c.commit(); c.close()  # ما نسيش اتصال كتابة مفتوح


def has(items, key, val):
    return any(x.get(key) == val for x in items)


# الزائر بلا منطقة: 403 REGION_REQUIRED (عقد البوابة، مش محتوى مفتوح)
try:
    urllib.request.urlopen(urllib.request.Request(B + "/api/shops/%d/menu?q=Tea" % sid, headers={"Content-Type": "application/json"}))
    raise SystemExit("menu without region must be 403 REGION_REQUIRED")
except urllib.error.HTTPError as e:
    _b = json.loads(e.read() or b"{}")
    assert e.code == 403 and _b.get("code") == "REGION_REQUIRED", (e.code, _b)
    print("PASS guest without region -> 403 REGION_REQUIRED")
menu_en = call("GET", "/shops/%d/menu?q=Tea" % sid)["items"]
menu_ar = call("GET", "/shops/%d/menu?q=%s" % (sid, urllib.parse.quote("شاي")))["items"]
menu_no = call("GET", "/shops/%d/menu?q=sugar" % sid)["items"]
print("menu en:", [i["name_ar"] for i in menu_en], "| ar:", [i["name_ar"] for i in menu_ar], "| sugar:", len(menu_no))
assert [i["id"] for i in menu_en] == [item_en], menu_en
assert [i["id"] for i in menu_ar] == [item_en], menu_ar
assert menu_no == [], menu_no

p_en = call("GET", "/medical/products?region_id=%d&q=Panadol" % region)
p_ar = call("GET", "/medical/products?region_id=%d&q=%s" % (region, urllib.parse.quote("بنادول")))
p_out = call("GET", "/medical/products?region_id=%d&q=Zz" % region)
p_other = call("GET", "/medical/products?region_id=99&q=Zz")
print("products en:", p_en["total"], "| ar:", p_ar["total"], "| Zz in 3:", p_out["total"], "| Zz in 99:", p_other["total"])
assert has(p_en["items"], "id", oid_a) and p_out["total"] == 0 and has(p_other["items"], "id", oid_b)
assert has(p_ar["items"], "id", oid_a)

l_en = call("GET", "/listings?region_id=%d&q=Bike" % region)
l_ar = call("GET", "/listings?region_id=%d&q=%s" % (region, urllib.parse.quote("دراجة")))
print("listings en:", len(l_en), "| ar:", len(l_ar))
assert has(l_en, "id", lid) and has(l_ar, "id", lid)

d_en = call("GET", "/doctors?region_id=%d&q=Ahmed" % region)
d_ar = call("GET", "/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote("أحمد")))
d_cl = call("GET", "/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote("Nile Clinic")))
print("doctors en:", len(d_en), "| ar:", len(d_ar), "| clinic:", len(d_cl))
assert d_en and d_ar and d_cl and d_en[0]["id"] == d_ar[0]["id"] == d_cl[0]["id"]

lab_en = call("GET", "/labs?region_id=%d&q=%s" % (region, urllib.parse.quote("Nile Lab")))
lab_ar = call("GET", "/labs?region_id=%d&q=%s" % (region, urllib.parse.quote("النيل")))
print("labs en:", len(lab_en), "| ar:", len(lab_ar))
assert lab_en and lab_ar and lab_en[0]["id"] == lab_ar[0]["id"]

ex_en = call("GET", "/provider/exchange?q=Tresemme", None, ta)
ex_ar = call("GET", "/provider/exchange?q=%s" % urllib.parse.quote("شامبو"), None, ta)
print("exchange en:", ex_en["total"], "| ar:", ex_ar["total"])
assert ex_en["total"] >= 1 and ex_ar["total"] >= 1 and has(ex_en["items"], "title_en", "Tresemme Shampoo")

s_ph = call("GET", "/search?region_id=%d&q=%s" % (region, urllib.parse.quote("Al Noor")))
s_pr = call("GET", "/search?region_id=%d&q=Panadol" % region)
s_li = call("GET", "/search?region_id=%d&q=Bike" % region)
print("search pharmacies:", [x["name_ar"] for x in s_ph["pharmacies"]], "| products:", len(s_pr["products"]), "| listings:", len(s_li["listings"]))
assert any(x["id"] == pa for x in s_ph["pharmacies"]), s_ph["pharmacies"]
assert any(x["id"] == oid_a for x in s_pr["products"]), s_pr["products"]
assert any(x["id"] == lid for x in s_li["listings"]), s_li["listings"]

print("PASS English search everywhere: menu, products, listings, doctors, labs, exchange, global search")
print("TOTAL OK")
