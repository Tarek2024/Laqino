import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)
# قرار 8 ديسمبر 2026 — الحارس على كل مسارات المنطقة:
#  1) الـcheckout بيعيد فحص منطقة السلة مقابل منطقة العميل الحالية (تغيير المنطقة بعد الملء = رفض).
#  2) رسالة CART_SHOP_OUT_OF_REGION بقت تقول اسم منطقة المحل وتقول للعميل إنه يقدر يغيّر منطقته.
#  3) /medical/search و/medical/inquiries بياخدوا نطاقهم من منطقة الطالب مش من region_id اللي بيجي من العميل.
#  4) مسار رد الروشتة /cart/rx-reply: بنقيس سلوكه الفعلي هنا (صيدلية من منطقة تانية) ونسجّله.
import os, sys, json, threading, time, sqlite3, tempfile, urllib.request, urllib.parse, urllib.error
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from http.server import ThreadingHTTPServer
server.init("01000000000", "AdminPass123")
srv = ThreadingHTTPServer(("127.0.0.1", 0), server.H)
threading.Thread(target=srv.serve_forever, daemon=True).start(); time.sleep(.3)
BASE = "http://127.0.0.1:%d/api" % srv.server_address[1]; DB = os.environ["LAQINO_DB"]; F = []
def call(m, p, d=None, t=None, hd=None):
    r = urllib.request.Request(BASE + p, json.dumps(d).encode() if d is not None else None,
                               {"Content-Type": "application/json", **(hd or {}), **({"Authorization": "Bearer " + t} if t else {})}, method=m)
    try:
        with urllib.request.urlopen(r, timeout=8) as x: return x.status, json.loads(x.read() or b"null")
    except urllib.error.HTTPError as e:
        try: return e.code, json.loads(e.read() or b"null")
        except Exception: return e.code, None
def ok(n, c):
    print(("PASS " if c else "FAIL ") + n, flush=True)
    if not c: F.append(n)
def sql(q, *a):
    c = sqlite3.connect(DB); c.row_factory = sqlite3.Row; r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph, rid=None):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    uid = call("GET", "/me", None, t)[1]["id"]
    if rid: call("POST", "/me/region", {"region_id": rid}, t)
    return t, uid

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
ROOT = call("GET", "/regions")[1][0]["id"]
now = int(time.time())
def region(slug, nm, active=1):
    s, r = call("POST", "/admin/regions", {"parent_id": ROOT, "level": "governorate", "slug": slug, "name_ar": nm, "is_active": bool(active)}, at)
    assert s == 201, (s, r); return r["id"]
RA = region("rg-a", "محافظة أ للحراسة")
RB = region("rg-b", "محافظة ب للحراسة")
call("POST", "/admin/shops-settings", {"enabled": True}, at)
call("POST", "/admin/shop-delivery", {"enabled": True}, at)  # المفتاحين مطلوبين مع بعض
call("POST", "/admin/cart/rx", {"enabled": True}, at)

def shop(ph, nm, rid):
    t, uid = user(ph, rid)
    s, r = call("POST", "/shops/apply", {"type_id": 1, "name_ar": nm, "address": "شارع", "phone": "01012345678", "region_id": rid}, t)
    assert s in (200, 201), (s, r)
    sid = r["id"]
    call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at)
    call("POST", "/owner/shops/%d/open" % sid, {}, t)
    item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]
    return {"t": t, "sid": sid, "item": item}

def pharm(ph, nm, rid):
    t, uid = user(ph, rid)
    sql("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.0,31.0)", uid, nm, "pharmacy", rid, "شارع " + nm, now)
    return {"t": t, "uid": uid, "name": nm}

SA = shop("01199000101", "محل أ", RA)
PB = pharm("01199000102", "صيدلية ب", RB)     # صيدلية برّه منطقة العميل
PA = pharm("01199000103", "صيدلية أ", RA)

cust, cuid = user("01199000201", RA)
def addshop(sid, item, tok): return call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, tok)

# ---- 1) محل في منطقة تانية: الرسالة فيها اسم المنطقة + إمكانية تغييرها
ok("محل أ في نفس المنطقة: الإضافة تعدي", addshop(SA["sid"], SA["item"], cust)[0] == 200)
SB = shop("01199000104", "محل ب", RB)
s, r = addshop(SB["sid"], SB["item"], cust)
ok("محل في منطقة تانية: 403 CART_SHOP_OUT_OF_REGION (%s %s)" % (s, (r or {}).get("code")), s == 403 and (r or {}).get("code") == "CART_SHOP_OUT_OF_REGION")
ok("الرد فيه shop_region_id لمنطقة المحل", (r or {}).get("shop_region_id") == RB)
ok("الرد فيه shop_region_name", bool((r or {}).get("shop_region_name")))
ok("الرسالة تقول للعميل يغيّر منطقته من حسابه", "حسابك" in ((r or {}).get("error") or "") and (r or {}).get("can_change_region") is True)

