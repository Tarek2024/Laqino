import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# الأسماء الإنجليزية الاختيارية: name_en على المحلات/الصيدليات/الأصناف/الأقسام/التصنيفات وأنواع المحلات،
# وtitle_en على عروض المنتجات والإعلانات. العمود إضافة فقط (nullable) والواجهة بتقع على العربي لو مفيش إنجليزي.
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_WA_VERIFY"] = "0"  # سيرفر الاختبار بلا تحقق واتساب
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp()
from testutil import seed_zones
import server, products, market
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
seed_zones()  # مناطق الرياض بقت بيانات اختبار (اتشالت من server.py)
BASE = "http://127.0.0.1:8817"; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8817), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None, {"Content-Type": "application/json", "X-Region-Id": "3", **({"Authorization": "Bearer " + t} if t else {})}, method=m)  # زي الكلاينت: منطقة الطلب في الهيدر (بوابة الزائر بقت تشترط منطقة)
    try: x = urllib.request.urlopen(r); return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e: return e.code, json.loads(e.read())

def ok(n, c): print(("PASS " if c else "FAIL ") + n); c or exit(1)

def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph, role=None):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)

# ---- 1) الأعمدة موجودة على قاعدة جديدة وفاضية (مفيش إنجليزي مزروع)
for table, col in (("providers", "name_en"), ("shops", "name_en"), ("shop_items", "name_en"), ("shop_categories", "name_en"),
                   ("shop_types", "name_en"), ("categories", "name_en"), ("product_offers", "title_en"), ("listings", "title_en")):
    cols = {r[1] for r in sql("PRAGMA table_info(%s)" % table)}
    ok("%s.%s موجود وعمود نصي اختياري" % (table, col), col in cols)

# ---- 2) محل: التقديم بالاسم الإنجليزي ← الاعتماد ← القراءة العامة
owner, oid = user("01012220001")
tid = call("GET", "/shop-types")[1]["items"][0]["id"]
s, r = call("POST", "/shops/apply", {"type_id": tid, "name_ar": "مطعم الشام", "name_en": "Al Sham Restaurant", "address": "شارع 1", "phone": "01000000001", "region_id": 3}, owner)
ok("تقديم محل بالاسم الإنجليزي", s == 201)
sid = r["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
shops_list = call("GET", "/shops?region_id=3")[1]["items"]
mine = [x for x in shops_list if x["id"] == sid][0]
ok("قائمة المحلات بترجع الاسم العربي زي ما هو", mine["name_ar"] == "مطعم الشام")
ok("وقائمة المحلات بترجع الاسم الإنجليزي", mine["name_en"] == "Al Sham Restaurant")
ok("اسم النوع جاي معاه نوعه الإنجليزي (فاضي لو مش مسجَّل)", mine["type_name_en"] is None and mine["type_name"] == call("GET", "/shop-types")[1]["items"][0]["name_ar"])
prof = call("GET", "/shops/%d/profile?region_id=3" % sid)[1]
ok("صفحة المحل فيها الاسمين", prof["name_ar"] == "مطعم الشام" and prof["name_en"] == "Al Sham Restaurant")
# الإدارة تصحّح الاسم الإنجليزي بدون ما تمس العربي
ok("الإدارة تعدّل الاسم الإنجليزي", call("POST", "/admin/shops/%d/edit" % sid, {"type_id": tid, "name_en": "Al-Sham Grill"}, at)[0] == 200)
prof = call("GET", "/shops/%d/profile?region_id=3" % sid)[1]
ok("الاسم الإنجليزي اتغيّر والعربي ما اتغيّرش", prof["name_en"] == "Al-Sham Grill" and prof["name_ar"] == "مطعم الشام")
# محل من غير اسم إنجليزي: المفتاح فاضي مش نص عربي مخترع
owner2, _ = user("01012220002")
s2, r2 = call("POST", "/shops/apply", {"type_id": tid, "name_ar": "مطعم بلا إنجليزي", "address": "شارع 2", "phone": "01000000002", "region_id": 3}, owner2)
call("POST", "/admin/shops/%d/review" % r2["id"], {"status": "approved"}, at)
other = [x for x in call("GET", "/shops?region_id=3")[1]["items"] if x["id"] == r2["id"]][0]
ok("محل من غير إنجليزي: name_en فاضي والعربي موجود", other["name_en"] is None and other["name_ar"] == "مطعم بلا إنجليزي")
ok("اسم إنجليزي أطول من 60 حرفًا مرفوض", call("POST", "/shops/apply", {"type_id": tid, "name_ar": "مطعم تاني", "name_en": "x" * 61, "address": "شارع 3", "phone": "01000000003", "region_id": 3}, owner2)[0] == 400)

# ---- 3) أصناف وأقسام المحل: كتابة من المالك وقراءة من المنيو العام
ok("إنشاء قسم محل بالإنجليزي", call("POST", "/owner/shops/%d/categories" % sid, {"name_ar": "مشويات", "name_en": "Grills"}, owner)[0] == 201)
cats = call("GET", "/owner/shops/%d/categories" % sid, None, owner)[1]["items"]
ok("قسم المحل بيرجع الاسم الإنجليزي", any(x["name_en"] == "Grills" and x["name_ar"] == "مشويات" for x in cats))
ok("إنشاء صنف بالإنجليزي", call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "كباب", "name_en": "Kebab", "price": 120}, owner)[0] == 201)
menu = call("GET", "/shops/%d/menu" % sid)[1]
ok("المنيو العام بيرجع اسم الصنف الإنجليزي", any(i["name_en"] == "Kebab" for i in menu["items"]))
ok("المنيو العام بيرجع اسم القسم الإنجليزي", any(c["name_en"] == "Grills" for c in menu["categories"]))
item_id = [i for i in menu["items"] if i["name_en"] == "Kebab"][0]["id"]
ok("تعديل صنف: الاسم الإنجليزي بيتغيّر", call("POST", "/owner/shops/%d/items/%d/edit" % (sid, item_id), {"name_en": "Kebab Skewers"}, owner)[0] == 200)
ok("والتعديل ظاهر في المنيو", any(i["name_en"] == "Kebab Skewers" for i in call("GET", "/shops/%d/menu" % sid)[1]["items"]))

