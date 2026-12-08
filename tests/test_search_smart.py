import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""البحث الرئيسي «بحث ذكي»: الأطباء والمعامل أقسام في /api/search، الألقاب بتتشال من الاستعلام قبل التقطيع
(«دكتور أحمد قطب» = «أحمد قطب» = «قطب»)، اسم المحل/المطعم نفسه داخل المطابقة، /api/shops بيستخدم name_norm،
وأي كلمة في الاستعلام بتلاقي مكانها بأي ترتيب. كل البيانات في قاعدة مؤقتة."""
import os, json, threading, tempfile, time, sqlite3, urllib.request, urllib.error, urllib.parse

DB = tempfile.mktemp(prefix="laqino-smart-", suffix=".db")
os.environ["LAQINO_DB"] = DB
os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(prefix="laqino-smart-up-")
import server
from core.helpers import norm_ar, norm_search, search_kinds, split_query
from http.server import ThreadingHTTPServer

server.init("01000000000", "AdminPass123")
_srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)  # بورت حر يختاره النظام، مش ثابت
threading.Thread(target=_srv.serve_forever, daemon=True).start(); time.sleep(.4)
B = "http://127.0.0.1:%d" % _srv.server_address[1]
now = int(time.time())
region, far_region = 3, 99


def call(m, p, d=None, t=None):
    r = urllib.request.Request(B + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        return 200, json.loads(urllib.request.urlopen(r).read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def need(m, p, d=None, t=None):
    s, r = call(m, p, d, t)
    if s not in (200, 201): raise SystemExit("%s %s -> %s %s" % (m, p, s, str(r)[:300]))
    return r


ok = lambda n, c: print(("PASS " if c else "FAIL ") + n) or (c or exit(1))
at = need("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})["token"]


def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-2:], "password": "password1"})
    return need("POST", "/login", {"phone": ph, "password": "password1"})["token"]


# ---- صيدلية معتمدة + مخزون (عن طريق المسارات الحقيقية)
ph1 = user("01055550001"); u1 = need("GET", "/me", None, ph1)["id"]
need("POST", "/providers/apply", {"name_ar": "صيدلية النور", "region_id": region, "address": "شارع البحر"}, ph1)
need("POST", "/admin/providers/%d/review" % u1, {"status": "approved"}, at)
need("POST", "/provider/stock", {"medicine_name": "باراسيتامول", "available": True, "price": 30}, ph1)

# ---- إعلان سوق معتمد
sel = user("01055550002")
cid = need("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "bike", "name_ar": "دراجات", "is_active": True}, at)["id"]
need("POST", "/admin/categories/%d/fields" % cid, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
lid = need("POST", "/listings", {"category_id": cid, "region_id": region, "title": "دراجة هوائية", "description": "حالة ممتازة", "fields": {"price": 1500}}, sel)["id"]
need("POST", "/admin/listings/%d/review" % lid, {"status": "approved"}, at)

# ---- تخصص + أطباء + معامل + محلات (بيانات إدارة مباشرة في القاعدة المؤقتة)
sp = need("POST", "/admin/specialties", {"name_ar": "باطنة"}, at)["id"]
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
c.execute("INSERT OR IGNORE INTO regions(id,parent_id,level,slug,name_ar,is_active) SELECT 99,parent_id,'markaz','eg-smart-99','منطقة تانية',1 FROM regions WHERE id=?", (region,))
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('shops_enabled','1')")
doc = c.execute("INSERT INTO doctors(name_ar,name_norm,specialty_id,region_id,clinic_name,address,schedule,phone,whatsapp,is_published,created_at,updated_at) "
                "VALUES(?,?,?,?,?,?,?,?,?,1,?,?)", ("أحمد قطب", norm_ar("أحمد قطب"), sp, region, "عيادة النور", "شارع ١", "السبت ٥-٩", "0473111222", None, now, now)).lastrowid
c.execute("INSERT INTO doctors(name_ar,name_norm,specialty_id,region_id,clinic_name,address,schedule,phone,whatsapp,is_published,created_at,updated_at) "
          "VALUES(?,?,?,?,?,?,?,?,?,1,?,?)", ("أحمد قطب", norm_ar("أحمد قطب"), sp, far_region, "عيادة برة", "شارع ٩", "-", "0473999888", None, now, now))
c.execute("INSERT INTO doctors(name_ar,name_norm,specialty_id,region_id,clinic_name,address,schedule,phone,whatsapp,is_published,created_at,updated_at) "
          "VALUES(?,?,?,?,?,?,?,?,?,0,?,?)", ("قطب غير منشور", norm_ar("قطب غير منشور"), sp, region, "x", "x", "-", "0473000111", None, now, now))
lab = c.execute("INSERT INTO labs(name_ar,name_norm,region_id,address,hours,tests,home_visit,phone,whatsapp,is_published,created_at,updated_at) "
                "VALUES(?,?,?,?,?,?,0,?,?,1,?,?)", ("معمل النور للتحاليل", norm_ar("معمل النور للتحاليل"), region, "شارع ٢", "٨-١٠", "صورة دم كاملة", "0473222333", None, now, now)).lastrowid
ttype = (c.execute("SELECT id FROM shop_types WHERE name_ar LIKE '%مطعم%' ORDER BY id LIMIT 1").fetchone() or [None])[0]
if not ttype:
    ttype = c.execute("INSERT INTO shop_types(slug,name_ar,sort,is_active,created_at) VALUES('smart-rest','مطعم',1,1,?)", (now,)).lastrowid
owner = c.execute("INSERT INTO users(phone,name,pw_hash,salt,role,region_id,created_at) VALUES('01055550009','مالك','x','y','customer',?,?)", (region, now)).lastrowid
shop = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) "
                 "VALUES(?,?,?,?,?,?,?,'approved',1,?,?)", (owner, ttype, "مطعم الشام", "مطعم الشام", "شارع ٣", "01055550009", region, now, now)).lastrowid
item = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (shop, "ساندويتش فراخ", 45, now, now)).lastrowid
shop2 = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) "
                  "VALUES(?,?,?,?,?,?,?,'approved',1,?,?)", (owner, ttype, "مطعم الأمل", "مطعم الأمل", "شارع ٤", "01055550009", region, now, now)).lastrowid
item2 = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (shop2, "كشري", 30, now, now)).lastrowid
# ---- محلات اسمها فيه كلمة نوع: «سوق الخضار» و«دكتور شاورما» (اختبار الرجوع الآمن)
tg = c.execute("INSERT INTO shop_types(slug,name_ar,sort,is_active,created_at) VALUES('smart-grocery','بقالة',1,1,?)", (now,)).lastrowid
tf = c.execute("INSERT INTO shop_types(slug,name_ar,sort,is_active,created_at) VALUES('smart-fastfood','وجبات سريعة',1,1,?)", (now,)).lastrowid
shop3 = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) "
                  "VALUES(?,?,?,?,?,?,?,'approved',1,?,?)", (owner, tg, "سوق الخضار", norm_ar("سوق الخضار"), "شارع ٥", "01055550009", region, now, now)).lastrowid
item3 = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (shop3, "طماطم", 15, now, now)).lastrowid
shop4 = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) "
                  "VALUES(?,?,?,?,?,?,?,'approved',1,?,?)", (owner, tf, "دكتور شاورما", norm_ar("دكتور شاورما"), "شارع ٦", "01055550009", region, now, now)).lastrowid
item4 = c.execute("INSERT INTO shop_items(shop_id,name_ar,price,created_at,updated_at) VALUES(?,?,?,?,?)", (shop4, "شاورما فراخ", 70, now, now)).lastrowid
c.commit(); c.close()

S = lambda q, extra="": call("GET", "/search?q=" + urllib.parse.quote(q) + extra)[1]
R3 = "&region_id=%d" % region

# ---- 0) دالة التطبيع المشتركة نفسها
ok("norm_search strips titles at the edges and keeps the name", norm_search("دكتور أحمد قطب") == "احمد قطب" and norm_search("قطب دكتور") == "قطب"
   and norm_search("د. أحمد") == "احمد" and norm_search("معمل النور") == "النور" and norm_search("مطعم الشام") == "الشام")
ok("search_kinds flags the title the user typed", search_kinds("دكتور") == {"دكتور"} and search_kinds("صيدلية النور") == {"صيدليه"} and search_kinds("قطب") == set())

# ---- 1) الأطباء قسم مستقل في /api/search وكل صيغ الاسم بتوصله
for q in ("أحمد قطب", "احمد قطب", "قطب", "دكتور قطب", "دكتور احمد قطب", "طبيب قطب", "قطب أحمد"):
    r = S(q, R3)
    ids = [d["id"] for d in r["doctors"]]
    ok("/search %r -> the doctor, once, in-region only (قاعدة التست الصغيرة)" % q, ids == [doc])
r = S("قطب", R3)
ok("doctor row carries the public fields and no contact number", r["doctors"][0]["specialty"] == "باطنة" and r["doctors"][0]["clinic_name"] == "عيادة النور"
   and "phone" not in r["doctors"][0] and "whatsapp" not in r["doctors"][0] and "0473111222" not in json.dumps(r, ensure_ascii=False))
ok("unpublished doctor never shows", all(d["name_ar"] != "قطب غير منشور" for d in S("قطب", R3)["doctors"]))

# ---- 2) «دكتور» لوحده = قسم الأطباء (مش أقسام فاضية)
r = S("دكتور", R3)
ok("bare «دكتور» returns the doctors section only (قاعدة التست الصغيرة، مش كل القايمة)", [d["id"] for d in r["doctors"]] == [doc] and not r["medicines"] and not r["labs"] and not r["shop_items"])
ok("bare «صيدلية» returns pharmacies only", [p["name_ar"] for p in S("صيدلية", R3)["pharmacies"]] == ["صيدلية النور"] and not S("صيدلية", R3)["doctors"])
ok("bare «مطعم» returns restaurant items only", sorted(x["id"] for x in S("مطعم", R3)["shop_items"]) == sorted([item, item2]) and not S("مطعم", R3)["doctors"])

# ---- 3) المعامل
for q in ("معمل النور", "معمل", "النور للتحاليل", "صورة دم"):
    r = S(q, R3)
    ok("/search %r -> the lab (قاعدة التست الصغيرة)" % q, [x["id"] for x in r["labs"]] == [lab])
ok("lab row has no contact number", "phone" not in S("معمل", R3)["labs"][0] and "0473222333" not in json.dumps(S("معمل", R3), ensure_ascii=False))

# ---- 4) اسم المحل/المطعم نفسه بقى داخل المطابقة (كان أسماء الأصناف بس) + أي ترتيب
for q in ("مطعم الشام", "الشام مطعم", "الشام"):
    r = S(q, R3)
    ok("/search %r matches the shop name itself" % q, [x["id"] for x in r["shop_items"]] == [item])
ok("shop match still works by item name", [x["id"] for x in S("ساندويتش", R3)["shop_items"]] == [item])

# ---- 5) باقي الأقسام زي ما هي (شكل الرد القديم ما اتكسرش)
full = S("باراسيتامول", R3)
ok("medicines still work", [m["medicine_name"] for m in full["medicines"]] == ["باراسيتامول"] and full["medicines"][0]["pharmacy"] == "صيدلية النور")
ok("listing still works", [x["title"] for x in S("دراجة", R3)["listings"]] == ["دراجة هوائية"])
ok("specialty still works", [x["name_ar"] for x in S("باطنة", R3)["specialties"]] == ["باطنة"])
ok("response keeps every old key and adds the two new ones",
   set(["q", "region_id", "needs_region", "medicines", "pharmacies", "shop_items", "listings", "specialties", "products"]).issubset(set(full.keys()))
   and {"doctors", "labs"}.issubset(set(full.keys())) and "service_types" not in full)

# ---- 6) حالة «مفيش منطقة» واضحة مش أقسام فاضية صامتة
r = S("قطب")
ok("no region: explicit note + scope=none + nothing searched", r["needs_region"] is True and r["scope"] == "none" and r["note"] and not r["doctors"] and not r["labs"])
ok("with region: scope=region", S("قطب", R3)["scope"] == "region")
ok("limit caps the doctors section", len(S("قطب", R3 + "&limit=1")["doctors"]) <= 1)

# ---- 7) /api/doctors بيستخدم نفس التطبيع المشترك
for q in ("دكتور قطب", "قطب", "احمد", "أحمد قطب", "د. قطب"):
    s, r = call("GET", "/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote(q)))
    ok("/api/doctors?q=%r -> the doctor" % q, s == 200 and [x["id"] for x in r] == [doc])
ok("/api/doctors?q=«دكتور» لوحده -> القايمة زي ما كانت", [x["id"] for x in call("GET", "/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote("دكتور")))[1]] == [doc])
s, r = call("GET", "/labs?region_id=%d&q=%s" % (region, urllib.parse.quote("معمل النور")))
ok("/api/labs?q=«معمل النور» -> the lab", s == 200 and [x["id"] for x in r] == [lab])

# ---- 8) /api/shops بيبحث بـname_norm مع تطبيع عربي، وأي ترتيب، والرموز نص عادي
sh = lambda q: [x["id"] for x in call("GET", "/shops?region_id=%d&q=%s" % (region, urllib.parse.quote(q)))[1]["items"]]
ok("/shops?q=«الشام» finds the shop", sh("الشام") == [shop])
ok("/shops?q=«الشام مطعم» (ترتيب مختلف) finds it", sh("الشام مطعم") == [shop])
ok("/shops?q=«الامل» يلاقي «الأمل» بالتطبيع العربي", sh("الامل") == [shop2])
ok("/shops?q=«%» و«_» نص عادي مش wildcards", sh("%") == [] and sh("_") == [])
ok("/shops بلا q زي ما هو", len(sh("") ) == 4)  # بقوا ٤ بعد إضافة محلين للرجوع الآمن
ok("/shops?q=«مطعم» يرجّع الاتنين", sorted(sh("مطعم")) == sorted([shop, shop2]))

# ---- 9) ما اتسرّبش أي رقم تواصل في أي قسم جديد
blob = json.dumps([S(q, R3) for q in ("قطب", "معمل", "النور", "مطعم")], ensure_ascii=False)
ok("no phone/whatsapp leaks in the new sections", not any(p in blob for p in ("0473111222", "0473222333", "0473999888")) and '"phone"' not in blob and '"whatsapp"' not in blob)

# ---- 10) «صيدلية النور» / «معمل النور»: النوع في الأول أو الآخر بيحصر القسم (مش بحث في كل حاجة)
# «النور» موجود في اسم صيدلية + اسم معمل + عيادة دكتور؛ فالنتيجة الصح قسم واحد بس.
r = S("صيدلية النور", R3)
ok("«صيدلية النور» -> pharmacies only", [x["name_ar"] for x in r["pharmacies"]] == ["صيدلية النور"] and not r["labs"] and not r["doctors"] and not r["shop_items"] and not r["listings"] and not r["medicines"])
r = S("النور صيدلية", R3)
ok("«النور صيدلية» (النوع في الآخر) -> pharmacies only", [x["name_ar"] for x in r["pharmacies"]] == ["صيدلية النور"] and not r["labs"] and not r["doctors"])
r = S("معمل النور", R3)
ok("«معمل النور» -> labs only", [x["id"] for x in r["labs"]] == [lab] and not r["pharmacies"] and not r["doctors"] and not r["shop_items"])
r = S("دكتور النور", R3)
ok("«دكتور النور» -> doctors only (clinic name matches)", [x["id"] for x in r["doctors"]] == [doc] and not r["pharmacies"] and not r["labs"])
ok("«النور» لوحدها (بلا نوع) -> كل الأقسام المطابقة", S("النور", R3)["pharmacies"] and S("النور", R3)["labs"] and S("النور", R3)["doctors"])
ok("النوع في النص بيفضل كلمة عادية، ومش بيحصر", split_query("ابو سوق الخير") == (["ابو", "سوق", "الخير"], set()) and norm_search("ابو سوق الخير") == "ابو سوق الخير")
ok("استعلام كله أنواع: بلا كلمات والنوع كله", split_query("دكتور") == ([], {"دكتور"}) and split_query("مطعم محل") == ([], {"مطعم", "محل"}))

# ---- 10ب) كلمة نوع في طرف اسم محل حقيقي ما تخفّيش المحل (الرجوع الآمن في gsearch.search)
r = S("سوق الخضار", R3)
ok("«سوق الخضار» (محل اسمه كده) -> أصنافه ظاهرة", [x["id"] for x in r["shop_items"]] == [item3] and not r["listings"])
r = S("دكتور شاورما", R3)
ok("«دكتور شاورما» (مطعم) -> أصنافه ظاهرة", [x["id"] for x in r["shop_items"]] == [item4] and not r["doctors"])
r = S("صيدلية النور", R3)
ok("«صيدلية النور» لسه حصر صيدليات بعد الرجوع الآمن",
   [x["name_ar"] for x in r["pharmacies"]] == ["صيدلية النور"] and not r["shop_items"] and not r["doctors"] and not r["labs"])

# ---- 11) المطابقة في SQL قبل أي حد: الصف رقم ٦٠٠+ لازم يظهر
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
for i in range(650):
    c.execute("INSERT INTO doctors(name_ar,name_norm,specialty_id,region_id,clinic_name,address,schedule,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,1,?,?)",
              ("أ حشو %04d" % i, norm_ar("أ حشو %04d" % i), sp, region, "ع", "x", "-", "0", now, now))
    c.execute("INSERT INTO labs(name_ar,name_norm,region_id,address,hours,tests,home_visit,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,0,?,1,?,?)",
              ("أ معمل حشو %04d" % i, norm_ar("أ معمل حشو %04d" % i), region, "x", "-", "-", "0", now, now))
late_doc = c.execute("INSERT INTO doctors(name_ar,name_norm,specialty_id,region_id,clinic_name,address,schedule,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,?,?,1,?,?)",
                     ("يوسف الاخير", norm_ar("يوسف الاخير"), sp, region, "ع", "x", "-", "0", now, now)).lastrowid
late_lab = c.execute("INSERT INTO labs(name_ar,name_norm,region_id,address,hours,tests,home_visit,phone,is_published,created_at,updated_at) VALUES(?,?,?,?,?,?,0,?,1,?,?)",
                     ("يوسف للتحاليل الاخير", norm_ar("يوسف للتحاليل الاخير"), region, "x", "-", "-", "0", now, now)).lastrowid
for i in range(650):
    c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
              (owner, ttype, "أ محل حشو %04d" % i, norm_ar("أ محل حشو %04d" % i), "x", "0", region, now, now))
late_shop = c.execute("INSERT INTO shops(owner_id,type_id,name_ar,name_norm,address,phone,region_id,status,is_open,created_at,updated_at) VALUES(?,?,?,?,?,?,?,'approved',1,?,?)",
                      (owner, ttype, "ياسمين الاخير", "ياسمين الاخير", "x", "0", region, now, now)).lastrowid
c.commit(); c.close()
ok("doctor #651 (after 650 fillers) is still found", [d["id"] for d in S("الاخير", R3 + "&limit=5")["doctors"]] == [late_doc])
ok("lab #651 is still found", late_lab in [x["id"] for x in S("للتحاليل الاخير", R3)["labs"]])
ok("/shops?q finds shop #651 before the 60 cap", [x["id"] for x in call("GET", "/shops?q=" + urllib.parse.quote("ياسمين") + R3)[1]["items"]] == [late_shop])
ok("/shops without q is still capped at 60", len(call("GET", "/shops?" + R3[1:])[1]["items"]) == 60)

# ---- 12) المنتجات بتتطبع زي باقي الأقسام («احمد» تلاقي «أحمد»)، والمطابقة قبل الحد
c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
c.execute("INSERT OR REPLACE INTO settings(key,value) VALUES('products_enabled','1')")
for i in range(1100):
    c.execute("INSERT INTO product_offers(provider_id,category_id,title,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,?,?,1,'approved',?,?,?)", (u1, cid, "فيتامين %d" % i, 10, now, now, now))
pid = c.execute("INSERT INTO product_offers(provider_id,category_id,title,brand,price,available,status,created_at,updated_at,confirmed_at) VALUES(?,?,?,?,?,1,'approved',?,?,?)",
                (u1, cid, "كريم أحمد للبشرة", "x", 50, now, now, now - 3600)).lastrowid
c.commit(); c.close()
ok("«احمد» finds the product «أحمد» (normalized, past 1000 newer rows)", [x["id"] for x in S("احمد", R3)["products"]] == [pid])
ok("«احمد» also still finds the doctor", [x["id"] for x in S("احمد", R3)["doctors"]][:1] == [doc])
ok("«صيدلية النور» doesn't search products", S("صيدلية النور", R3)["products"] == [])

# ---- 13) /api/doctors: سقف على الرد + مؤشر إن فيه أكتر (650+ حشو منشور في المنطقة)
def _raw(p):
    r = urllib.request.urlopen(B + "/api" + p); return json.loads(r.read()), r.headers
d1, h1 = _raw("/doctors?region_id=%d" % region)
ok("/api/doctors default cap 100 + total + has-more", len(d1) == 100 and int(h1["X-Total-Count"]) >= 652 and h1["X-Has-More"] == "1")
d2, h2 = _raw("/doctors?region_id=%d&limit=200&offset=%d" % (region, int(h1["X-Total-Count"]) - 3))
ok("/api/doctors last page: no more, offset works", len(d2) == 3 and h2["X-Has-More"] == "0")
d3, h3 = _raw("/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote("دكتور")))
ok("bare «دكتور» on /api/doctors is capped too (still lists doctors)", len(d3) == 100 and h3["X-Has-More"] == "1")
d4, h4 = _raw("/doctors?region_id=%d&q=%s" % (region, urllib.parse.quote("قطب")))
ok("small result: no cap effect", len(d4) == 1 and h4["X-Has-More"] == "0")

print("ALL PASSED")
_srv.shutdown(); _srv.server_close()