# ---- 2) تغيير المنطقة بعد ملء السلة: الـcheckout يرفض
ok("السلة فيها صنف من RA", call("GET", "/cart", None, cust)[1]["items_total"] == 20)
ok("العميل غيّر منطقته لـRB", call("POST", "/me/region", {"region_id": RB}, cust)[0] == 200)
s, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5", "request_key": "rg-1"}, cust)
ok("checkout بعد تغيير المنطقة: 409 CART_OLD_REGION (%s %s)" % (s, (r or {}).get("code")), s == 409 and (r or {}).get("code") == "CART_OLD_REGION")
ok("ومفيش طلب اتعمل", sql("SELECT COUNT(*) FROM cart_orders")[0][0] == 0)
ok("والسلة متفضّتش", call("GET", "/cart", None, cust)[1]["items_total"] == 20)
call("POST", "/me/region", {"region_id": RA}, cust)
s, r = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5", "request_key": "rg-2"}, cust)
ok("رجّع منطقته: الطلب اتعمل على منطقته (%s)" % s, s == 201 and sql("SELECT region_id FROM cart_orders WHERE id=?", r["id"])[0][0] == RA)
call("POST", "/cart/orders/%d/cancel" % r["id"], {}, cust)

# ---- 3) /medical/search: region_id من العميل بيتجاهل
sql("INSERT INTO provider_stock(provider_id,name_norm,medicine_name,available,price,confirmed_at) VALUES(?,?,?,1,50,?)", PB["uid"], "بانادول", "بانادول", now)
sql("INSERT INTO provider_stock(provider_id,name_norm,medicine_name,available,price,confirmed_at) VALUES(?,?,?,1,60,?)", PA["uid"], "بانادول", "بانادول", now)
s, rows = call("GET", "/medical/search?q=" + urllib.parse.quote("بانادول") + "&region_id=%d" % RB, None, cust)
ok("بحث طبي بـregion_id لمنطقة تانية: 200 ومفيش صيدلية من RB (%s)" % s, s == 200 and all(x.get("pharmacy") != "صيدلية ب" for x in rows))
ok("وصيدلية منطقته ظاهرة", any(x.get("pharmacy") == "صيدلية أ" for x in rows))
s, rows = call("GET", "/medical/search?q=" + urllib.parse.quote("بانادول") + "&region_id=%d" % ROOT, None, cust)
ok("region_id=صف الدولة: مش بيفتح مصر كلها (%s)" % s, s in (200, 403) and not any(x.get("pharmacy") == "صيدلية ب" for x in (rows or [])))
tZ = user("01199000202")[0]
s, rows = call("GET", "/medical/search?q=" + urllib.parse.quote("بانادول"), None, tZ)
ok("حساب بلا منطقة: 403 REGION_REQUIRED (%s %s)" % (s, (rows or {}).get("code") if isinstance(rows, dict) else rows), s == 403 and isinstance(rows, dict) and rows.get("code") == "REGION_REQUIRED")

# ---- 4) /medical/inquiries: الاستعلام بيتسجل على منطقة الحساب مش اللي في الجسم
s, r = call("POST", "/medical/inquiries", {"medicine_name": "بانادول", "region_id": RB}, cust)
ok("استعلام بـregion_id لمنطقة تانية: 201 (%s)" % s, s == 201)
ok("الاستعلام اتسجل على منطقة العميل RA", sql("SELECT region_id FROM medicine_inquiries WHERE id=?", r["id"])[0][0] == RA)

# ---- 5) مسار رد الروشتة: قياس السلوك الفعلي (صيدلية من منطقة تانية)
sql("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'x','forwarded',?,'rx')", cuid, RA, now)
RX = sql("SELECT MAX(id) FROM prescriptions")[0][0]
sql("INSERT OR REPLACE INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,NULL,?)", RX, PB["uid"], "available", 40, now)
sql("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", RX, PB["uid"])
sql("INSERT OR REPLACE INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,1,'بانادول',1,40,1)", RX, PB["uid"])
s, r = call("POST", "/cart/rx-reply", {"prescription_id": RX, "provider_id": PB["uid"]}, cust)
# نتيجة القياس قبل الإصلاح: 200 (الرد اتدخل السلة من صيدلية في منطقة تانية) — الحارس ما كانش على المسار ده.
ok("رد صيدلية من منطقة تانية: 403 CART_SHOP_OUT_OF_REGION (%s %s)" % (s, (r or {}).get("code")), s == 403 and (r or {}).get("code") == "CART_SHOP_OUT_OF_REGION")
ok("ومفيش محطة روشتة اتضافت للسلة", sql("SELECT COUNT(*) FROM cart_rx_items")[0][0] == 0)

# ---- 6) الطلب من محل واحد (POST /shops/<id>/order): بقى عليه نفس الحارس
s, r = call("POST", "/shops/%d/order" % SB["sid"], {"items": [{"item_id": SB["item"], "qty": 1}], "dropoff_text": "بيت العميل"}, cust)
ok("طلب من محل في منطقة تانية: 403 OUT_OF_REGION (%s %s)" % (s, (r or {}).get("code")), s == 403 and (r or {}).get("code") == "OUT_OF_REGION")
ok("الرد فيه اسم منطقتين وids (عقد موحّد)", (r or {}).get("shop_region_id") == RB and (r or {}).get("active_region_id") == RA and "حوّل منطقتك" in ((r or {}).get("error") or ""))
ok("ومفيش طلب اتعمل", sql("SELECT COUNT(*) FROM delivery_orders WHERE region_id=?", RB)[0][0] == 0)
s, r = call("POST", "/shops/%d/order" % SA["sid"], {"items": [{"item_id": SA["item"], "qty": 1}], "dropoff_text": "بيت العميل"}, cust)
ok("طلب من محل في منطقته: 201 (%s)" % s, s == 201)

print(("ALL REGION GUARD TESTS PASSED" if not F else "FAILS: %r" % (F,)))
sys.exit(1 if F else 0)