# ---- 4) أنواع المحلات: إنشاء وتعديل من الإدارة
s, r = call("POST", "/admin/shop-types", {"name_ar": "صيدلية بيطرية", "name_en": "Vet Pharmacy", "slug": "vet", "sort": 9, "is_active": True, "require_image": False}, at)
ok("إنشاء نوع محل بالإنجليزي", s in (200, 201))
vtid = r["id"]
types = call("GET", "/shop-types")[1]["items"]
ok("قائمة الأنواع العامة فيها الاسم الإنجليزي", any(t["id"] == vtid and t["name_en"] == "Vet Pharmacy" for t in types))
ok("تعديل نوع محل بالإنجليزي", call("POST", "/admin/shop-types/%d/edit" % vtid, {"name_en": "Veterinary Pharmacy"}, at)[0] == 200)
ok("التعديل ظاهر", any(t["id"] == vtid and t["name_en"] == "Veterinary Pharmacy" for t in call("GET", "/shop-types")[1]["items"]))

# ---- 5) صيدلية: التقديم ← الاعتماد ← القراءة ← تعديلها لنفسها
ph, pid = user("01012220003")
ok("تقديم صيدلية بالاسم الإنجليزي", call("POST", "/providers/apply", {"name_ar": "صيدلية النور", "name_en": "Al Noor Pharmacy", "address": "شارع 4", "region_id": 3}, ph)[0] == 201)
call("POST", "/admin/providers/%d/review" % pid, {"status": "approved"}, at)
pubs = call("GET", "/medical/pharmacies?region_id=3")[1]
me = [x for x in pubs if x["id"] == pid][0]
ok("قائمة الصيدليات بترجع الاسمين", me["name_ar"] == "صيدلية النور" and me["name_en"] == "Al Noor Pharmacy")
ok("الصيدلية تعدّل اسمها الإنجليزي بنفسها", call("POST", "/provider/name", {"name_en": "Al Noor Pharmacy & Cosmetics"}, ph)[0] == 200)
ok("التعديل ظاهر في القائمة العامة", [x for x in call("GET", "/medical/pharmacies?region_id=3")[1] if x["id"] == pid][0]["name_en"] == "Al Noor Pharmacy & Cosmetics")
ok("واسمها العربي ما اتغيّرش", [x for x in call("GET", "/medical/pharmacies?region_id=3")[1] if x["id"] == pid][0]["name_ar"] == "صيدلية النور")
ok("الإدارة تعدّل الاسم الإنجليزي من إعدادات الصيدلية", call("POST", "/admin/providers/%d/settings" % pid, {"name_en": "Al Noor"}, at)[0] == 200)
ok("التعديل الإداري ظاهر", [x for x in call("GET", "/medical/pharmacies?region_id=3")[1] if x["id"] == pid][0]["name_en"] == "Al Noor")

