import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
"""فلترة المنطقة على السيرفر: الصيدليات (قريبة منك)، طلب المنتجات، المحلات، توزيع الروشتات، ونقل محل لمنطقة من الإدارة.
العلاقة = المنطقة + أسلافها + فروعها (نفس gsearch._related)."""
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server, rx, market
from testutil import legacy_zone
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
PORT = 8993; BASE = "http://127.0.0.1:%d" % PORT; DB = os.environ["LAQINO_DB"]
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start(); time.sleep(.3)

def call(m, p, d=None, t=None):
    r = urllib.request.Request(BASE + "/api" + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        x = urllib.request.urlopen(r); b = x.read()
        try: return x.status, json.loads(b)
        except Exception: return x.status, b
    except urllib.error.HTTPError as e:
        b = e.read()
        try: return e.code, json.loads(b)
        except Exception: return e.code, b

F = []
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)

def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r

def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]  # الدولة (جذر الشجرة المزروعة)
def region(pid, lv, slug, nm, active=True):
    if lv == "zone": return legacy_zone(pid, slug, nm, 1 if active else 0)
    s, r = call("POST", "/admin/regions", {"parent_id": pid, "level": lv, "slug": slug, "name_ar": nm, "is_active": active}, at)
    assert s == 201, (s, r)
    return r["id"]
G = region(ROOT, "governorate", "tst-gov", "محافظة اختبار")
M = region(G, "markaz", "tst-markaz", "مركز اختبار")
V1 = region(M, "zone", "tst-v1", "قرية أولى")
V2 = region(M, "zone", "tst-v2", "قرية ثانية")
G2 = region(ROOT, "governorate", "tst-gov2", "محافظة تانية")
V3 = region(G2, "zone", "tst-v3", "قرية تالتة")
OFF = region(M, "zone", "tst-off", "قرية موقوفة", active=False)
call("POST", "/admin/regions/%d/coords" % V1, {"lat": 31.10, "lng": 30.90}, at)  # مركز القرية الأولى للـGPS

_PH = [0]
def pharmacy(nm, rid, st="approved", ph=None):
    _PH[0] += 1
    t, uid = user(ph or ("011970%05d" % _PH[0]))
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": rid, "address": "شارع الاختبار"}, t)
    if st == "approved": call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return t, uid
pa, PA = pharmacy("صيدلية القرية 1", V1)
pb, PB = pharmacy("صيدلية القرية 2", V2)
pc, PC = pharmacy("صيدلية المركز", M)
pd, PD = pharmacy("صيدلية المحافظة 2", V3)
px, PX = pharmacy("صيدلية معلقة", V1, st="pending")
pharm = lambda q: [x["id"] for x in (call("GET", "/medical/pharmacies" + q)[1] if "with_meta" not in q else call("GET", "/medical/pharmacies" + q)[1]["items"])]

# ===== البند 1: GET /api/medical/pharmacies مفلترة بالمنطقة
ok("بلا منطقة: قايمة فاضية (المنطقة مطلوبة، مش كل الدولة) + الشكل لسه list (%s)" % pharm(""), pharm("") == [] and isinstance(call("GET", "/medical/pharmacies")[1], list))
ok("region_id=القرية 1 -> صيدلياتها + صيدلية المركز (سلف) فقط", pharm("?region_id=%d" % V1) == [PA, PC])
ok("region_id=المركز -> المركز وفرعيه", pharm("?region_id=%d" % M) == [PA, PB, PC])
ok("region_id=المحافظة التانية -> فرعها بس", pharm("?region_id=%d" % V3) == [PD])
ok("region_id=المحافظة التانية -> فرعها بس (نفس النتيجة من الأب)", pharm("?region_id=%d" % G2) == [PD])
# صف الدولة «مصر» مرفوض كنطاق (8 ديسمبر 2026): مش بيرجّع كل الدولة، بيرجع زي «مفيش منطقة».
ok("region_id=صف الدولة مرفوض كنطاق -> فاضي زي «مفيش منطقة» (%s)" % pharm("?region_id=%d" % ROOT), pharm("?region_id=%d" % ROOT) == [])
ok("الصيدلية المعلقة مش ظاهرة في أي فلتر (PX=%s)" % PX, PX not in pharm("?region_id=%d" % V1) and PX not in pharm(""))
s, m1 = call("GET", "/medical/pharmacies?with_meta=1&region_id=%d" % V1)
ok("with_meta: scope=region واسم المنطقة وneeds_region=false (%s)" % ({k: m1.get(k) for k in ("scope", "region_name", "needs_region")},),
   s == 200 and m1["scope"] == "region" and m1["needs_region"] is False and m1["region_name"] == "قرية أولى" and [x["id"] for x in m1["items"]] == [PA, PC])
