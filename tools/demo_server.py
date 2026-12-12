"""سيرفر ديمو محلي لتصوير اللوحات في متصفح حقيقي.

بيشغّل نفس server.py على بورت 8080 بقاعدة بيانات مؤقتة، وبيزرع بيانات تجريبية
بالـAPI نفسه (نفس مسار الإنتاج): محلين معتمدين، صيدليتين معتمدتين، عملاء،
وطلبات سلة بمحطات بحالات مختلفة عشان فلتر الحالات يبان شغال.

مفيش بيانات حقيقية ولا أسرار: قاعدة مؤقتة في /tmp بتتمسح مع إعادة التشغيل.
"""
import os, sys, json, threading, time, tempfile, secrets, urllib.request, urllib.error

ROOT = "/home/sandbox/laqino-work"
sys.path.insert(0, ROOT)
sys.path.insert(0, os.path.join(ROOT, "tests"))
os.chdir(ROOT)
os.environ["LAQINO_DB"] = "/tmp/demo.db"
os.environ["LAQINO_UPLOADS"] = "/tmp/demo_up"
os.environ["LAQINO_WA_VERIFY"] = "0"
for f in ("/tmp/demo.db",):
    if os.path.exists(f):
        os.remove(f)
os.makedirs("/tmp/demo_up", exist_ok=True)

import server
from testutil import apply_docs, seed_zones
from http.server import ThreadingHTTPServer

ADMIN_PASSWORD = os.environ.get("LAQINO_DEMO_ADMIN_PASSWORD") or secrets.token_urlsafe(24)
server.init("01000000000", ADMIN_PASSWORD)
PORT = int(os.environ.get("DEMO_PORT", "8099"))
BASE = "http://127.0.0.1:%d" % PORT
threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", PORT), server.H).serve_forever, daemon=True).start()
time.sleep(0.5)


def call(m, p, d=None, t=None):
    r = urllib.request.Request(
        BASE + "/api" + p,
        json.dumps(d).encode() if d is not None else None,
        {"Content-Type": "application/json", **({"Authorization": "Bearer " + t} if t else {})},
        method=m,
    )
    try:
        x = urllib.request.urlopen(r, timeout=30)
        return x.status, json.loads(x.read())
    except urllib.error.HTTPError as e:
        try:
            return e.code, json.loads(e.read())
        except Exception:
            return e.code, {}


def user(ph, name=None):
    call("POST", "/register", {"phone": ph, "name": name or ("u" + ph[-3:]), "password": "password1"})
    t = call("POST", "/login", {"phone": ph, "password": "password1"})[1]["token"]
    return t, call("GET", "/me", None, t)[1]["id"]


at = call("POST", "/login", {"phone": "01000000000", "password": ADMIN_PASSWORD})[1]["token"]
seed_zones()
Z = {r["name_ar"]: r["id"] for r in call("GET", "/regions?parent_id=3")[1]}
Z2 = Z["المجد 55"]
call("POST", "/admin/region-fees", {"region_id": 3, "fee": 30}, at)
call("POST", "/admin/region-fees", {"region_id": Z2, "fee": 25}, at)
call("POST", "/admin/settings", {"commission_type": "fixed", "commission_value": 4}, at)
call("POST", "/admin/shops-settings", {"enabled": True}, at)

cust, cuid = user("01093000003", "عميل تجريبي")
call("POST", "/me/region", {"region_id": Z2}, cust)

# كوريير معتمد عشان الطلب يلاقي مندوب
c1, u1 = user("01093000005")
apply_docs(call, c1)
call("POST", "/admin/couriers/%d/review" % u1, {"status": "approved"}, at)
call("POST", "/courier/topups", {"amount": 300, "transfer_ref": "REF0001"}, c1)
for tp in call("GET", "/admin/topups", None, at)[1]:
    call("POST", "/admin/topups/%d/review" % tp["id"], {"status": "approved"}, at)
call("POST", "/courier/online", {"online": True}, c1)