# ---- 6) عروض المنتجات والإعلانات: نفس التحقق والقراءة
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
sql("UPDATE categories SET is_active=1 WHERE section='medical' AND parent_id IS NULL")
products.autoseed(c)  # تصنيفات المنتجات الطبية بذرة (بتحصل لما الإدارة تفعّل القسم)
med = c.execute("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL LIMIT 1").fetchone()
ok("فيه تصنيف طبي للاختبار", med is not None)
f = products._clean(c, {"title": "بنادول 500", "title_en": "Panadol 500", "category_id": med["id"], "price": 25})
ok("_clean بيحتفظ بالاسم الإنجليزي", f["title_en"] == "Panadol 500" and f["title"] == "بنادول 500")
f2 = products._clean(c, {"title": "بنادول 500", "category_id": med["id"], "price": 25})
ok("_clean من غير إنجليزي = None", f2["title_en"] is None)
try:
    products._clean(c, {"title": "بنادول 500", "title_en": "x" * 61, "category_id": med["id"], "price": 25}); long_ok = False
except ValueError: long_ok = True
ok("_clean بيرفض الإنجليزي الأطول من 60", long_ok)
c.close()

# إعلان معتمد مباشرة في القاعدة: القراءة العامة لازم تشيل title_en
# تصنيف سوق بالإنجليزي من الإدارة ← بيظهر في قائمة التصنيفات العامة
souq_root = sql("SELECT id FROM categories WHERE section='souq' AND parent_id IS NULL LIMIT 1")[0][0]
s, r = call("POST", "/admin/categories", {"parent_id": souq_root, "section": "souq", "slug": "furn", "name_ar": "أثاث", "name_en": "Furniture", "is_active": True}, at)
ok("إنشاء تصنيف بالإنجليزي", s in (200, 201))
cat_id = r["id"]
ok("تصنيف السوق ظاهر بعد الإنشاء", bool(sql("SELECT id FROM categories WHERE id=? AND id IN " + market.VISIBLE_CATEGORIES, cat_id)))
pub_cats = call("GET", "/categories?section=souq")[1]
pub_cats = pub_cats["items"] if isinstance(pub_cats, dict) and "items" in pub_cats else pub_cats
ok("قائمة التصنيفات العامة بترجع الاسم الإنجليزي", any(x["id"] == cat_id and x.get("name_en") == "Furniture" and x["name_ar"] == "أثاث" for x in pub_cats))
cat = [[cat_id]]
now = int(time.time())
sql("INSERT INTO listings(user_id,category_id,region_id,title,title_en,description,price,status,created_at,updated_at) VALUES(?,?,?,?,?,?,?, 'approved',?,?)",
    oid, cat[0][0], 3, "عربية للبيع", "Car for sale", "حالة جيدة", 50000, now, now)
ls = call("GET", "/listings?region_id=3")[1]
row = [x for x in (ls["items"] if isinstance(ls, dict) else ls) if x.get("title") == "عربية للبيع"]
ok("قائمة الإعلانات بترجع العنوان الإنجليزي", bool(row) and row[0]["title_en"] == "Car for sale")
ok("والعنوان العربي زي ما هو", bool(row) and row[0]["title"] == "عربية للبيع")

# ---- 7) ترحيل قاعدة قديمة: العمود بيتضاف فاضي من غير ما يلمس صف
c = sqlite3.connect(DB)
for table, col in (("providers", "name_en"), ("shops", "name_en"), ("shop_items", "name_en"), ("shop_categories", "name_en"),
                   ("shop_types", "name_en"), ("categories", "name_en"), ("product_offers", "title_en"), ("listings", "title_en")):
    try: c.execute("ALTER TABLE %s DROP COLUMN %s" % (table, col))
    except sqlite3.Error: pass
c.commit(); c.close()
server.init("01000000000", "AdminPass123")  # نفس مسار الترحيل اللي بيشتغل مع كل تشغيل
for table, col in (("providers", "name_en"), ("shops", "name_en"), ("shop_items", "name_en"), ("shop_categories", "name_en"),
                   ("shop_types", "name_en"), ("categories", "name_en"), ("product_offers", "title_en"), ("listings", "title_en")):
    cols = {r[1] for r in sql("PRAGMA table_info(%s)" % table)}
    ok("ترحيل قاعدة قديمة: %s.%s رجع" % (table, col), col in cols)