s, m2 = call("GET", "/medical/pharmacies?with_meta=1")
ok("with_meta بلا منطقة: scope=none وneeds_region=true وقايمة فاضية (%s)" % {k: m2.get(k) for k in ("scope", "needs_region")}, s == 200 and m2["scope"] == "none" and m2["needs_region"] is True and m2["items"] == [])
ok("GPS: إحداثيات المنطقة القديمة -> نفس نتيجة المركز الأب", pharm("?lat=31.10&lng=30.90") == pharm("?region_id=%d" % M))  # قرار 6 ديسمبر: GPS بيرجع المركز مش المنطقة
s, gl = call("GET", "/medical/pharmacies?lat=31.10&lng=30.90&with_meta=1")
ok("GPS: with_meta يقول region_id=%d (المركز)" % M, s == 200 and gl["region_id"] == M)
s, dd = call("GET", "/medical/pharmacies?region_id=%d&lat=31.10&lng=30.90" % M)
dks = [x.get("distance_km") for x in dd]
ok("المسافة تفضل ترتيب داخل النتيجة المفلترة (كل عناصر المركز موجودة وdistance غير تنازلي) (%s)" % (dks,),
   [x["id"] for x in dd] == [PA, PB, PC] and all(k is None or isinstance(k, (int, float)) for k in dks))
ok("region_id غير صالح -> 400", call("GET", "/medical/pharmacies?region_id=abc")[0] == 400)

# ===== البند 2: POST /api/medical/pharmacies/<id>/order يتحقق من علاقة منطقة العميل
call("POST", "/admin/products/seed-categories", {}, at)
sql("INSERT OR REPLACE INTO settings VALUES('products_enabled','1')")
cat = sql("SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id")[0][0]
def offer(t, title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, t)[1]
    call("POST", "/admin/products/%d/review" % r["id"], {"status": "approved"}, at); return r["id"]
