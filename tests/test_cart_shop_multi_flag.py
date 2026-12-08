import os as _o, sys as _s; _R = _o.path.dirname(_o.path.dirname(_o.path.abspath(__file__))); _s.path.insert(0, _R); _o.chdir(_R)  # tests/: root on sys.path, cwd=root
"""flag multi في قايمة محطات المحل (GET /api/cart/shop/<order>/stops): كان بيعدّ محطات المحل بس،
فالطلب المختلط (محل + صيدلية) كان بيقول للمحل إنه لوحده. بعد التعديل بيعدّ cart_rx_stops كمان
بنفس صيغة قايمة الصيدلية (cart_rx.py). عرض فقط: مفيش تغيير في أي سلوك أو أي مفتاح تاني في الرد."""
import os, json, threading, urllib.request, urllib.error, tempfile, time, sqlite3
os.environ["LAQINO_DB"] = tempfile.mktemp(suffix=".db"); os.environ["LAQINO_UPLOADS"] = tempfile.mkdtemp(); os.environ["LAQINO_WA_VERIFY"] = "0"
import server
from testutil import apply_docs, seed_zones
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
def sql(q, *a):
    c = sqlite3.connect(DB); r = c.execute(q, a).fetchall(); c.commit(); c.close(); return r
def user(ph):
    call("POST", "/register", {"phone": ph, "name": "u" + ph[-3:], "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]
_base_user = user  # قرار المالك 8 ديسمبر 2026: الطلب/السلة لازم يكونوا في منطقة العميل — كل حساب اختبار بياخد منطقة مركز الرياض زي التطبيق عند التسجيل
def user(*a, **kw):
    _r = _base_user(*a, **kw)
    call("POST", "/me/region", {"region_id": 3}, _r[0] if isinstance(_r, tuple) else _r)
    return _r

at = call("POST", "/login", {"phone": "01000000000", "password": "AdminPass123"})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}; Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at); call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
ok("تشغيل السلة وردود الروشتات", call("POST", "/admin/cart", {"enabled": True}, at)[0] == 200 and call("POST", "/admin/cart/rx", {"enabled": True}, at)[0] == 200)
ok("تشغيل المحلات", call("POST", "/admin/shops-settings", {"enabled": True}, at)[0] == 200)

# محل معتمد ومفتوح + صنف
st, suid = user("01092000001")
sid = call("POST", "/shops/apply", {"type_id": 1, "name_ar": "مطعم الفلاج", "address": "شارع النصر", "phone": "01012345678", "region_id": Z2}, st)[1]["id"]
call("POST", "/admin/shops/%d/review" % sid, {"status": "approved"}, at); call("POST", "/owner/shops/%d/open" % sid, {}, st)
item = call("POST", "/owner/shops/%d/items" % sid, {"name_ar": "صنف الفلاج", "price": 20}, st)[1]["id"]

# صيدلية معتمدة + روشتة بترد عليها
pt, puid = user("01092000002")
sql("INSERT INTO providers(user_id,name_ar,kind,region_id,address,status,created_at,lat,lng) VALUES(?,?,?,?,?,'approved',?,30.0,31.0)", puid, "صيدلية الفلاج", "pharmacy", Z2, "شارع الفلاج", int(time.time()))
ct, cuid = user("01092000003")
sql("INSERT INTO prescriptions(customer_id,region_id,file_id,note,status,created_at,kind) VALUES(?,?,NULL,'x','forwarded',?,'rx')", cuid, Z2, int(time.time()))
rid = sql("SELECT MAX(id) FROM prescriptions")[0][0]
sql("INSERT OR REPLACE INTO prescription_responses(prescription_id,provider_id,status,price,note,updated_at) VALUES(?,?,?,?,NULL,?)", rid, puid, "available", 30.0, int(time.time()))
sql("UPDATE prescription_responses SET review='approved' WHERE prescription_id=? AND provider_id=?", rid, puid)
sql("INSERT OR REPLACE INTO rx_quote_items(prescription_id,provider_id,line_no,name,qty,unit_price,available) VALUES(?,?,1,'بنادول',2,15.0,1)", rid, puid)
add_item = lambda: call("POST", "/cart/items", {"shop_id": sid, "item_id": item, "qty": 1}, ct)
ADD_RX = lambda: call("POST", "/cart/rx-reply", {"prescription_id": rid, "provider_id": puid}, ct)
shop_stops = lambda oid: call("GET", "/cart/shop/%d/stops" % sid, None, st)[1]
SHOP_KEYS = sorted(["stop_id", "order_id", "status", "order_status", "items", "items_total", "note", "created_at", "multi"])