ok("ترحيل قاعدة قديمة: الصفوف ما اتلمستش (الاسم العربي لسه موجود)", sql("SELECT name_ar FROM shops WHERE id=?", sid)[0][0] == "مطعم الشام")
ok("ترحيل قاعدة قديمة: العمود رجع فاضي", sql("SELECT name_en FROM shops WHERE id=?", sid)[0][0] is None)
ok("بعد الترحيل القائمة العامة لسه شغالة", call("GET", "/shops?region_id=3")[0] == 200)
# ---- 8) أنواع المركبات والمناطق والسلة (اسم إنجليزي + fallback للعربي)
vt = call("GET", "/vehicle-types")[1]
ok("أنواع المركبات المزروعة ليها أسماء إنجليزية", [x["name_en"] for x in vt] == ["Motorcycle", "Tuk-tuk", "Private car", "Light truck"])
ok("وname المعروض = الإنجليزي", [x["name"] for x in vt] == ["Motorcycle", "Tuk-tuk", "Private car", "Light truck"])
ok("والعربي زي ما هو", [x["name_ar"] for x in vt] == ["موتوسيكل", "توك توك", "سيارة ملاكي", "سيارة نص نقل"])
ok("الإدارة تعدّل الاسم الإنجليزي لنوع مركبة", call("POST", "/admin/vehicle-types/motorcycle/rename", {"name_ar": "موتوسيكل", "name_en": "Motorbike"}, at)[0] == 200)
ok("التعديل ظاهر", [x for x in call("GET", "/vehicle-types")[1] if x["key"] == "motorcycle"][0]["name"] == "Motorbike")
server.init("01000000000", "AdminPass123")  # إعادة إقلاع: البذرة بتمس الصفوف الفاضية بس، فتعديل الأدمن ما يتمسحش
ok("إعادة الإقلاع ما بتمسحش تعديل الأدمن", [x for x in call("GET", "/vehicle-types")[1] if x["key"] == "motorcycle"][0]["name_en"] == "Motorbike")

regs = call("GET", "/regions?parent_id=3")[1]
ok("المناطق بترجع name_en (فاضي — مش مخترع) وname = العربي", all("name_en" in r and r["name_en"] is None and r["name"] == r["name_ar"] for r in regs))
r0 = regs[0]
ok("الإدارة تكتب اسم منطقة إنجليزي", call("POST", "/admin/regions/%d" % r0["id"], {"name_en": "Test Zone EN"}, at)[0] == 200)
r0b = [r for r in call("GET", "/regions?parent_id=3")[1] if r["id"] == r0["id"]][0]
ok("المنطقة بترجع الإنجليزي في name والعربي زي ما هو", r0b["name"] == "Test Zone EN" and r0b["name_en"] == "Test Zone EN" and r0b["name_ar"] == r0["name_ar"])
ok("تفريغ الإنجليزي بيرجّع fallback للعربي", call("POST", "/admin/regions/%d" % r0["id"], {"name_en": ""}, at)[0] == 200 and [r for r in call("GET", "/regions?parent_id=3")[1] if r["id"] == r0["id"]][0]["name"] == r0["name_ar"])