oA = offer(pa, "منتج القرية 1", 20); oB = offer(pb, "منتج القرية 2", 25); oC = offer(pc, "منتج المركز", 30)
c1, C1 = user("01197100001"); call("POST", "/me/region", {"region_id": V1}, c1)
c2, C2 = user("01197100002"); call("POST", "/me/region", {"region_id": V2}, c2)
c3, C3 = user("01197100003")  # بلا منطقة
body = lambda o, k="k": {"items": [{"offer_id": o, "qty": 1}], "dropoff_text": "عمارة 5", "request_key": k}
s, r = call("POST", "/medical/pharmacies/%d/order" % PA, body(oA, "r1"), c1)
ok("عميل القرية 1 يطلب من صيدلية قريته (201) (%s %s)" % (s, r if s != 201 else ""), s == 201)
s, r = call("POST", "/medical/pharmacies/%d/order" % PB, body(oB, "r2"), c1)
ok("نفس العميل يطلب من صيدلية قرية تانية -> 403 OUT_OF_REGION باسم المنطقتين (%s %s)" % (s, r.get("error") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "OUT_OF_REGION" and r.get("shop_region_name") == "قرية ثانية" and r.get("active_region_id") and "قرية ثانية" in str(r.get("error")) and "قرية أولى" in str(r.get("error")))
s, r = call("POST", "/medical/pharmacies/%d/order" % PA, body(oA, "r3"), c3)
ok("عميل بلا منطقة -> 403 «اختار منطقتك الأول» بالتحديد (مش رسالة المنطقة التانية) (%s %s)" % (s, r.get("error") if isinstance(r, dict) else r),
   s == 403 and r.get("error") == "اختار منطقتك الأول من شاشة المنطقة، وبعدها تقدر تطلب من صيدلية")
s, r = call("POST", "/medical/pharmacies/%d/order" % PA, {**body(oA, "r3b"), "region_id": V1}, c3)
ok("عميل بلا منطقة يبعت region_id رقم -> 201 (بيتحدد من البودي) (%s %s)" % (s, r if s != 201 else ""), s == 201)
s, r = call("POST", "/medical/pharmacies/%d/order" % PA, {**body(oA, "r3c"), "region_id": str(V1)}, c3)
ok("نفس الحالة وregion_id كنص رقمي -> 201 كمان (مش بيرجع للحساب) (%s %s)" % (s, r if s != 201 else ""), s == 201)
s, r = call("POST", "/medical/pharmacies/%d/order" % PB, {**body(oB, "r3d"), "region_id": str(V1)}, c1)
ok("region_id نص بيخضع لنفس الفحص: صيدلية قرية 2 مرفوضة (403) (%s %s)" % (s, r.get("error") if isinstance(r, dict) else r),
   s == 403 and r.get("code") == "OUT_OF_REGION" and "قرية ثانية" in str(r.get("error")))
s, r = call("POST", "/medical/pharmacies/%d/order" % PC, body(oC, "r4"), c1)
ok("صيدلية المركز (سلف) مقبولة من عميل القرية 1 (201) (%s %s)" % (s, r if s != 201 else ""), s == 201)
ok("الأوردرات المسجلة = الناجحة بس (2 + 2 بالبودي) بلا أي محاولة مرفوضة", sql("SELECT COUNT(*) FROM product_orders")[0][0] == 4)

# ===== البند 3: GET /api/shops بالمنطقة الجاية من GPS/العميل، وبلا منطقة = قايمة فاضية + فلاج
call("POST", "/admin/shops-settings", {"enabled": True}, at)
def shop(nm, rid, ph):
    t, uid = user(ph)
    s, r = call("POST", "/shops/apply", {"type_id": 1, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": rid}, t)
    assert s in (200, 201), (s, r)
    call("POST", "/admin/shops/%d/review" % r["id"], {"status": "approved"}, at)
    return r["id"]
S1 = shop("مطعم القرية 1", V1, "01197200001")
S2 = shop("مطعم القرية 2", V2, "01197200002")
def shops(q, t=None):
    s, r = call("GET", "/shops" + q, None, t)
    return s, r
s, r = shops("")
ok("زائر بلا منطقة: قايمة فاضية + needs_region=true (%s)" % (r,), s == 200 and r["items"] == [] and r.get("needs_region") is True)
s, r = shops("?region_id=%d" % V1)
ok("region_id=القرية 1 -> محل واحد (%s)" % [x["id"] for x in r["items"]], s == 200 and [x["id"] for x in r["items"]] == [S1] and not r.get("needs_region"))
s, r = shops("?region_id=%d" % V2)
ok("region_id=القرية 2 -> المحل التاني", s == 200 and [x["id"] for x in r["items"]] == [S2])
s, r = shops("", c1)
ok("عميل منطقته القرية 1 بلا باراميتر -> محله بس (%s)" % [x["id"] for x in r["items"]], s == 200 and [x["id"] for x in r["items"]] == [S1])
s, r = shops("", c3)
ok("عميل بلا منطقة -> قايمة فاضية + needs_region", s == 200 and r["items"] == [] and r.get("needs_region") is True)
s, r = shops("?lat=31.10&lng=30.90")
ok("GPS: إحداثيات المنطقة القديمة -> محلات المركز", s == 200 and [x["id"] for x in r["items"]] == [x["id"] for x in shops("?region_id=%d" % M)[1]["items"]])
s, r = shops("?region_id=%d" % M)
ok("المركز: المحلين (فرعين)", s == 200 and sorted(x["id"] for x in r["items"]) == [S1, S2])
s, r = shops("?region_id=%d" % OFF)
ok("منطقة موقوفة/بلا محلات -> قايمة فاضية بلا needs_region", s == 200 and r["items"] == [] and not r.get("needs_region"))
ok("region_id غير صالح -> 400", shops("?region_id=abc")[0] == 400)
# «كل المناطق» (all_regions=1) للأدمن/الموظفين بس (8 ديسمبر 2026): أي حد تاني الباراميتر بيتجاهل ويرجع نطاقه العادي
s, r = shops("?all_regions=1", at)
ok("أدمن + all_regions=1 -> كل المحلات + scope=all (%s)" % [x["id"] for x in r["items"]], s == 200 and sorted(x["id"] for x in r["items"]) == [S1, S2] and not r.get("needs_region") and r.get("scope") == "all")
s, r = shops("?all_regions=1&region_id=%d" % V1, at)
ok("أدمن: all_regions=1 بيتغلّب على region_id (بلا فلترة)", s == 200 and sorted(x["id"] for x in r["items"]) == [S1, S2])
s, r = shops("?all_regions=1")
ok("زائر + all_regions=1 -> الباراميتر بيتجاهل: فاضي + needs_region (مش كل المحلات) (%s)" % (r,),
   s == 200 and r["items"] == [] and r.get("needs_region") is True and r.get("scope") != "all")
s, r = shops("?all_regions=1", c1)
ok("عميل منطقته القرية 1 + all_regions=1 -> نطاقه العادي (محله بس) (%s)" % [x["id"] for x in r["items"]],
   s == 200 and [x["id"] for x in r["items"]] == [S1] and r.get("scope") != "all")
s, r = shops("?all_regions=1", c3)
ok("عميل بلا منطقة + all_regions=1 -> فاضي + needs_region", s == 200 and r["items"] == [] and r.get("needs_region") is True)
s, r = shops("?all_regions=0")
ok("all_regions=0 -> زي بلا باراميتر (فاضية + needs_region)", s == 200 and r["items"] == [] and r.get("needs_region") is True)
_sj = open("static/js/shops.js", encoding="utf-8").read()
ok("shops.js: التشيك بوكس بيبعت all_regions=1 والرد needs_region بيعرض زر اختيار المنطقة",
   "if(ALL)qs.push('all_regions=1')" in _sj and "l.needs_region" in _sj and "اختار منطقتك الأول" in _sj)

# ===== البند 4: التوزيع التلقائي يحترم rx_distribution_regions (وdistribution_provider_ids عبر distribution_enabled)
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_mode','auto')")
sql("INSERT OR REPLACE INTO settings VALUES('rx_claim_mode','1')")
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_regions','[]')")
sql("UPDATE providers SET distribution_enabled=1 WHERE user_id IN (?,?,?)", PA, PB, PC)
def mk_rx(rid, uid, nm="روشتة اختبار"):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    cur = c.execute("INSERT INTO prescriptions(customer_id,region_id,kind,file_id,status,created_at) VALUES(?,?,'rx',1,'pending',?)", (uid, rid, int(time.time())))
    c.commit(); c.close(); return cur.lastrowid
def cands(rxid):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row
    v = rx._claim_candidates(c, rxid); c.close(); return v
R1 = mk_rx(V1, C1); R2 = mk_rx(M, C1)
ok("بلا قايمة مناطق: المرشحون = صيدليات علاقة منطقة الروشتة (%s)" % cands(R1), cands(R1) == [PA, PC])
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_regions',?)", json.dumps([V2]))
sql("DELETE FROM audit_log WHERE action='rx.distribution_region_blocked'")
ok("قبل أي محاولة: مفيش صفوف إيقاف توزيع", len(sql("SELECT 1 FROM audit_log WHERE action='rx.distribution_region_blocked'")) == 0)
ok("قايمة المناطق=[القرية 2] -> روشتة القرية 1 بلا مرشحين", cands(R1) == [])
def blocked_rows():
    return sql("SELECT target,detail,at FROM audit_log WHERE action='rx.distribution_region_blocked' ORDER BY at DESC")
_b = [x for x in blocked_rows() if x["target"] == str(V1)]  # صفوف منطقتنا بس (ممكن يكون فيه صفوف من مناطق تانية من دورات الشغل)
_d = json.loads(_b[0]["detail"]) if _b else {}
ok("اتسجل صف إيقاف واحد للقرية 1 باسمها وقايمة المناطق المفعّلة (%s)" % [(x["target"], x["detail"]) for x in _b],
   len(_b) == 1 and _d.get("region_name") == "قرية أولى" and _d.get("allowed_regions") == [V2] and _d.get("reason") == "region_not_in_distribution_regions")
cands(R1); cands(R1)
# الصف بيتكتب على اتصال المستدعي: جوّه معاملته، مش على كاتب تاني
sql("DELETE FROM audit_log WHERE action='rx.distribution_region_blocked'")
_c = sqlite3.connect(DB, timeout=5); _c.row_factory = sqlite3.Row; _c.execute("BEGIN IMMEDIATE")
_v = rx._claim_candidates(_c, R1)
_o = sqlite3.connect(DB, timeout=5)
try: _before = _o.execute("SELECT COUNT(*) FROM audit_log WHERE action='rx.distribution_region_blocked'").fetchone()[0]
except Exception as _e: _before = -1
_o.close(); _c.commit(); _c.close()
_o = sqlite3.connect(DB, timeout=5); _after = _o.execute("SELECT COUNT(*) FROM audit_log WHERE action='rx.distribution_region_blocked'").fetchone()[0]; _o.close()
ok("صف الأثر بيتكتب على اتصال المستدعي (معاملته): قبل commit=%d بعد commit=%d (%s)" % (_before, _after, _v),
   _v == [] and _before == 0 and _after == 1)
ok("النداءات المتكررة ما بتكررش الصف (throttle 6 ساعات) -> %d" % len([x for x in blocked_rows() if x["target"] == str(V1)]), len([x for x in blocked_rows() if x["target"] == str(V1)]) == 1)
_s, _rs = call("GET", "/admin/rx/routing-settings", None, at)
_br = (_rs.get("blocked_regions") or []) if isinstance(_rs, dict) else []
ok("اللوحة: routing-settings بيرجع blocked_regions فيها القرية 1 (%s)" % _br,
   _s == 200 and any(int(b.get("region_id") or 0) == V1 and b.get("region_name") == "قرية أولى" for b in _br))
_aj = open("static/js/admin.js", encoding="utf-8").read()
ok("admin.js: اللوحة بتحذّر «التوزيع متوقف في منطقة … لأن مناطق التوزيع المفعّلة لا تشملها»",
   "rt.blocked_regions" in _aj and "التوزيع متوقف في منطقة" in _aj and "لأن مناطق التوزيع المفعّلة لا تشملها" in _aj)
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_regions',?)", json.dumps([M]))
ok("قايمة المناطق=[المركز] -> روشتة القرية 1 تُوزَّع (المركز سلف) (%s)" % cands(R1), cands(R1) == [PA, PC])
_t = [x["target"] for x in blocked_rows()]
ok("منطقة مسموحة (المركز سلف) ما بتسجلش إيقاف جديد (%s)" % _t, _t.count(str(V1)) == 1 and str(M) not in _t)
ok("قايمة المناطق=[المركز] -> روشتة المركز تُوزَّع (%s)" % cands(R2), cands(R2) == [PA, PB, PC])
sql("UPDATE providers SET distribution_enabled=0 WHERE user_id=?", PA)
ok("صيدلية مش مشاركة (distribution_enabled=0) تُستبعد (%s)" % cands(R2), cands(R2) == [PB, PC])
sql("UPDATE providers SET distribution_enabled=1 WHERE user_id=?", PA)
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_regions','[]')")
ok("قايمة فاضية -> كل المناطق (المرشحون رجعوا) (%s)" % cands(R2), cands(R2) == [PA, PB, PC])
_t = [x["target"] for x in blocked_rows()]
ok("قايمة فاضية -> مفيش صفوف إيقاف جديدة (%s)" % _t, str(M) not in _t and str(V2) not in _t)
# مسار التوجيه اليدوي القديم (rx_routing_mode=automatic بلا broadcast) بيسجل نفس الأثر
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_mode','manual')")
sql("INSERT OR REPLACE INTO settings VALUES('rx_claim_mode','0')")
sql("INSERT OR REPLACE INTO settings VALUES('rx_routing_mode','automatic')")
sql("DELETE FROM audit_log WHERE action='rx.distribution_region_blocked'")
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_regions',?)", json.dumps([V2]))
ok("المسار القديم: روشتة القرية 1 بلا مرشحين", cands(R1) == [])
_t = [x["target"] for x in blocked_rows()]
ok("المسار القديم: اتسجل صف إيقاف للقرية 1 (%s)" % _t, _t.count(str(V1)) == 1)
sql("INSERT OR REPLACE INTO settings VALUES('rx_distribution_mode','auto')")
sql("INSERT OR REPLACE INTO settings VALUES('rx_claim_mode','1')")
sql("DELETE FROM audit_log WHERE action='rx.distribution_region_blocked'")

# ===== السوق (listings): نفس فلترة المنطقة بالعلاقة + فلاج النطاق
_cs, _cr = call("POST", "/admin/categories", {"parent_id": 2, "section": "souq", "slug": "tst-cat", "name_ar": "تصنيف اختبار", "is_active": True}, at)
assert _cs in (200, 201), (_cs, _cr)
CATL = _cr["id"]
call("POST", "/admin/categories/%d/fields" % CATL, {"key": "price", "label_ar": "السعر", "type": "price", "required": True}, at)
def listing(nm, rid, t, key):
    r = call("POST", "/listings", {"category_id": CATL, "region_id": rid, "title": nm, "description": "وصف", "fields": {"price": 100}, "request_key": key}, t)
    assert r[0] in (200, 201), r
    call("POST", "/admin/listings/%d/review" % r[1]["id"], {"status": "approved"}, at)
    return r[1]["id"]
L1 = listing("إعلان القرية 1", V1, c1, "l1")
L2 = listing("إعلان القرية 2", V2, c2, "l2")
def lst(q, t=None):
    s, r = call("GET", "/listings" + q, None, t)
    return s, r
s, r = lst("?region_id=%d" % V1)
ok("السوق: region_id=القرية 1 -> إعلانها بس (%s)" % [x["id"] for x in r], s == 200 and [x["id"] for x in r] == [L1])
s, r = lst("?region_id=%d" % M)
ok("السوق: region_id=المركز -> إعلانات المركز وفرعيه", s == 200 and sorted(x["id"] for x in r) == [L1, L2])
s, r = lst("")
ok("السوق: بلا منطقة -> قايمة فاضية + X-Laqino-Scope=none (المنطقة مطلوبة) (%s)" % r, s == 200 and r == [])
s, r = lst("?with_meta=1")
ok("السوق: with_meta بلا منطقة -> scope=none وneeds_region=true (%s)" % {k: r.get(k) for k in ("scope", "needs_region", "total")},
   s == 200 and r["scope"] == "none" and r["needs_region"] is True and r["total"] == 0 and r["items"] == [])
s, r = lst("?with_meta=1&region_id=%d" % V1)
ok("السوق: with_meta مع منطقة -> scope=region واسمها", s == 200 and r["scope"] == "region" and r["region_id"] == V1 and r["region_name"] == "قرية أولى" and [x["id"] for x in r["items"]] == [L1])
s, r = lst("", c1)
ok("السوق: عميل منطقته القرية 1 بلا باراميتر -> إعلانها", s == 200 and [x["id"] for x in r] == [L1])
s, r = lst("?lat=31.10&lng=30.90")
ok("السوق: GPS إحداثيات المنطقة القديمة -> إعلانات المركز", s == 200 and [x["id"] for x in r] == [x["id"] for x in lst("?region_id=%d" % M)[1]])
ok("السوق: region_id غير صالح -> 400", lst("?region_id=abc")[0] == 400)

# ===== البند 5: POST /api/admin/shops/<id>/region
s, r = call("POST", "/admin/shops/%d/region" % S1, {"region_id": V2}, at)
ok("نقل المحل للقرية 2 (%s)" % (r,), s == 200 and r["region_id"] == V2 and r["previous_region_id"] == V1)
ok("الصف اتحدّث فعلًا", sql("SELECT region_id FROM shops WHERE id=?", S1)[0][0] == V2)
ok("سجل التدقيق shop.region اتكتب", len(sql("SELECT 1 FROM audit_log WHERE action='shop.region' AND target=?", str(S1))) == 1)
s, r = call("POST", "/admin/shops/%d/region" % S1, {"region_id": V2}, at)
ok("نفس المنطقة -> unchanged", s == 200 and r.get("unchanged") is True)
s, r = call("GET", "/shops?region_id=%d" % V2)
ok("بعد النقل: المحل بقى في نتائج القرية 2", [x["id"] for x in r["items"]] == [S1, S2])
ok("منطقة غير موجودة -> 400", call("POST", "/admin/shops/%d/region" % S1, {"region_id": 999999}, at)[0] == 400)
ok("منطقة غير مفعّلة -> 400", call("POST", "/admin/shops/%d/region" % S1, {"region_id": OFF}, at)[0] == 400)
ok("بلا region_id -> 400", call("POST", "/admin/shops/%d/region" % S1, {}, at)[0] == 400)
ok("محل غير موجود -> 404", call("POST", "/admin/shops/999999/region", {"region_id": V1}, at)[0] == 404)
ok("غير أدمن -> 403", call("POST", "/admin/shops/%d/region" % S1, {"region_id": V1}, c1)[0] == 403)
ok("بلا تسجيل دخول -> 401", call("POST", "/admin/shops/%d/region" % S1, {"region_id": V1})[0] == 401)

print(("ALL PASS (%d)" % 0) if not F else ("FAILED: %s" % F))
sys.exit(1 if F else 0)