def mkshop(ph, tid, nm):
    t, uid = user(ph, nm)
    r = call(
        "POST",
        "/shops/apply",
        {"type_id": tid, "name_ar": nm, "address": "شارع النصر", "phone": "01012345678", "region_id": Z2},
        t,
    )[1]["id"]
    call("POST", "/admin/shops/%d/review" % r, {"status": "approved"}, at)
    call("POST", "/owner/shops/%d/open" % r, {}, t)
    it = call("POST", "/owner/shops/%d/items" % r, {"name_ar": "صنف " + nm, "price": 20}, t)[1]["id"]
    return {"t": t, "uid": uid, "sid": r, "item": it}


A = mkshop("01093000001", 1, "مطعم الأمل")
B = mkshop("01093000002", 2, "سوبر النور")


def mkpharm(ph, nm):
    t, uid = user(ph, nm)
    call("POST", "/providers/apply", {"name_ar": nm, "region_id": Z2, "address": "شارع " + nm}, t)
    call("POST", "/admin/providers/%d/review" % uid, {"status": "approved"}, at)
    return {"t": t, "uid": uid, "name": nm}


P1 = mkpharm("01093000011", "صيدلية الشفاء")
P2 = mkpharm("01093000012", "صيدلية النور")
call("POST", "/admin/products/seed-categories", {}, at)
import sqlite3

cat = sqlite3.connect("/tmp/demo.db").execute(
    "SELECT id FROM categories WHERE section='medical' AND parent_id IS NOT NULL ORDER BY id"
).fetchone()[0]


def offer(ph, title, price):
    r = call("POST", "/provider/products", {"title": title, "category_id": cat, "price": price}, ph["t"])[1]
    call("POST", "/admin/products/%d/review" % r["id"], {"status": "approved"}, at)
    return r["id"]


o1 = offer(P1, "كريم مرطب", 120)
o2 = offer(P1, "شامبو أطفال", 45.5)
o3 = offer(P2, "فيتامين سي", 75)

# ——— طلب سلة من محلين: محطة مقبولة + محطة جديدة (عشان الفلتر يبان) ———
call("POST", "/cart/items", {"shop_id": A["sid"], "item_id": A["item"], "qty": 2}, cust)
call("POST", "/cart/items", {"shop_id": B["sid"], "item_id": B["item"], "qty": 1}, cust)
st, co = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "demo-rk-1"}, cust)
print("checkout shop cart:", st, str(co)[:120])
stops_a = call("GET", "/cart/shop/%d/stops" % A["sid"], None, A["t"])[1]
stops_b = call("GET", "/cart/shop/%d/stops" % B["sid"], None, B["t"])[1]
if stops_a:
    print("accept A:", call("POST", "/cart/shop/%d/stops/%d/accept" % (A["sid"], stops_a[0]["stop_id"]), {}, A["t"])[0])
print("محطات المحل أ:", len(stops_a), "ب:", len(stops_b))

# ——— طلب سلة منتجات من صيدليتين ———
call("POST", "/cart/pharmacy-items", {"provider_id": P1["uid"], "offer_id": o1, "qty": 1}, cust)
call("POST", "/cart/pharmacy-items", {"provider_id": P1["uid"], "offer_id": o2, "qty": 2}, cust)
call("POST", "/cart/pharmacy-items", {"provider_id": P2["uid"], "offer_id": o3, "qty": 1}, cust)
st, co2 = call("POST", "/cart/checkout", {"dropoff_text": "عمارة 5 شقة 3", "request_key": "demo-rk-2"}, cust)
print("checkout pharmacy cart:", st, str(co2)[:120])
ps1 = call("GET", "/cart/pharmacy/stops", None, P1["t"])[1]
ps2 = call("GET", "/cart/pharmacy/stops", None, P2["t"])[1]
print("محطات صيدلية 1:", len(ps1), "صيدلية 2:", len(ps2))

print("READY shop=%s pass=password1 shopB=%s pharm=%s pharm2=%s admin=01000000000/%s" % ("01093000001", "01093000002", "01093000011", "01093000012", ADMIN_PASSWORD), flush=True)
while True:
    time.sleep(3600)