# ---- 1) طلب محلات بس: multi = false
ok("إضافة صنف المحل", add_item()[0] == 200)
s1, o1 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "mf-1"}, ct)
ok("طلب المحلات اتعمل (%s)" % s1, s1 == 201 and (o1 or {}).get("stops") == 1)
row1 = [x for x in shop_stops(o1["id"]) if x["order_id"] == o1["id"]]
ok("المحل شايف محطته", len(row1) == 1)
ok("محلات بس: multi = false", row1 and row1[0]["multi"] is False)
ok("مفاتيح الرد زي ما هي (multi واحد بس، مفيش زيادات)", row1 and sorted(row1[0].keys()) == SHOP_KEYS)

# ---- 2) طلب مختلط (محل + صيدلية): multi = true
ok("إضافة صنف المحل تاني", add_item()[0] == 200)
ok("إضافة رد الصيدلية للسلة", ADD_RX()[0] == 200)
s2, o2 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 7 شقة 1", "request_key": "mf-2"}, ct)
ok("الطلب المختلط اتعمل بمحطتين (%s %s)" % (s2, (o2 or {}).get("stops")), s2 == 201 and (o2 or {}).get("stops") == 2)
row2 = [x for x in shop_stops(o2["id"]) if x["order_id"] == o2["id"]]
ok("المحل شايف محطته في الطلب المختلط", len(row2) == 1)
ok("محل + صيدلية: multi = true", row2 and row2[0]["multi"] is True)
ok("مفاتيح الرد زي ما هي في المختلط", row2 and sorted(row2[0].keys()) == SHOP_KEYS)
prs = [x for x in (call("GET", "/cart/provider/stops", None, pt)[1] or []) if x["order_id"] == o2["id"]]
ok("قايمة الصيدلية متوافقة: multi = true", len(prs) == 1 and prs[0]["multi"] is True)
ok("الطلب المحلات-بس ما اتغيرش بعد كده", [x["multi"] for x in shop_stops(o1["id"]) if x["order_id"] == o1["id"]] == [False])

# ---- 3) محل + منتجات صيدلية (cart_product_stops من غير روشتة): لازم يبقى multi = true كمان
#     (كان بيعدّ cart_stops + cart_rx_stops بس، فطلب فيه محل + منتجات صيدلية كان بيقول للمحل إنه لوحده)
ok("إضافة صنف المحل لطلب تالت", add_item()[0] == 200)
s3, o3 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 9 شقة 2", "request_key": "mf-3"}, ct)
ok("طلب المحل التالت اتعمل (%s)" % s3, s3 == 201 and (o3 or {}).get("stops") == 1)
row3 = [x for x in shop_stops(o3["id"]) if x["order_id"] == o3["id"]]
ok("محل لوحده لسه multi = false", row3 and row3[0]["multi"] is False)
# محطة منتجات صيدلية على نفس الطلب (نفس شكل اللي cart_products.checkout_stops بيكتبه)
sql("INSERT INTO cart_product_stops(cart_order_id,seq,provider_id,items_json,items_total,created_at) VALUES(?,?,?,?,?,?)",
    o3["id"], 2, puid, json.dumps([{"title": "منتج", "qty": 1, "price": 10.0}], ensure_ascii=False), 10.0, int(time.time()))
row3b = [x for x in shop_stops(o3["id"]) if x["order_id"] == o3["id"]]
ok("محل + منتجات صيدلية: multi = true", row3b and row3b[0]["multi"] is True)
ok("مفاتيح الرد ما اتغيرتش في الحالة دي", row3b and sorted(row3b[0].keys()) == SHOP_KEYS)
ok("عدد المحطات ورد السيرفر ما اتغيروش (عرض فقط)", (o3 or {}).get("stops") == 1 and sql("SELECT COUNT(*) FROM cart_stops WHERE cart_order_id=?", o3["id"])[0][0] == 1)
ok("قايمة الصيدلية (روشتة) لسه متوافقة على الطلب المختلط القديم",
   [x["multi"] for x in (call("GET", "/cart/provider/stops", None, pt)[1] or []) if x["order_id"] == o2["id"]] == [True])

print("FAILS:", F if F else "لا شيء", flush=True)
_s.exit(1 if F else 0)