# قسم 7 شال أعمدة name_en وأعادها فاضية، فبنرجّع الأسماء الإنجليزية اللي هنختبر بيها
call("POST", "/admin/shops/%d/edit" % sid, {"type_id": tid, "name_en": "Al-Sham Grill"}, at)
call("POST", "/owner/shops/%d/items/%d/edit" % (sid, item_id), {"name_en": "Kebab Skewers"}, owner)
call("POST", "/admin/providers/%d/settings" % pid, {"name_en": "Al Noor"}, at)
call("POST", "/admin/cart", {"enabled": True}, at)
cust, cid = user("01012220009")
call("POST", "/owner/shops/%d/open" % sid, {}, owner)  # المحل لازم يكون مفتوح للدفع
ok("إضافة صنف للسلة", call("POST", "/cart/items", {"shop_id": sid, "item_id": item_id, "qty": 2}, cust)[0] == 200)
cr = call("GET", "/cart", None, cust)[1]
grp = cr["shops"][0]
ok("سلة: اسم المحل الإنجليزي جنب العربي", grp["shop_name_en"] == "Al-Sham Grill" and grp["shop_name"] == "Al-Sham Grill")
ok("سلة: سطر الصنف فيه name_en", grp["lines"][0]["name_en"] == "Kebab Skewers" and grp["lines"][0]["name"] == "Kebab Skewers")
s, r = call("POST", "/cart/checkout", {"dropoff_text": "شارع 5"}, cust)
ok("الطلب اتعمل", s == 201)
co = call("GET", "/cart/orders/%d" % r["id"], None, cust)[1]
st0 = co["stops"][0]
ok("محطة المحل في الطلب فيها shop_name_en جنب العربي", st0["shop_name_en"] == "Al-Sham Grill" and st0["shop_name"] == "مطعم الشام")
ok("وأصناف المحطة فيها name_en", st0["items"][0]["name_en"] == "Kebab Skewers" and st0["items"][0]["name"] == "Kebab Skewers")
# محطة صيدلية: الإنجليزي بييجي من اسم الصيدلية (اسم الدواء نفسه مفيش له مصدر إنجليزي)
import cart as cartmod
cc = sqlite3.connect(DB); cc.row_factory = sqlite3.Row
cc.execute("INSERT INTO cart_rx_stops(cart_order_id,seq,provider_id,prescription_id,items_json,items_total,created_at) VALUES(?,?,?,?,?,?,?)",
           (r["id"], 9, pid, 999, json.dumps([{"line_no": 1, "name": "دواء", "qty": 1, "price": 20.0}], ensure_ascii=False), 20.0, int(time.time())))
cc.commit()
view = cartmod._order_view(cc, cc.execute("SELECT * FROM cart_orders WHERE id=?", (r["id"],)).fetchone(), "customer")
cc.close()
rx_stop = [x for x in view["stops"] if x["stop_type"] == "pharmacy"][0]
ok("محطة الصيدلية فيها pharmacy_name_en", rx_stop["pharmacy_name_en"] == "Al Noor" and rx_stop["pharmacy_name"] == "صيدلية النور")

# ---- 9) تفاصيل الإعلان: title_en + أسماء التصنيف والمنطقة بالإنجليزي (زي قائمة الإعلانات)
sql("UPDATE listings SET title_en='Car for sale' WHERE title='عربية للبيع'")
sql("UPDATE categories SET name_en='Furniture' WHERE id=?", cat_id)
sql("UPDATE regions SET name_en='Riyad Center EN' WHERE id=3")
lid = sql("SELECT id FROM listings WHERE title='عربية للبيع'")[0][0]
det = call("GET", "/listings/%d?region_id=3" % lid)[1]
ok("تفاصيل الإعلان فيها title_en", det.get("title_en") == "Car for sale")
ok("والعنوان العربي زي ما هو", det["title"] == "عربية للبيع")
catnode = det["category"][-1]
ok("تصنيف الإعلان في التفاصيل فيه name_en", catnode.get("name_en") == "Furniture" and catnode.get("name_ar") == "أثاث")
ok("وname المترجَم في التفاصيل = الإنجليزي زي باقي الـAPI (localize)", catnode["name"] == "Furniture")
r3_ar = sql("SELECT name_ar FROM regions WHERE id=3")[0][0]
regnode = det["region"][-1]
ok("منطقة الإعلان في التفاصيل فيها name_en", regnode.get("name_en") == "Riyad Center EN" and regnode["name_ar"] == r3_ar)
ok("وname المترجَم للمنطقة = الإنجليزي", regnode["name"] == "Riyad Center EN")

# ---- 10) منيو المحل: كائن المحل فيه name_en وname زي قائمة المحلات والسلة
menu = call("GET", "/shops/%d/menu" % sid)[1]
ok("منيو المحل بيرجع name_en للمحل", menu["shop"].get("name_en") == "Al-Sham Grill")
ok("وname المترجَم = الإنجليزي", menu["shop"]["name"] == "Al-Sham Grill")
ok("والاسم العربي زي ما هو", menu["shop"]["name_ar"] == "مطعم الشام")
menu2 = call("GET", "/shops/%d/menu" % r2["id"])[1]
ok("محل بلا إنجليزي: name_en فاضي وname بيرجع العربي", menu2["shop"]["name_en"] is None and menu2["shop"]["name"] == "مطعم بلا إنجليزي")

print("كل اختبارات name_en نجحت")
